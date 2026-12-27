import SwiftUI
import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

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
    
    private var recentPuzzles: [String] = []
    
    private let puzzleCategories = [
        "Substring & Sequence Tracking: Must contain or not contain a specific pattern (e.g. contains 'aba', contains '101', contains 'abc', does NOT contain 'aa', does NOT contain '00')",
        "Lexical & Symbol Ordering: Symbols must appear in a specific progression or order (e.g. all 'a's must precede all 'b's [^a*b*$], or no symbol 'c' can appear before 'a')",
        "Alternating Patterns: Symbols must alternate strictly (e.g. alternating 'ab', alternating '01', no two consecutive identical symbols)",
        "Boundary & Enclosure: Strings that start with symbol X and end with symbol Y (e.g. starts with 'a' and ends with 'b', starts and ends with the same symbol)",
        "Parity & Modulo: The total count of a specific symbol modulo K has a remainder (e.g. count of 'a's is even, count of '1's is a multiple of 3, total length is divisible by 2)",
        "Token / Identifier Syntax: Mimics programming language tokens (e.g. starts with a letter 'a' or 'b' followed by digits '0' or '1')"
    ]
    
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
    
    init() {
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
            let savedIndex = UserDefaults.standard.integer(forKey: campaignLevelsKey)
            loadCampaignLevel(index: savedIndex)
        case .endlessAI:
            Task {
                await presentNextAILevel()
            }
        case .blankCanvas:
            currentLevel = nil
            wasGeneratedByAI = false
        }
    }
    
    private var activeReplenishTasks = 0
    
    func presentNextAILevel() async {
        resetTests()
        
        if let nextLevel = bufferedLevels.first {
            bufferedLevels.removeFirst()
            self.currentLevel = nextLevel
            self.wasGeneratedByAI = true
            self.isGeneratingAILevel = false
            print("✅ Displaying Level from buffer: \(nextLevel.title)")
        } else {
            isGeneratingAILevel = true
            self.currentLevel = await generateSingleLevel()
            self.wasGeneratedByAI = true
            isGeneratingAILevel = false
            print("✅ Displaying Level generated on-the-fly: \(self.currentLevel!.title)")
        }
        
        replenishBufferIfNeeded()
    }
    
    func replenishBufferIfNeeded() {
        let needed = targetBufferSize - bufferedLevels.count - activeReplenishTasks
        guard needed > 0 else { return }
        
        for _ in 0..<needed {
            activeReplenishTasks += 1
            Task {
                let level = await self.generateSingleLevel()
                await MainActor.run {
                    self.bufferedLevels.append(level)
                    self.activeReplenishTasks = max(0, self.activeReplenishTasks - 1)
                    print("📥 Buffered Level in background: \(level.title) (Queue size: \(self.bufferedLevels.count))")
                }
            }
        }
    }
    
    private func generateSingleLevel() async -> DFALevel {
        var draftTitle: String? = nil
        var draftRule: String? = nil
        var draftRegex: String? = nil
        var draftPassing: [String] = []
        var draftFailing: [String] = []

        // Select alphabet profile and pattern category up front so Tier 1 and Tier 2 stay aligned
        var activeAlphabet: [Character] = AlphabetProfile.profiles.randomElement()?.symbols ?? ["a", "b"]
        let selectedCategory = puzzleCategories.randomElement()
        let alphabetSymbols = activeAlphabet.map { String($0) }
        let alphabetDisplay = "{ " + alphabetSymbols.joined(separator: ", ") + " }"
        let alphabetCharClass = "[" + alphabetSymbols.joined() + "]"
        let exclusionText = recentPuzzles.isEmpty ? "None" : recentPuzzles.map { "• \($0)" }.joined(separator: "\n")

        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if SystemLanguageModel.default.availability == .available {
                do {
                    let categoryText = selectedCategory ?? "Choose a creative regular-language pattern: substring containment, forbidden sequence, lexical ordering, alternation, or boundary matching."
                    let session = LanguageModelSession {
                        "You are an expert puzzle game designer and theoretical computer scientist creating Deterministic Finite Automaton (DFA) logic puzzles."
                        "The DFA alphabet for this puzzle is strictly: \(alphabetDisplay). Every string and regex MUST use ONLY symbols from \(alphabetDisplay)."
                        "PATTERN FOCUS: \(categoryText)"
                        "AVOID REPETITION: Do NOT generate anything similar to these recent puzzles:\n\(exclusionText)"
                        "The rule MUST define a REGULAR language solvable by a finite state machine."
                        "DO NOT propose non-regular languages like equal symbol counts, palindromes, or a^n b^n / 0^n 1^n. Those are impossible for a DFA."
                        "You MUST generate: 1) question title, 2) player-facing rule over \(alphabetDisplay), 3) standard anchored regexPattern (^...$) using symbols from \(alphabetCharClass), 4) step-by-step proof, 5) 3 unique passing strings matching regex, 6) 3 unique failing strings not matching regex."
                    }
                    
                    let response = try await session.respond(
                        to: "Generate a fresh, unambiguous DFA logic puzzle over \(alphabetDisplay) with an anchored regexPattern and candidate test cases.",
                        generating: AIDFALevel.self
                    )
                    
                    let aiLevel = response.content
                    draftTitle = aiLevel.title
                    draftRule = aiLevel.ruleDescription
                    draftRegex = aiLevel.regexPattern
                    draftPassing = aiLevel.passingStrings
                    draftFailing = aiLevel.failingStrings
                } catch {
                    print("On-Device AI Draft Failed: \(error.localizedDescription)")
                }
            } else {
                print("SystemLanguageModel not currently available on device.")
            }
        }
        #endif

        // If on-device draft was obtained, check semantic guardrail for non-regular rules
        if let rule = draftRule, !DFAPuzzleValidator.isPermissibleDFARule(rule: rule) {
            print("Semantic guardrail caught non-regular rule: '\(rule)'. Discarding draft for regeneration...")
            draftTitle = nil
            draftRule = nil
            draftRegex = nil
            draftPassing = []
            draftFailing = []
        }

        // Tier 2: If Cloud LLM Provider is configured, creatively generate or refine using the Cloud LLM
        if CloudLLMService.shared.isConfigured {
            do {
                let cloudResult = try await CloudLLMService.shared.verifyAndGenerateTestCases(
                    proposedTitle: draftTitle,
                    proposedRule: draftRule,
                    categoryHint: selectedCategory,
                    alphabet: activeAlphabet,
                    recentTitles: recentPuzzles
                )
                
                if let returnedAlphabet = cloudResult.alphabet, !returnedAlphabet.isEmpty {
                    let chars = returnedAlphabet.compactMap { $0.first }
                    if !chars.isEmpty {
                        activeAlphabet = chars
                    }
                }
                
                draftTitle = cloudResult.refinedTitle
                draftRule = cloudResult.refinedRule
                draftRegex = cloudResult.regexPattern
                draftPassing = cloudResult.passingStrings
                draftFailing = cloudResult.failingStrings
            } catch {
                print("Cloud LLM Verification Error: \(error.localizedDescription)")
            }
        }

        // Final Tier: In-app deterministic validation & BFS synthesis
        if let title = draftTitle, let rule = draftRule, let regex = draftRegex {
            let (verifiedPassing, verifiedFailing, isValid) = DFAPuzzleValidator.validateAndSynthesize(
                regexPattern: regex,
                candidatePassing: draftPassing,
                candidateFailing: draftFailing,
                alphabet: activeAlphabet
            )
            
            if isValid && !verifiedPassing.isEmpty && !verifiedFailing.isEmpty {
                // Record in recent history to prevent repetition
                self.recentPuzzles.append(title)
                if self.recentPuzzles.count > 6 {
                    self.recentPuzzles.removeFirst()
                }
                
                return DFALevel(
                    id: Int.random(in: 1000...9000),
                    title: title,
                    ruleDescription: rule,
                    passingStrings: verifiedPassing,
                    failingStrings: verifiedFailing,
                    regexPattern: regex,
                    alphabet: activeAlphabet
                )
            }
        }

        // Fallback if neither on-device nor cloud produced a valid verified level
        return getFallbackAILevel()
    }
    
    private func getFallbackAILevel() -> DFALevel {
        let mockLevels = [
            DFALevel(
                id: 99,
                title: "Pattern: Contains 'aba'",
                ruleDescription: "Draw a DFA that accepts strings containing the substring 'aba'.",
                passingStrings: ["aba", "aaba", "abab"],
                failingStrings: ["ab", "ba", "bb"],
                regexPattern: "^[ab]*aba[ab]*$",
                alphabet: ["a", "b"]
            ),
            DFALevel(
                id: 100,
                title: "Order: Lexical (a*b*c*)",
                ruleDescription: "Draw a DFA where all 'a's precede all 'b's, which precede all 'c's.",
                passingStrings: ["abc", "aabbcc", "ac"],
                failingStrings: ["ba", "cba", "bca"],
                regexPattern: "^a*b*c*$",
                alphabet: ["a", "b", "c"]
            ),
            DFALevel(
                id: 101,
                title: "Alternating: Strict 'ab'",
                ruleDescription: "Draw a DFA that accepts strings of strictly alternating 'a' and 'b'.",
                passingStrings: ["ab", "abab", "ababa"],
                failingStrings: ["aa", "bb", "aab"],
                regexPattern: "^(ab)*a?$|^(ba)*b?$",
                alphabet: ["a", "b"]
            ),
            DFALevel(
                id: 102,
                title: "Ternary: Ends in '0'",
                ruleDescription: "Draw a DFA that accepts ternary strings ending with '0'.",
                passingStrings: ["0", "10", "20"],
                failingStrings: ["1", "2", "12"],
                regexPattern: "^[012]*0$",
                alphabet: ["0", "1", "2"]
            ),
            DFALevel(
                id: 103,
                title: "Tokens: Identifier Prefix",
                ruleDescription: "Draw a DFA that starts with a letter ('a' or 'b') followed by any symbols.",
                passingStrings: ["a0", "b1", "a"],
                failingStrings: ["0a", "1b", "0"],
                regexPattern: "^[ab][ab01]*$",
                alphabet: ["a", "b", "0", "1"]
            ),
            DFALevel(
                id: 104,
                title: "Parity: Even 1s",
                ruleDescription: "Draw a DFA that accepts binary strings with an even number of 1s.",
                passingStrings: ["11", "00", "0101"],
                failingStrings: ["1", "111", "01"],
                regexPattern: "^0*(10*10*)*$",
                alphabet: ["0", "1"]
            )
        ]
        
        return mockLevels.randomElement()!
    }
    
    func drawSolution(into vm: MachineViewModel) {
        guard let level = currentLevel else { return }
        vm.nodes.removeAll()
        vm.transitions.removeAll()
        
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
    }
    
    func resetTests() {
        testResults.removeAll()
        if let level = currentLevel {
            for string in level.passingStrings + level.failingStrings {
                testResults[string] = .pending
            }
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
        
        let allPassed = !testResults.isEmpty && testResults.values.allSatisfy { $0 == .passed }
        if allPassed {
            SolutionStorageManager.shared.saveOrUpdate(level: level, nodes: vm.nodes, transitions: vm.transitions)
        }
        
        return allPassed
    }
    
    /// Loads a previously saved DFA solution onto the canvas and switches to that level
    func loadSavedSolution(_ solution: SavedDFASolution, into vm: MachineViewModel) {
        self.currentLevel = solution.level
        resetTests()
        
        vm.resetSimulation()
        vm.nodes = solution.nodes
        vm.transitions = solution.transitions
        print("📂 Loaded saved solution '\(solution.level.title)' onto canvas")
    }
}
