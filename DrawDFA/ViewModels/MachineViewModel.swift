import SwiftUI

@MainActor
class MachineViewModel: ObservableObject {
    @Published var nodes: [StateNode] = []
    @Published var transitions: [Transition] = []
    
    
    @Published var simulationStatus: SimulationStatus = .idle
    @Published var currentActiveNodeID: UUID?
    @Published var currentActiveTransitionID: UUID?
    @Published var remainingInputString: String = ""
    @Published var testString: String = ""
    
    nonisolated static let minCanvasScale: CGFloat = 0.4
    nonisolated static let maxCanvasScale: CGFloat = 2.5
    
    @Published var enforceStrictDFA: Bool = false
    @Published var toastMessage: String? = nil
    @Published var toastColor: Color = .red
    @Published var canvasOffset: CGSize = .zero
    @Published var canvasScale: CGFloat = 1.0
    
    var isCanvasTransformed: Bool {
        canvasOffset != .zero || abs(canvasScale - 1.0) > 0.001
    }
    
    nonisolated static func clampCanvasScale(_ scale: CGFloat) -> CGFloat {
        min(max(scale, minCanvasScale), maxCanvasScale)
    }
    
    nonisolated static func screenToWorld(_ point: CGPoint, offset: CGSize, scale: CGFloat) -> CGPoint {
        let safeScale = max(scale, 0.001)
        return CGPoint(
            x: (point.x - offset.width) / safeScale,
            y: (point.y - offset.height) / safeScale
        )
    }
    
    /// Adjusts camera offset so `anchor` in screen coordinates stays pinned over the same world point while zooming.
    nonisolated static func zoomedOffset(
        from currentOffset: CGSize,
        currentScale: CGFloat,
        newScale: CGFloat,
        anchor: CGPoint
    ) -> CGSize {
        let worldAnchor = screenToWorld(anchor, offset: currentOffset, scale: currentScale)
        return CGSize(
            width: anchor.x - worldAnchor.x * newScale,
            height: anchor.y - worldAnchor.y * newScale
        )
    }
    
    private var nodeCounter = 0
    private var autoResetTask: Task<Void, Never>?
    private var toastDismissTask: Task<Void, Never>?
    
    
    @Published var drawStartNodeID: UUID?
    @Published var currentDragLocation: CGPoint?
    
    init() {
        
    }
    
    func addNode(at position: CGPoint) {
        if nodes.isEmpty {
            nodeCounter = 0
        }
        let newNode = StateNode(
            name: "q\(nodeCounter)",
            position: position,
            isStartState: nodes.isEmpty,
            isAcceptingState: false
        )
        nodes.append(newNode)
        nodeCounter += 1
    }
    
    func recenterCanvas() {
        canvasOffset = .zero
        canvasScale = 1.0
    }
    
    func clearCanvas() {
        nodes.removeAll()
        transitions.removeAll()
        nodeCounter = 0
        drawStartNodeID = nil
        currentDragLocation = nil
        canvasOffset = .zero
        canvasScale = 1.0
        resetSimulation()
    }
    
    /// Updates `nodeCounter` after nodes are replaced programmatically (e.g., Auto-Draw or loading a saved solution)
    /// so the next user-added node never duplicates an existing `q<N>` name.
    func syncNodeCounter() {
        var nextIndex = 0
        for node in nodes {
            if node.name.hasPrefix("q"), let number = Int(node.name.dropFirst()) {
                nextIndex = max(nextIndex, number + 1)
            }
        }
        nodeCounter = max(nextIndex, nodes.count)
    }
    
    /// Appends a saved diagram onto the canvas without replacing the active puzzle.
    /// Assigns fresh UUIDs, renumbers sequentially from the next free `q<N>`, shifts right to avoid overlap,
    /// and preserves the single-start-state invariant when nodes already exist.
    func appendDiagram(nodes importedNodes: [StateNode], transitions importedTransitions: [Transition]) {
        guard !importedNodes.isEmpty else { return }
        
        let wasEmpty = nodes.isEmpty
        let hasExistingStart = nodes.contains(where: { $0.isStartState })
        
        let startIndex: Int
        let offsetX: CGFloat
        let offsetY: CGFloat
        
        if wasEmpty {
            recenterCanvas()
            startIndex = 0
            offsetX = 0
            offsetY = 0
        } else {
            var nextIndex = nodeCounter
            for node in nodes {
                if node.name.hasPrefix("q"), let number = Int(node.name.dropFirst()) {
                    nextIndex = max(nextIndex, number + 1)
                }
            }
            startIndex = max(nextIndex, nodes.count)
            
            let existingMaxX = nodes.map(\.position.x).max() ?? 0
            let existingMinY = nodes.map(\.position.y).min() ?? 0
            let existingMaxY = nodes.map(\.position.y).max() ?? 0
            
            let importedMinX = importedNodes.map(\.position.x).min() ?? 0
            let importedMinY = importedNodes.map(\.position.y).min() ?? 0
            let importedMaxY = importedNodes.map(\.position.y).max() ?? 0
            
            offsetX = (existingMaxX - importedMinX) + 260
            offsetY = ((existingMinY + existingMaxY) / 2) - ((importedMinY + importedMaxY) / 2)
        }
        
        var idMap: [UUID: UUID] = [:]
        var mappedNodes: [StateNode] = []
        mappedNodes.reserveCapacity(importedNodes.count)
        
        for (offset, node) in importedNodes.enumerated() {
            let newID = UUID()
            idMap[node.id] = newID
            mappedNodes.append(
                StateNode(
                    id: newID,
                    name: "q\(startIndex + offset)",
                    position: CGPoint(x: node.position.x + offsetX, y: node.position.y + offsetY),
                    isStartState: (wasEmpty || !hasExistingStart) ? node.isStartState : false,
                    isAcceptingState: node.isAcceptingState
                )
            )
        }
        
        if wasEmpty, !mappedNodes.contains(where: { $0.isStartState }) {
            mappedNodes[0].isStartState = true
        }
        
        var mappedTransitions: [Transition] = []
        mappedTransitions.reserveCapacity(importedTransitions.count)
        for transition in importedTransitions {
            guard let newFrom = idMap[transition.fromNodeID],
                  let newTo = idMap[transition.toNodeID] else { continue }
            mappedTransitions.append(
                Transition(
                    id: UUID(),
                    fromNodeID: newFrom,
                    toNodeID: newTo,
                    symbols: transition.symbols
                )
            )
        }
        
        nodes.append(contentsOf: mappedNodes)
        transitions.append(contentsOf: mappedTransitions)
        syncNodeCounter()
        resetSimulation()
    }
    
    func toggleAcceptingState(for nodeID: UUID) {
        guard let index = nodes.firstIndex(where: { $0.id == nodeID }) else { return }
        nodes[index].isAcceptingState.toggle()
    }
    
    func setStartState(to nodeID: UUID) {
        for i in 0..<nodes.count {
            nodes[i].isStartState = (nodes[i].id == nodeID)
        }
    }
    
    func deleteNode(id: UUID) {
        
        transitions.removeAll(where: { $0.fromNodeID == id || $0.toNodeID == id })
        
        
        nodes.removeAll(where: { $0.id == id })
        
        
        if !nodes.isEmpty && !nodes.contains(where: { $0.isStartState }) {
            nodes[0].isStartState = true
        }
        
        
        resetSimulation()
    }
    
    func deleteTransition(id: UUID) {
        transitions.removeAll(where: { $0.id == id })
        resetSimulation()
    }
    
    /// Removes a single symbol from a transition, deleting the transition entirely if no symbols remain.
    func removeSymbol(_ symbol: Character, from transitionID: UUID) {
        guard let index = transitions.firstIndex(where: { $0.id == transitionID }) else { return }
        transitions[index].symbols.removeAll(where: { $0 == symbol })
        if transitions[index].symbols.isEmpty {
            transitions.remove(at: index)
        }
        resetSimulation()
    }
    
    func moveNode(id: UUID, to position: CGPoint) {
        guard let index = nodes.firstIndex(where: { $0.id == id }) else { return }
        nodes[index].position = position
    }
    
    func addTransition(from start: UUID, to end: UUID, symbols: [Character]) {
        
        
        let uniqueSymbols = Array(Set(symbols)).sorted()
        
        for sym in uniqueSymbols {
            
            for i in (0..<transitions.count).reversed() {
                if transitions[i].fromNodeID == start {
                    transitions[i].symbols.removeAll(where: { $0 == sym })
                    
                    if transitions[i].symbols.isEmpty {
                        transitions.remove(at: i)
                    }
                }
            }
        }
        
        guard !uniqueSymbols.isEmpty else { return }
        
        
        if let existingIndex = transitions.firstIndex(where: { $0.fromNodeID == start && $0.toNodeID == end }) {
            transitions[existingIndex].symbols.append(contentsOf: uniqueSymbols)
            transitions[existingIndex].symbols = Array(Set(transitions[existingIndex].symbols)).sorted()
        } else {
            let transition = Transition(fromNodeID: start, toNodeID: end, symbols: uniqueSymbols)
            transitions.append(transition)
        }
    }
    
    func loadDemo() {
        clearCanvas()
        
        
        let q0 = StateNode(name: "q0", position: CGPoint(x: 200, y: 300), isStartState: true, isAcceptingState: false)
        let q1 = StateNode(name: "q1", position: CGPoint(x: 400, y: 300), isStartState: false, isAcceptingState: false)
        let q2 = StateNode(name: "q2", position: CGPoint(x: 600, y: 300), isStartState: false, isAcceptingState: true)
        
        nodes = [q0, q1, q2]
        nodeCounter = 3
        
        
        transitions.append(Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["1"]))
        transitions.append(Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["0"]))
        
        transitions.append(Transition(fromNodeID: q1.id, toNodeID: q1.id, symbols: ["0"]))
        transitions.append(Transition(fromNodeID: q1.id, toNodeID: q2.id, symbols: ["1"]))
        
        
        transitions.append(Transition(fromNodeID: q2.id, toNodeID: q1.id, symbols: ["0"]))
        transitions.append(Transition(fromNodeID: q2.id, toNodeID: q0.id, symbols: ["1"]))
        
        testString = "1101"
        resetSimulation()
    }
    
    func resetSimulation() {
        autoResetTask?.cancel()
        autoResetTask = nil
        toastDismissTask?.cancel()
        toastDismissTask = nil
        simulationStatus = .idle
        currentActiveNodeID = nil
        currentActiveTransitionID = nil
        remainingInputString = ""
        toastMessage = nil
    }
    
    func showToast(_ message: String, color: Color = .red, duration: Double = 2.5) {
        toastDismissTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            self.toastColor = color
            self.toastMessage = message
        }
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            if self.toastMessage == message {
                withAnimation(.easeOut(duration: 0.25)) {
                    self.toastMessage = nil
                }
            }
        }
    }
    
    func validateDFAMachine(alphabet: [Character]? = nil) -> Bool {
        let activeAlphabet = alphabet ?? GameManager.shared.currentLevel?.alphabet ?? ["0", "1"]
        let alphabetSet = Set(activeAlphabet)
        for node in nodes {
            let outTransitions = transitions.filter { $0.fromNodeID == node.id }
            
            // Catch out-of-alphabet typos immediately before running simulation animations.
            for transition in outTransitions {
                if let invalidSymbol = transition.symbols.first(where: { !alphabetSet.contains($0) }) {
                    let allowedStr = activeAlphabet.map { String($0) }.joined(separator: ", ")
                    let message = "Invalid DFA: State '\(node.name)' uses symbol '\(invalidSymbol)', which is not in { \(allowedStr) }."
                    showToast(message, color: .red, duration: 4.0)
                    return false
                }
            }
            
            var missingSymbols: [Character] = []
            
            for symbol in activeAlphabet {
                if !outTransitions.contains(where: { $0.symbols.contains(symbol) }) {
                    missingSymbols.append(symbol)
                }
            }
            
            if !missingSymbols.isEmpty {
                let symbolStr = missingSymbols.map { "'\($0)'" }.joined(separator: ", ")
                let message = "Invalid DFA: State '\(node.name)' is missing a transition for \(symbolStr)."
                showToast(message, color: .red, duration: 4.0)
                return false
            }
        }
        return true
    }
    
    func playSimulation() async {
        guard simulationStatus != .running else { return }
        if enforceStrictDFA {
            guard validateDFAMachine() else { return }
        }
        
        resetSimulation()
        simulationStatus = .running
        remainingInputString = testString
        
        struct EngineResult {
            let steps: [SimulationStep]
            let status: SimulationStatus
        }
        
        
        let input = testString
        let currentNodes = nodes
        let currentTransitions = transitions
        
        let result = await Task.detached {
            let (steps, status) = AutomatonEngine.generateSteps(
                for: input,
                nodes: currentNodes,
                transitions: currentTransitions
            )
            return EngineResult(steps: steps, status: status)
        }.value
        
        
        for step in result.steps {
            
            guard simulationStatus == .running else { return } 
            
            withAnimation(.easeInOut(duration: 0.3)) {
                self.currentActiveNodeID = step.activeNodeID
                self.currentActiveTransitionID = step.activeTransitionID
                self.remainingInputString = step.remainingInput
            }
            
            
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        
        
        if simulationStatus == .running {
            withAnimation(.spring()) {
                simulationStatus = result.status
                self.currentActiveTransitionID = nil
            }
            autoResetTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard !Task.isCancelled, let self else { return }
                guard self.simulationStatus != .running && self.simulationStatus != .idle else { return }
                withAnimation(.easeOut(duration: 0.4)) {
                    self.resetSimulation()
                }
            }
        }
    }
}
