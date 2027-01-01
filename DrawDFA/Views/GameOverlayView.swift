import SwiftUI

struct GameOverlayView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    
    @ObservedObject private var gameManager: GameManager
    @StateObject private var vm = MachineViewModel() 
    @State private var isOverlayExpanded: Bool
    private let initialMode: GameMode
    var initialSavedSolution: SavedDFASolution? = nil
    
    private var isPhone: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
    }
    
    private var isCompactPhonePortrait: Bool {
        isPhone && horizontalSizeClass == .compact && verticalSizeClass == .regular
    }
    
    private var isPhoneLandscape: Bool {
        isPhone && verticalSizeClass == .compact
    }
    
    init(initialMode: GameMode = .campaign, savedSolutionToLoad: SavedDFASolution? = nil) {
        self.initialMode = initialMode
        self.gameManager = GameManager.shared
        self.initialSavedSolution = savedSolutionToLoad
        
        switch initialMode {
        case .blankCanvas:
            _isOverlayExpanded = State(initialValue: false)
        case .campaign, .endlessAI:
            _isOverlayExpanded = State(initialValue: true)
        }
    }
    
    
    private var allTestsEvaluated: Bool {
        guard !gameManager.testResults.isEmpty else { return false }
        return !gameManager.testResults.values.contains(.pending)
    }
    
    private var allTestsPassed: Bool {
        return allTestsEvaluated
            && gameManager.testResults.values.allSatisfy { $0 == .passed }
            && gameManager.exactGraderPassed
            && gameManager.exactGraderCounterexample == nil
            && gameManager.exactGraderError == nil
    }
    
    var body: some View {
        ZStack {
            
            MainCanvasView(vm: vm, onLoadSavedSolution: { solution in
                gameManager.resetTests()
                withAnimation(.spring()) {
                    vm.appendDiagram(nodes: solution.nodes, transitions: solution.transitions)
                }
                vm.showToast("Added '\(solution.level.title)' diagram to canvas.", color: .indigo, duration: 2.5)
            })
                .zIndex(0)
            
            
            if let liveResult = gameManager.currentLiveTestResult {
                VStack {
                    Spacer()
                    
                    HStack {
                        Image(systemName: liveResult.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                        Text("\(liveResult.string.isEmpty ? "ε (Empty)" : liveResult.string) - \(liveResult.passed ? "Passed" : "Failed")")
                    }
                    .font(.title2.bold())
                    .padding()
                    .background(liveResult.passed ? Color.green : Color.red)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                    .shadow(radius: 10)
                    .padding(.bottom, 190)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                .zIndex(2)
            }
            
            if !isOverlayExpanded, !gameManager.isGeneratingAILevel, let level = gameManager.currentLevel, gameManager.currentMode != .blankCanvas {
                if isCompactPhonePortrait {
                    VStack(alignment: .leading, spacing: 8) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(level.ruleDescription)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text("Alphabet: Σ = { \(level.alphabet.map { String($0) }.joined(separator: ", ")) }")
                                .font(.caption.monospaced().bold())
                                .foregroundColor(.blue)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(Color(UIColor.systemBackground).opacity(0.9))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .shadow(radius: 5)
                        .onTapGesture {
                            withAnimation(.spring()) {
                                isOverlayExpanded = true
                            }
                        }
                        
                        HStack(spacing: 8) {
                            if gameManager.currentMode == .campaign {
                                Button(action: {
                                    withAnimation {
                                        gameManager.drawSolution(into: vm)
                                    }
                                }) {
                                    Label("Auto-Draw", systemImage: "pencil.and.outline")
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 9)
                                        .background(Color.orange)
                                        .foregroundColor(.white)
                                        .clipShape(Capsule())
                                        .shadow(radius: 4)
                                }
                            }
                            
                            if gameManager.currentMode == .endlessAI {
                                Button(action: {
                                    Task {
                                        withAnimation {
                                            vm.clearCanvas()
                                        }
                                        await gameManager.presentNextAILevel()
                                        withAnimation(.spring()) {
                                            isOverlayExpanded = true
                                        }
                                    }
                                }) {
                                    Label(
                                        allTestsPassed ? "Next" : "Skip",
                                        systemImage: allTestsPassed ? "arrow.right.circle.fill" : "forward.end.fill"
                                    )
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(allTestsPassed ? Color.green : Color.purple)
                                    .foregroundColor(.white)
                                    .clipShape(Capsule())
                                    .shadow(radius: 4)
                                }
                            }
                            
                            Button(action: {
                                withAnimation(.spring()) {
                                    isOverlayExpanded = true
                                }
                            }) {
                                Label("Question", systemImage: "questionmark.circle.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(Color.blue)
                                    .foregroundColor(.white)
                                    .clipShape(Capsule())
                                    .shadow(radius: 4)
                            }
                            
                            Spacer()
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 56)
                    .zIndex(1)
                } else if isPhoneLandscape {
                    VStack {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(level.ruleDescription)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Text("Σ = { \(level.alphabet.map { String($0) }.joined(separator: ", ")) }")
                                    .font(.caption.monospaced().bold())
                                    .foregroundColor(.blue)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color(UIColor.systemBackground).opacity(0.9))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .shadow(radius: 4)
                            .onTapGesture {
                                withAnimation(.spring()) {
                                    isOverlayExpanded = true
                                }
                            }
                            
                            Spacer(minLength: 4)
                            
                            if gameManager.currentMode == .campaign {
                                Button(action: {
                                    withAnimation {
                                        gameManager.drawSolution(into: vm)
                                    }
                                }) {
                                    Label("Auto-Draw", systemImage: "pencil.and.outline")
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(Color.orange)
                                        .foregroundColor(.white)
                                        .clipShape(Capsule())
                                        .shadow(radius: 4)
                                }
                            }
                            
                            if gameManager.currentMode == .endlessAI {
                                Button(action: {
                                    Task {
                                        withAnimation {
                                            vm.clearCanvas()
                                        }
                                        await gameManager.presentNextAILevel()
                                        withAnimation(.spring()) {
                                            isOverlayExpanded = true
                                        }
                                    }
                                }) {
                                    Label(
                                        allTestsPassed ? "Next" : "Skip",
                                        systemImage: allTestsPassed ? "arrow.right.circle.fill" : "forward.end.fill"
                                    )
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(allTestsPassed ? Color.green : Color.purple)
                                    .foregroundColor(.white)
                                    .clipShape(Capsule())
                                    .shadow(radius: 4)
                                }
                            }
                            
                            Button(action: {
                                withAnimation(.spring()) {
                                    isOverlayExpanded = true
                                }
                            }) {
                                Label("Question", systemImage: "questionmark.circle.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Color.blue)
                                    .foregroundColor(.white)
                                    .clipShape(Capsule())
                                    .shadow(radius: 4)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 58)
                        Spacer()
                    }
                    .zIndex(1)
                } else {
                    VStack {
                        HStack {
                            
                            VStack(alignment: .leading, spacing: 6) {
                                Text(level.ruleDescription)
                                    .font(.title2.weight(.semibold))
                                Text("Alphabet: Σ = { \(level.alphabet.map { String($0) }.joined(separator: ", ")) }")
                                    .font(.headline.monospaced().bold())
                                    .foregroundColor(.blue)
                            }
                            .padding()
                            .background(Color(UIColor.systemBackground).opacity(0.9))
                            .clipShape(RoundedRectangle(cornerRadius: 15))
                            .shadow(radius: 5)
                            
                            Spacer()
                            
                            
                            if gameManager.currentMode == .campaign {
                                Button(action: {
                                    withAnimation {
                                        gameManager.drawSolution(into: vm)
                                    }
                                }) {
                                    HStack {
                                        Image(systemName: "pencil.and.outline")
                                        Text("Auto-Draw DFA")
                                    }
                                    .font(.headline)
                                    .padding()
                                    .background(Color.orange)
                                    .foregroundColor(.white)
                                    .clipShape(Capsule())
                                    .shadow(radius: 5)
                                }
                            }
                            
                            
                            if gameManager.currentMode == .endlessAI {

                                Button(action: {
                                    Task {
                                        withAnimation {
                                            vm.clearCanvas()
                                        }
                                        await gameManager.presentNextAILevel()
                                        withAnimation(.spring()) {
                                            isOverlayExpanded = true
                                        }
                                    }
                                }) {
                                    HStack {
                                        Image(systemName: allTestsPassed ? "arrow.right.circle.fill" : "forward.end.fill")
                                        Text(allTestsPassed ? "Next Level" : "Skip Question")
                                    }
                                    .font(.headline)
                                    .padding()
                                    .background(allTestsPassed ? Color.green : Color.purple)
                                    .foregroundColor(.white)
                                    .clipShape(Capsule())
                                    .shadow(radius: 5)
                                }
                            }
                            
                            
                            Button(action: {
                                withAnimation(.spring()) {
                                    isOverlayExpanded = true
                                }
                            }) {
                                HStack {
                                    Image(systemName: "questionmark.circle.fill")
                                    Text("Show Question")
                                }
                                .font(.headline)
                                .padding()
                                .background(Color.blue)
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                                .shadow(radius: 5)
                            }
                        }
                        .padding()
                        .padding(.top, 80)
                        Spacer()
                    }
                    .zIndex(1)
                }
            }
            
            
            if isOverlayExpanded, !gameManager.isGeneratingAILevel, let level = gameManager.currentLevel, gameManager.currentMode != .blankCanvas {
                Color.black.opacity(0.4)
                    .ignoresSafeArea()
                    .zIndex(2)
                    .onTapGesture {
                        withAnimation(.spring()) {
                            isOverlayExpanded = false
                        }
                    }
                
                VStack(spacing: 20) {
                    HStack {
                        Text(level.title)
                            .font(.title2.bold())
                        Spacer()
                        Button(action: {
                            withAnimation(.spring()) {
                                isOverlayExpanded = false
                            }
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title)
                                .foregroundColor(.gray)
                        }
                    }
                    
                    if let flavor = level.flavorText, !flavor.isEmpty {
                        Text(flavor)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.top, 2)
                    }
                    
                    Text(level.ruleDescription)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 6)
                        
                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            Text("Alphabet:")
                                .font(.caption.bold())
                                .foregroundColor(.secondary)
                            Text("Σ = { \(level.alphabet.map { String($0) }.joined(separator: ", ")) }")
                                .font(.caption.monospaced().bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.blue.opacity(0.12))
                                .foregroundColor(.blue)
                                .clipShape(Capsule())
                        }
                        
                        if let difficulty = level.difficulty {
                            let stateCount = level.referenceDFA?.stateCount
                            let diffLabel = stateCount.map { "\(difficulty.rawValue.capitalized) · \($0) states" } ?? difficulty.rawValue.capitalized
                            Text(diffLabel)
                                .font(.caption.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(difficulty == .easy ? Color.green.opacity(0.15) : (difficulty == .medium ? Color.orange.opacity(0.15) : Color.red.opacity(0.15)))
                                .foregroundColor(difficulty == .easy ? .green : (difficulty == .medium ? .orange : .red))
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.bottom, 4)
                        
                    if gameManager.currentMode == .endlessAI {
                        HStack(spacing: 8) {
                            Image(systemName: gameManager.useLegacyPuzzleGenerator ? "clock.arrow.circlepath" : "wand.and.stars")
                            Text(gameManager.useLegacyPuzzleGenerator ? "Legacy Pipeline" : gameManager.currentPuzzleSourceLabel)
                        }
                        .font(.caption.bold())
                        .foregroundColor(gameManager.useLegacyPuzzleGenerator ? .orange : (level.flavorText != nil ? .purple : .teal))
                        .padding(.top, -10)
                        .padding(.bottom, 5)
                    }
                    
                    if let ce = gameManager.exactGraderCounterexample {
                        VStack(spacing: 8) {
                            let shown = ce.input.isEmpty ? "ε (empty string)" : "'\(ce.input)'"
                            let expected = ce.expectedAccepted ? "ACCEPT" : "REJECT"
                            let actual = ce.actualAccepted ? "ACCEPT" : "REJECT"
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(.orange)
                                Text("Almost! Failed on \(shown)")
                                    .font(.subheadline.bold())
                            }
                            Text("Expected \(expected), your machine did \(actual).")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            
                            if gameManager.isHintRevealed, let hint = gameManager.currentHint {
                                Text(hint)
                                    .font(.caption.italic())
                                    .multilineTextAlignment(.center)
                                    .padding(.top, 2)
                            } else if gameManager.currentHint != nil {
                                Button(action: {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        gameManager.revealHint()
                                    }
                                }) {
                                    HStack(spacing: 6) {
                                        Image(systemName: "lightbulb.fill")
                                        Text("Get Hint")
                                    }
                                    .font(.caption.bold())
                                }
                                .buttonStyle(.bordered)
                                .tint(.purple)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity)
                        .background(Color.orange.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    } else if let graderError = gameManager.exactGraderError {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundColor(.red)
                            Text(graderError)
                                .font(.caption.bold())
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity)
                        .background(Color.red.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    
                    Divider()
                    
                    
                    HStack(spacing: 40) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Must Accept:")
                                .font(.subheadline.bold())
                                .foregroundColor(.green)
                            ForEach(level.passingStrings, id: \.self) { str in
                                TestStringRow(string: str, result: gameManager.testResults[str] ?? .pending)
                            }
                        }
                        
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Must Reject:")
                                .font(.subheadline.bold())
                                .foregroundColor(.red)
                            ForEach(level.failingStrings, id: \.self) { str in
                                TestStringRow(string: str, result: gameManager.testResults[str] ?? .pending)
                            }
                        }
                    }
                    
                    Divider()
                    
                    
                    if gameManager.isLiveTesting {
                        Button(action: {}) {
                            HStack {
                                ProgressView()
                                    .tint(.white)
                                Text("Evaluating...")
                            }
                            .font(.title3.bold())
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.gray)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 15))
                        }
                        .disabled(true)
                    } else if allTestsPassed {
                        HStack(spacing: 15) {
                            Button(action: {
                                guard vm.validateDFAMachine() else {
                                    withAnimation { isOverlayExpanded = false }
                                    return
                                }
                                
                                withAnimation {
                                    isOverlayExpanded = false
                                }
                                
                                Task {
                                    let _ = await gameManager.runTestsSequentially(vm: vm)
                                    try? await Task.sleep(nanoseconds: 800_000_000)
                                    await MainActor.run {
                                        withAnimation(.spring()) {
                                            isOverlayExpanded = true
                                        }
                                    }
                                }
                            }) {
                                HStack {
                                    Image(systemName: "arrow.clockwise.circle.fill")
                                    Text("Evaluate Again")
                                }
                                .font(.title3.bold())
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.blue)
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 15))
                            }
                            
                            Button(action: {
                                if gameManager.currentMode == .campaign {
                                    withAnimation {
                                        gameManager.loadCampaignLevel(index: gameManager.campaignIndex + 1)
                                        vm.clearCanvas()
                                        gameManager.resetTests()
                                        isOverlayExpanded = true
                                    }
                                } else {
                                    Task {
                                        withAnimation {
                                            vm.clearCanvas()
                                            gameManager.resetTests()
                                            isOverlayExpanded = false
                                        }
                                        await gameManager.presentNextAILevel()
                                        withAnimation(.spring()) {
                                            isOverlayExpanded = true
                                        }
                                    }
                                }
                            }) {
                                HStack {
                                    Image(systemName: "arrow.right.circle.fill")
                                    Text("Next Level")
                                }
                                .font(.title3.bold())
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.green)
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 15))
                            }
                        }
                    } else {
                        Button(action: {
                            guard vm.validateDFAMachine() else {
                                withAnimation { isOverlayExpanded = false }
                                return
                            }
                            
                            withAnimation {
                                isOverlayExpanded = false
                            }
                            
                            Task {
                                let _ = await gameManager.runTestsSequentially(vm: vm)
                                
                                
                                try? await Task.sleep(nanoseconds: 800_000_000)
                                await MainActor.run {
                                    withAnimation(.spring()) {
                                        isOverlayExpanded = true
                                    }
                                }
                            }
                        }) {
                            HStack {
                                Image(systemName: allTestsEvaluated ? "arrow.clockwise.circle.fill" : "play.circle.fill")
                                Text(allTestsEvaluated ? "Try Again" : "Evaluate DFA")
                            }
                            .font(.title3.bold())
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(allTestsEvaluated ? Color.orange : Color.blue)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 15))
                        }
                    }
                }
                .padding(isPhone ? (isCompactPhonePortrait ? 20 : 24) : 30)
                .background(Color(UIColor.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 25))
                .shadow(radius: 20)
                .padding(isPhone ? (isCompactPhonePortrait ? 20 : 24) : 40)
                .modifier(PhoneScrollableCardModifier(isPhone: isPhone))
                .zIndex(3)
                .transition(.scale.combined(with: .opacity))
            }
            
            if gameManager.isGeneratingAILevel {
                ZStack {
                    Color(UIColor.systemBackground).opacity(0.85)
                        .ignoresSafeArea()
                    
                    VStack(spacing: 25) {
                        ProgressView()
                            .scaleEffect(2.0)
                            .tint(.purple)
                        
                        Text("Generating AI Puzzle...")
                            .font(.title2.bold())
                            .foregroundColor(.primary)
                            
                        Text("Designing a new DFA constraint rule and test cases.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 20)
                    }
                    .padding(40)
                    .background(Color(UIColor.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 25))
                    .shadow(color: Color.black.opacity(0.2), radius: 20, x: 0, y: 10)
                }
                .zIndex(4)
                .transition(.opacity)
            }
        }
        .onAppear {
            if let solution = initialSavedSolution {
                gameManager.loadSavedSolution(solution, into: vm)
                return
            }
            
            gameManager.currentMode = initialMode
            vm.clearCanvas()
            gameManager.resetTests()
            
            if gameManager.currentMode == .endlessAI {
                if gameManager.currentLevel == nil || !gameManager.wasGeneratedByAI {
                    Task {
                        await gameManager.presentNextAILevel()
                    }
                }
            } else if gameManager.currentMode == .campaign {
                if gameManager.currentLevel == nil || gameManager.wasGeneratedByAI {
                    let saved = UserDefaults.standard.integer(forKey: "savedCampaignIndex")
                    gameManager.loadCampaignLevel(index: saved)
                }
            }
        }

        .onDisappear {
            UIResponder.dismissKeyboard()
            gameManager.cancelPrefetchTasks()
        }
        .onChange(of: isOverlayExpanded) { _, isExpanded in
            if isExpanded { UIResponder.dismissKeyboard() }
        }
        .onChange(of: gameManager.currentLevel?.id) { _, _ in
            UIResponder.dismissKeyboard()
        }
        .onChange(of: gameManager.isGeneratingAILevel) { _, isGenerating in
            if isGenerating { UIResponder.dismissKeyboard() }
        }
        .environmentObject(gameManager)
    }
}

struct TestStringRow: View {
    let string: String
    let result: TestResult
    
    var body: some View {
        HStack {
            Text(string.isEmpty ? "ε (Empty)" : string)
                .font(.system(.body, design: .monospaced))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.gray.opacity(0.2))
                .clipShape(Capsule())
            
            Spacer()
            
            switch result {
            case .pending:
                Image(systemName: "circle.dashed")
                    .foregroundColor(.gray)
            case .passed:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
            case .failed:
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.red)
            }
        }
        .frame(width: 150)
    }
}

private struct PhoneScrollableCardModifier: ViewModifier {
    let isPhone: Bool
    
    func body(content: Content) -> some View {
        if isPhone {
            ScrollView {
                content
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        } else {
            content
        }
    }
}
