import SwiftUI
import Foundation

enum GameMode: String, CaseIterable {
    case campaign = "Campaign Mode"
    case endlessAI = "Endless AI Mode"
    case blankCanvas = "Blank Canvas"
}

enum TestResult {
    case passed
    case failed
    case pending
}

private enum ParallelGraderOutcome: Sendable {
    case equivalent
    case counterexample(input: String, expectedAccepted: Bool, actualAccepted: Bool, hint: String?)
    case error(String)
    case cancelled
}

@MainActor
class GameManager: ObservableObject {
    static let shared = GameManager()
    
    @Published var currentMode: GameMode = .campaign
    @Published var currentLevel: DFALevel?
    @Published var testResults: [String: TestResult] = [:]
    
    @Published var campaignIndex = 0
    @Published var isGeneratingAILevel = false
    @Published var wasGeneratedByAI = false
    
    @Published var bufferedLevels: [DFALevel] = []
    let targetBufferSize = 2
    
    /// Set to `true` only to run the preserved pre-Stage-6 `AIDFALevel` / `CloudLLMService` pipeline.
    var useLegacyPuzzleGenerator: Bool = false
    
    @Published var currentPuzzleSourceLabel: String = "On-Device Generator"
    @Published var exactGraderCounterexample: (input: String, expectedAccepted: Bool, actualAccepted: Bool)? = nil
    @Published var exactGraderError: String? = nil
    @Published var exactGraderPassed = false
    @Published var currentHint: String? = nil
    @Published var isHintRevealed = false
    
    private var puzzleScheduler = PuzzleScheduler()
    private var recentSignatures = RecentSignatureTracker(maxCount: 30)
    private let foundationModelsSource = FoundationModelsPuzzleSource()
    private let legacyGenerator = LegacyPuzzleGenerator()
    private var prefetchTasks: [UUID: Task<Void, Never>] = [:]
    
    @Published var isLiveTesting = false
    @Published var currentLiveTestResult: (string: String, passed: Bool)? = nil
    
    private let campaignLevels: [DFALevel] = [
        DFALevel(
            id: 0,
            title: "Level 1: The Basics (Ends in '01')",
            ruleDescription: "Draw a DFA that accepts strings ending in '01'.",
            passingStrings: ["01", "101", "001"],
            failingStrings: ["0", "11", "10"],
            regexPattern: "^[01]*01$"
        ),
        DFALevel(
            id: 1,
            title: "Level 2: Target Lock (Contains '11')",
            ruleDescription: "Draw a DFA that accepts strings containing '11'.",
            passingStrings: ["11", "011", "110"],
            failingStrings: ["101", "000", "10"],
            regexPattern: "^[01]*11[01]*$"
        ),
        DFALevel(
            id: 2,
            title: "Level 3: Exact Match ('101')",
            ruleDescription: "Draw a DFA that exclusively accepts the exact string '101'.",
            passingStrings: ["101"],
            failingStrings: ["10", "1010", "111"],
            regexPattern: "^101$"
        )
    ]
    
    private let campaignLevelsKey = "savedCampaignIndex"
    private let recentSignaturesKey = "recentCanonicalSignatures"
    
    init() {
        let savedSignatures = UserDefaults.standard.stringArray(forKey: recentSignaturesKey) ?? []
        recentSignatures = RecentSignatureTracker(maxCount: 30, initialSignatures: savedSignatures)
        
        let savedIndex = UserDefaults.standard.integer(forKey: campaignLevelsKey)
        let validIndex = (savedIndex >= 0 && savedIndex < campaignLevels.count) ? savedIndex : 0
        campaignIndex = validIndex
        loadCampaignLevel(index: validIndex)
        replenishBufferIfNeeded()
    }
    
    func loadCampaignLevel(index: Int) {
        let validIndex = (index >= 0 && index < campaignLevels.count) ? index : 0
        campaignIndex = validIndex
        UserDefaults.standard.set(validIndex, forKey: campaignLevelsKey)
        self.currentLevel = campaignLevels[validIndex]
        self.wasGeneratedByAI = false
        resetTests()
    }
    
    func switchMode(to newMode: GameMode) {
        currentMode = newMode
        resetTests()
        
        switch newMode {
        case .campaign:
            cancelPrefetchTasks()
            let savedIndex = UserDefaults.standard.integer(forKey: campaignLevelsKey)
            loadCampaignLevel(index: savedIndex)
        case .endlessAI:
            foundationModelsSource.prewarm()
            Task {
                await presentNextAILevel()
            }
        case .blankCanvas:
            cancelPrefetchTasks()
            currentLevel = nil
            wasGeneratedByAI = false
        }
    }
    
    func cancelPrefetchTasks() {
        for task in prefetchTasks.values {
            task.cancel()
        }
        prefetchTasks.removeAll()
        activeReplenishTasks = 0
    }
    
    private var activeReplenishTasks = 0
    
    func presentNextAILevel() async {
        resetTests()
        
        if let nextLevel = bufferedLevels.first {
            bufferedLevels.removeFirst()
            self.currentLevel = nextLevel
            self.wasGeneratedByAI = true
            self.currentPuzzleSourceLabel = sourceLabel(for: nextLevel)
            self.isGeneratingAILevel = false
            print("✅ Displaying Level from buffer: \(nextLevel.title)")
        } else {
            self.currentLevel = nil
            isGeneratingAILevel = true
            let generated = await generateSingleLevel()
            self.currentLevel = generated
            self.wasGeneratedByAI = true
            self.currentPuzzleSourceLabel = sourceLabel(for: generated)
            isGeneratingAILevel = false
            print("✅ Displaying Level generated on-the-fly: \(generated.title)")
        }
        
        replenishBufferIfNeeded()
    }
    
    private func sourceLabel(for level: DFALevel) -> String {
        if useLegacyPuzzleGenerator { return "Legacy Pipeline" }
        return level.flavorText != nil ? "Apple Intelligence" : "On-Device Generator"
    }
    
    func replenishBufferIfNeeded() {
        let needed = targetBufferSize - bufferedLevels.count - activeReplenishTasks
        guard needed > 0 else { return }
        
        for _ in 0..<needed {
            activeReplenishTasks += 1
            let taskID = UUID()
            let task = Task { [weak self] in
                guard let self else { return }
                let level = await self.generateSingleLevel()
                guard !Task.isCancelled else {
                    await MainActor.run {
                        self.prefetchTasks.removeValue(forKey: taskID)
                        self.activeReplenishTasks = max(0, self.activeReplenishTasks - 1)
                    }
                    return
                }
                await MainActor.run {
                    self.bufferedLevels.append(level)
                    self.prefetchTasks.removeValue(forKey: taskID)
                    self.activeReplenishTasks = max(0, self.activeReplenishTasks - 1)
                    print("📥 Buffered Level in background: \(level.title) (Queue size: \(self.bufferedLevels.count))")
                }
            }
            prefetchTasks[taskID] = task
        }
    }
    
    func generateSingleLevel() async -> DFALevel {
        if useLegacyPuzzleGenerator {
            return await legacyGenerator.generateLevel()
        }
        
        let card = puzzleScheduler.nextCard()
        let mode = puzzleScheduler.nextCombinationMode()
        
        let generated: GeneratedPuzzle?
        if let aiPuzzle = await foundationModelsSource.generate(for: card, mode: mode, avoiding: recentSignatures) {
            generated = aiPuzzle
        } else {
            generated = foundationModelsSource.proceduralSource.generate(for: card, mode: mode, avoiding: recentSignatures)
        }
        
        if let puzzle = generated {
            recentSignatures.record(puzzle.canonicalSignature)
            UserDefaults.standard.set(recentSignatures.signatures, forKey: recentSignaturesKey)
            return DFALevel(id: Int.random(in: 1000...9000), puzzle: puzzle)
        }
        
        // Absolute safety net (should never be reached under normal conditions).
        return await legacyGenerator.generateLevel()
    }
    
    func drawSolution(into vm: MachineViewModel) {
        guard let level = currentLevel else { return }
        vm.clearCanvas()
        
        switch level.id {
        case 0:
            let q0 = StateNode(name: "q0", position: CGPoint(x: 200, y: 450), isStartState: true, isAcceptingState: false)
            let q1 = StateNode(name: "q1", position: CGPoint(x: 400, y: 450), isStartState: false, isAcceptingState: false)
            let q2 = StateNode(name: "q2", position: CGPoint(x: 600, y: 450), isStartState: false, isAcceptingState: true)
            vm.nodes = [q0, q1, q2]
            vm.transitions = [
                Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["1"]),
                Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["0"]),
                Transition(fromNodeID: q1.id, toNodeID: q1.id, symbols: ["0"]),
                Transition(fromNodeID: q1.id, toNodeID: q2.id, symbols: ["1"]),
                Transition(fromNodeID: q2.id, toNodeID: q1.id, symbols: ["0"]),
                Transition(fromNodeID: q2.id, toNodeID: q0.id, symbols: ["1"])
            ]
        case 1:
            let q0 = StateNode(name: "q0", position: CGPoint(x: 200, y: 450), isStartState: true, isAcceptingState: false)
            let q1 = StateNode(name: "q1", position: CGPoint(x: 400, y: 450), isStartState: false, isAcceptingState: false)
            let q2 = StateNode(name: "q2", position: CGPoint(x: 600, y: 450), isStartState: false, isAcceptingState: true)
            vm.nodes = [q0, q1, q2]
            vm.transitions = [
                Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["0"]),
                Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["1"]),
                Transition(fromNodeID: q1.id, toNodeID: q0.id, symbols: ["0"]),
                Transition(fromNodeID: q1.id, toNodeID: q2.id, symbols: ["1"]),
                Transition(fromNodeID: q2.id, toNodeID: q2.id, symbols: ["0", "1"])
            ]
        case 2:
            let q0 = StateNode(name: "q0", position: CGPoint(x: 150, y: 450), isStartState: true, isAcceptingState: false)
            let q1 = StateNode(name: "q1", position: CGPoint(x: 300, y: 450), isStartState: false, isAcceptingState: false)
            let q2 = StateNode(name: "q2", position: CGPoint(x: 450, y: 450), isStartState: false, isAcceptingState: false)
            let q3 = StateNode(name: "q3", position: CGPoint(x: 600, y: 450), isStartState: false, isAcceptingState: true)
            let trap = StateNode(name: "trap", position: CGPoint(x: 375, y: 650), isStartState: false, isAcceptingState: false)
            vm.nodes = [q0, q1, q2, q3, trap]
            vm.transitions = [
                Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["1"]),
                Transition(fromNodeID: q1.id, toNodeID: q2.id, symbols: ["0"]),
                Transition(fromNodeID: q2.id, toNodeID: q3.id, symbols: ["1"]),
                Transition(fromNodeID: q0.id, toNodeID: trap.id, symbols: ["0"]),
                Transition(fromNodeID: q1.id, toNodeID: trap.id, symbols: ["1"]),
                Transition(fromNodeID: q2.id, toNodeID: trap.id, symbols: ["0"]),
                Transition(fromNodeID: q3.id, toNodeID: trap.id, symbols: ["0", "1"]),
                Transition(fromNodeID: trap.id, toNodeID: trap.id, symbols: ["0", "1"])
            ]
        default:
            let q0 = StateNode(name: "q0", position: CGPoint(x: 200, y: 450), isStartState: true, isAcceptingState: true)
            let q1 = StateNode(name: "q1", position: CGPoint(x: 500, y: 450), isStartState: false, isAcceptingState: false)
            vm.nodes = [q0, q1]
            vm.transitions = [
                Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["0"]),
                Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["1"]),
                Transition(fromNodeID: q1.id, toNodeID: q1.id, symbols: ["0"]),
                Transition(fromNodeID: q1.id, toNodeID: q0.id, symbols: ["1"])
            ]
        }
        vm.syncNodeCounter()
    }
    
    func resetTests() {
        testResults.removeAll()
        exactGraderCounterexample = nil
        exactGraderError = nil
        exactGraderPassed = false
        currentHint = nil
        isHintRevealed = false
        if let level = currentLevel {
            for string in level.passingStrings + level.failingStrings {
                testResults[string] = .pending
            }
        }
    }
    
    /// Runs the Exact Grader (equivalence check) for the active level against `nodes` + `transitions`.
    /// Returns `true` if mathematically equivalent (or if no `referenceDFA` is attached).
    @discardableResult
    func runExactGrader(for level: DFALevel, nodes: [StateNode], transitions: [Transition]) -> Bool {
        exactGraderCounterexample = nil
        exactGraderError = nil
        exactGraderPassed = false
        currentHint = nil
        isHintRevealed = false
        
        guard let refDFA = level.referenceDFA else {
            exactGraderPassed = true
            return true
        }
        
        do {
            let playerDFA = try ReferenceDFA.fromCanvas(
                nodes: nodes,
                transitions: transitions,
                alphabet: level.alphabet
            )
            switch try playerDFA.checkEquivalence(with: refDFA) {
            case .equivalent:
                exactGraderPassed = true
                return true
            case .counterexample(let input, let expected, let actual):
                exactGraderCounterexample = (input: input, expectedAccepted: expected, actualAccepted: actual)
                return false
            }
        } catch let error as ReferenceDFAError {
            exactGraderError = Self.formatDFAError(error)
            return false
        } catch {
            exactGraderError = error.localizedDescription
            return false
        }
    }
    
    /// Reveals the precomputed hint immediately if one was generated in the background.
    func revealHint() {
        guard currentHint != nil else { return }
        isHintRevealed = true
    }
    
    private nonisolated static func formatDFAError(_ error: ReferenceDFAError) -> String {
        switch error {
        case .missingStartState:
            return "Add a Start State before evaluating."
        case .multipleStartStates:
            return "Only one Start State is allowed."
        case .unknownTransitionTarget:
            return "One or more transitions point to a deleted state."
        case .missingTransition(let stateName, let symbol):
            return "State '\(stateName)' is missing a transition for '\(symbol)'."
        case .nonDeterministic(let stateName, let symbol):
            return "State '\(stateName)' has multiple transitions for '\(symbol)'."
        case .symbolNotInAlphabet(let symbol):
            return "Symbol '\(symbol)' is not allowed in this puzzle's alphabet."
        default:
            return "Could not validate the DFA diagram."
        }
    }
    
    func runTests(nodes: [StateNode], transitions: [Transition]) {
        guard let level = currentLevel else { return }
        
        var newResults: [String: TestResult] = [:]
        
        for passing in level.passingStrings {
            let result = AutomatonEngine.evaluate(input: passing, nodes: nodes, transitions: transitions)
            newResults[passing] = result ? .passed : .failed
        }
        
        for failing in level.failingStrings {
            let result = AutomatonEngine.evaluate(input: failing, nodes: nodes, transitions: transitions)
            
            newResults[failing] = !result ? .passed : .failed
        }
        
        testResults = newResults
    }
    
    @MainActor
    func runTestsSequentially(vm: MachineViewModel) async -> Bool {
        guard let level = currentLevel else { return false }
        
        resetTests()
        isLiveTesting = true
        currentLiveTestResult = nil
        
        let nodesSnapshot = vm.nodes
        let transitionsSnapshot = vm.transitions
        let alphabetSnapshot = level.alphabet
        let formalRule = level.ruleDescription
        let fmSource = foundationModelsSource
        
        // Run Exact Grader (+ early on-device hint generation on mismatch) in parallel with the 6-string animation.
        let exactGraderTask: Task<ParallelGraderOutcome, Never>? = level.referenceDFA.map { targetDFA in
            Task.detached(priority: .userInitiated) {
                do {
                    let playerDFA = try ReferenceDFA.fromCanvas(
                        nodes: nodesSnapshot,
                        transitions: transitionsSnapshot,
                        alphabet: alphabetSnapshot
                    )
                    switch try playerDFA.checkEquivalence(with: targetDFA) {
                    case .equivalent:
                        return .equivalent
                    case .counterexample(let input, let expected, let actual):
                        guard !Task.isCancelled else { return .cancelled }
                        let hint = await fmSource.generateHint(
                            formalRule: formalRule,
                            counterexample: input,
                            expectedAccepted: expected,
                            actualAccepted: actual
                        )
                        return .counterexample(
                            input: input,
                            expectedAccepted: expected,
                            actualAccepted: actual,
                            hint: hint
                        )
                    }
                } catch let error as ReferenceDFAError {
                    return .error(GameManager.formatDFAError(error))
                } catch {
                    return .error(error.localizedDescription)
                }
            }
        }
        defer { exactGraderTask?.cancel() }
        
        for passing in level.passingStrings {
            vm.testString = passing
            await vm.playSimulation()
            
            try? await Task.sleep(nanoseconds: 500_000_000)
            
            let resultStatus = vm.simulationStatus
            let didPass = (resultStatus == .success)
            
            if didPass {
                testResults[passing] = .passed
            } else {
                testResults[passing] = .failed
            }
            
            currentLiveTestResult = (string: passing, passed: didPass)
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            
            currentLiveTestResult = nil
            vm.resetSimulation()
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        
        for failing in level.failingStrings {
            vm.testString = failing
            await vm.playSimulation()
            
            try? await Task.sleep(nanoseconds: 500_000_000)
            
            let resultStatus = vm.simulationStatus
            var didPass = false
            if case .failure = resultStatus {
                didPass = true
            }
            if didPass {
                testResults[failing] = .passed
            } else {
                testResults[failing] = .failed
            }
            
            currentLiveTestResult = (string: failing, passed: didPass)
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            
            currentLiveTestResult = nil
            vm.resetSimulation()
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        
        try? await Task.sleep(nanoseconds: 500_000_000)
        isLiveTesting = false
        
        let samplesPassed = !testResults.isEmpty && testResults.values.allSatisfy { $0 == .passed }
        var allPassed = samplesPassed
        if samplesPassed {
            if let exactGraderTask {
                let outcome = await exactGraderTask.value
                switch outcome {
                case .equivalent:
                    exactGraderCounterexample = nil
                    exactGraderError = nil
                    currentHint = nil
                    isHintRevealed = false
                    exactGraderPassed = true
                    allPassed = true
                case .counterexample(let input, let expected, let actual, let hint):
                    exactGraderCounterexample = (input: input, expectedAccepted: expected, actualAccepted: actual)
                    exactGraderError = nil
                    currentHint = hint
                    isHintRevealed = false
                    exactGraderPassed = false
                    allPassed = false
                case .error(let message):
                    exactGraderCounterexample = nil
                    exactGraderError = message
                    currentHint = nil
                    isHintRevealed = false
                    exactGraderPassed = false
                    allPassed = false
                case .cancelled:
                    allPassed = runExactGrader(for: level, nodes: vm.nodes, transitions: vm.transitions)
                }
            } else {
                exactGraderPassed = true
            }
        } else {
            exactGraderPassed = false
            exactGraderTask?.cancel()
        }
        if allPassed {
            SolutionStorageManager.shared.saveOrUpdate(level: level, nodes: vm.nodes, transitions: vm.transitions)
        }
        
        return allPassed
    }
    
    /// Loads a previously saved DFA solution onto the canvas and restores its mode
    func loadSavedSolution(_ solution: SavedDFASolution, into vm: MachineViewModel) {
        let isCampaignLevel = solution.level.referenceDFA == nil && solution.level.id >= 0 && solution.level.id < campaignLevels.count
        self.currentMode = isCampaignLevel ? .campaign : .endlessAI
        self.wasGeneratedByAI = !isCampaignLevel
        self.currentLevel = solution.level
        self.currentPuzzleSourceLabel = sourceLabel(for: solution.level)
        resetTests()
        
        vm.resetSimulation()
        vm.nodes = solution.nodes
        vm.transitions = solution.transitions
        vm.syncNodeCounter()
        vm.recenterCanvas()
        print("📂 Loaded saved solution '\(solution.level.title)' onto canvas (mode: \(currentMode.rawValue))")
    }
}
