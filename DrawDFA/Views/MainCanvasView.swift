import SwiftUI

struct MainCanvasView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    
    private var isCompactPhonePortrait: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
            && horizontalSizeClass == .compact
            && verticalSizeClass == .regular
    }
    @ObservedObject var vm: MachineViewModel
    @ObservedObject private var gameManager = GameManager.shared
    @State private var showingSymbolAlert = false
    @State private var pendingTransitionStart: UUID?
    @State private var pendingTransitionEnd: UUID?
    @State private var transitionSymbolParam: String = ""
    
    
    private struct PinchState {
        var magnification: CGFloat = 1.0
        var anchor: CGPoint? = nil
    }
    
    @State private var isDrawModeEnabled = false
    @State private var showingInfoSheet = false
    @State private var showingSavedSolutionsSheet = false
    @State private var editingTransition: EditingTransitionRef? = nil
    @FocusState private var isTestStringFocused: Bool
    @GestureState private var activePanDelta: CGSize = .zero
    @GestureState private var pinchState = PinchState()
    
    private func dismissKeyboard() {
        isTestStringFocused = false
        UIResponder.dismissKeyboard()
    }
    
    private var currentTransform: (offset: CGSize, scale: CGFloat) {
        guard let anchor = pinchState.anchor else {
            return (
                CGSize(
                    width: vm.canvasOffset.width + activePanDelta.width,
                    height: vm.canvasOffset.height + activePanDelta.height
                ),
                vm.canvasScale
            )
        }
        let clampedScale = MachineViewModel.clampCanvasScale(vm.canvasScale * pinchState.magnification)
        let zoomed = MachineViewModel.zoomedOffset(
            from: vm.canvasOffset,
            currentScale: vm.canvasScale,
            newScale: clampedScale,
            anchor: anchor
        )
        return (
            CGSize(
                width: zoomed.width + activePanDelta.width,
                height: zoomed.height + activePanDelta.height
            ),
            clampedScale
        )
    }
    
    var onLoadSavedSolution: ((SavedDFASolution) -> Void)? = nil
    
    init(vm: MachineViewModel, onLoadSavedSolution: ((SavedDFASolution) -> Void)? = nil) {
        self.vm = vm
        self.onLoadSavedSolution = onLoadSavedSolution
    }
    
    var body: some View {
        ZStack {
            // MARK: - Background Dynamic Colors
            backgroundGlow
            
            // MARK: - The Canvas Board
            GeometryReader { proxy in
                let transform = currentTransform
                boardArea(offset: transform.offset, scale: transform.scale)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .background(Color(white: 0.1).opacity(0.1))
                    .contentShape(Rectangle())
                    .clipped()
                    .onTapGesture { location in
                        if isTestStringFocused {
                            dismissKeyboard()
                            return
                        }
                        guard vm.simulationStatus != .running else { return }
                        let worldPoint = MachineViewModel.screenToWorld(
                            location,
                            offset: transform.offset,
                            scale: transform.scale
                        )
                        withAnimation(.spring()) {
                            vm.addNode(at: worldPoint)
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 6)
                            .updating($activePanDelta) { value, state, _ in
                                state = value.translation
                            }
                            .onChanged { _ in
                                if isTestStringFocused {
                                    dismissKeyboard()
                                }
                            }
                            .onEnded { value in
                                vm.canvasOffset.width += value.translation.width
                                vm.canvasOffset.height += value.translation.height
                            }
                    )
                    .simultaneousGesture(
                        MagnifyGesture()
                            .updating($pinchState) { value, state, _ in
                                let anchor = CGPoint(
                                    x: value.startAnchor.x * proxy.size.width,
                                    y: value.startAnchor.y * proxy.size.height
                                )
                                state = PinchState(magnification: value.magnification, anchor: anchor)
                            }
                            .onEnded { value in
                                let anchor = CGPoint(
                                    x: value.startAnchor.x * proxy.size.width,
                                    y: value.startAnchor.y * proxy.size.height
                                )
                                let newScale = MachineViewModel.clampCanvasScale(vm.canvasScale * value.magnification)
                                vm.canvasOffset = MachineViewModel.zoomedOffset(
                                    from: vm.canvasOffset,
                                    currentScale: vm.canvasScale,
                                    newScale: newScale,
                                    anchor: anchor
                                )
                                vm.canvasScale = newScale
                            }
                    )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            
            // MARK: - Pinned Status & Toast Pills
            statusOverlays
            
            // MARK: - Top Dashboard
            VStack {
                if isCompactPhonePortrait {
                    compactTopHeader
                } else {
                    regularTopHeader
                }
                
                Spacer()
                
                // MARK: - Bottom Controls (Option 1: Individual Floating Liquid Glass Controls)
                if isCompactPhonePortrait {
                    compactBottomControls
                } else {
                    regularBottomControls
                }
            }
        }
        .alert("Add Transition", isPresented: $showingSymbolAlert) {
            let alphabetPrompt = (gameManager.currentLevel?.alphabet ?? ["0", "1"]).map { String($0) }.joined(separator: ", ")
            TextField("Symbols (e.g. \(alphabetPrompt))", text: $transitionSymbolParam)
                .keyboardType(.asciiCapable)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
            Button("Add") {
                if let start = pendingTransitionStart, let end = pendingTransitionEnd {
                    let chars: [Character] = transitionSymbolParam.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "").map { $0 }
                    if !chars.isEmpty {
                        withAnimation {
                            vm.addTransition(from: start, to: end, symbols: chars)
                        }
                    }
                }
                pendingTransitionStart = nil
                pendingTransitionEnd = nil
                transitionSymbolParam = ""
            }
            Button("Cancel", role: .cancel) {
                pendingTransitionStart = nil
                pendingTransitionEnd = nil
                transitionSymbolParam = ""
            }
        } message: {
            let alphabetPrompt = (gameManager.currentLevel?.alphabet ?? ["0", "1"]).map { String($0) }.joined(separator: ", ")
            Text("Enter the input symbol(s) for this path (Allowed: \(alphabetPrompt)).")
        }
        .sheet(isPresented: $showingInfoSheet) {
            HelpInstructionsView()
        }
        .sheet(isPresented: $showingSavedSolutionsSheet) {
            SavedSolutionsView(
                loadButtonTitle: "Add Diagram to Canvas",
                onLoadSolution: onLoadSavedSolution
            )
        }
        .sheet(item: $editingTransition) { ref in
            TransitionSymbolsSheet(transitionID: ref.id, vm: vm)
        }
        .onChange(of: showingInfoSheet) { _, isPresented in
            if isPresented { dismissKeyboard() }
        }
        .onChange(of: showingSavedSolutionsSheet) { _, isPresented in
            if isPresented { dismissKeyboard() }
        }
        .onChange(of: showingSymbolAlert) { _, isPresented in
            if isPresented { dismissKeyboard() }
        }
        .onChange(of: editingTransition?.id) { _, newID in
            if newID != nil { dismissKeyboard() }
        }
    }
    
    // MARK: - Subviews
    
    private var regularTopHeader: some View {
        HStack(spacing: 12) {
            Button(action: {
                dismissKeyboard()
                dismiss()
            }) {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Back")
            
            Text("Automata Lab")
                .font(.title2.bold())
            
            Spacer()
            
            Button(action: {
                dismissKeyboard()
                showingSavedSolutionsSheet = true
            }) {
                Image(systemName: "bookmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Saved Solutions")
            
            Button(action: {
                dismissKeyboard()
                showingInfoSheet = true
            }) {
                Image(systemName: "info.circle")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Help & Info")
            
            Button(action: {
                dismissKeyboard()
                withAnimation(.easeInOut(duration: 0.2)) {
                    isDrawModeEnabled.toggle()
                }
            }) {
                Label("Draw Mode", systemImage: "pencil.and.outline")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isDrawModeEnabled ? .white : .orange)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
            }
            .buttonStyle(.plain)
            .glassEffect(
                isDrawModeEnabled ? .regular.tint(.orange).interactive() : .regular.interactive(),
                in: .capsule
            )
            .accessibilityLabel("Draw Mode")
            .accessibilityValue(isDrawModeEnabled ? "On" : "Off")
            .help("Toggle Draw Mode for connecting transitions")
            
            if gameManager.currentMode != .endlessAI {
                Button(action: {
                    dismissKeyboard()
                    vm.loadDemo()
                }) {
                    Text("Load Demo: Ends in '01'")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(.indigo).interactive(), in: .capsule)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }
    
    private var compactTopHeader: some View {
        HStack(spacing: 8) {
            Button(action: {
                dismissKeyboard()
                dismiss()
            }) {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Back")
            
            Text("Automata Lab")
                .font(.headline.bold())
                .lineLimit(1)
            
            Spacer()
            
            Button(action: {
                dismissKeyboard()
                withAnimation(.easeInOut(duration: 0.2)) {
                    isDrawModeEnabled.toggle()
                }
            }) {
                Image(systemName: "pencil.and.outline")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(isDrawModeEnabled ? .white : .orange)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .glassEffect(
                isDrawModeEnabled ? .regular.tint(.orange).interactive() : .regular.interactive(),
                in: .circle
            )
            .accessibilityLabel("Draw Mode")
            .accessibilityValue(isDrawModeEnabled ? "On" : "Off")
            
            Button(action: {
                dismissKeyboard()
                showingInfoSheet = true
            }) {
                Image(systemName: "info.circle")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Help & Info")
            
            if gameManager.currentMode == .endlessAI {
                Button(action: {
                    dismissKeyboard()
                    showingSavedSolutionsSheet = true
                }) {
                    Image(systemName: "bookmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Saved Solutions")
            } else {
                Menu {
                    Button {
                        dismissKeyboard()
                        showingSavedSolutionsSheet = true
                    } label: {
                        Label("Saved Solutions", systemImage: "bookmark")
                    }
                    
                    Button {
                        dismissKeyboard()
                        vm.loadDemo()
                    } label: {
                        Label("Load Demo: Ends in '01'", systemImage: "sparkles")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("More Options")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }
    
    private var regularBottomControls: some View {
        HStack(spacing: 14) {
            Button(action: {
                dismissKeyboard()
                withAnimation(.easeInOut(duration: 0.2)) {
                    vm.enforceStrictDFA.toggle()
                }
                if vm.enforceStrictDFA {
                    vm.showToast("Strict DFA On — Run checks all transitions & symbols.", color: .orange)
                } else {
                    vm.showToast("Strict DFA Off — allows running partial DFAs.", color: Color(white: 0.25))
                }
            }) {
                Image(systemName: vm.enforceStrictDFA ? "checkmark.seal.fill" : "checkmark.seal")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(vm.enforceStrictDFA ? .white : .orange)
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(.plain)
            .glassEffect(
                vm.enforceStrictDFA ? .regular.tint(.orange).interactive() : .regular.interactive(),
                in: .circle
            )
            .accessibilityLabel("Strict DFA Mode")
            .accessibilityValue(vm.enforceStrictDFA ? "On" : "Off")
            .help("Toggle Strict DFA validation before Run")
            
            TextField("Test string (blank = ε)", text: $vm.testString)
                .textFieldStyle(.plain)
                .font(.title3)
                .keyboardType(.asciiCapable)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .focused($isTestStringFocused)
                .onSubmit {
                    dismissKeyboard()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .frame(maxWidth: 360)
                .glassEffect(.regular.interactive(), in: .capsule)
            
            let isRunning = vm.simulationStatus == .running
            Button(action: {
                dismissKeyboard()
                if isRunning {
                    vm.resetSimulation()
                } else {
                    Task {
                        await vm.playSimulation()
                    }
                }
            }) {
                Label(
                    isRunning ? "Stop" : "Run",
                    systemImage: isRunning ? "stop.fill" : "play.fill"
                )
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(isRunning ? .red : .green).interactive(), in: .capsule)
            .animation(.easeInOut(duration: 0.2), value: isRunning)
            
            Spacer()
            
            if vm.isCanvasTransformed {
                Button(action: {
                    dismissKeyboard()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        vm.recenterCanvas()
                    }
                }) {
                    Image(systemName: "scope")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 52, height: 52)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel("Recenter Canvas")
                .help("Reset canvas view to origin")
            }
        }
        .animation(.easeInOut(duration: 0.2), value: vm.isCanvasTransformed)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }
    
    private var compactBottomControls: some View {
        HStack(spacing: 8) {
            Button(action: {
                dismissKeyboard()
                withAnimation(.easeInOut(duration: 0.2)) {
                    vm.enforceStrictDFA.toggle()
                }
                if vm.enforceStrictDFA {
                    vm.showToast("Strict DFA On — Run checks all transitions & symbols.", color: .orange)
                } else {
                    vm.showToast("Strict DFA Off — allows running partial DFAs.", color: Color(white: 0.25))
                }
            }) {
                Image(systemName: vm.enforceStrictDFA ? "checkmark.seal.fill" : "checkmark.seal")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(vm.enforceStrictDFA ? .white : .orange)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .glassEffect(
                vm.enforceStrictDFA ? .regular.tint(.orange).interactive() : .regular.interactive(),
                in: .circle
            )
            .accessibilityLabel("Strict DFA Mode")
            .accessibilityValue(vm.enforceStrictDFA ? "On" : "Off")
            
            TextField("Test string (ε)", text: $vm.testString)
                .textFieldStyle(.plain)
                .font(.subheadline)
                .keyboardType(.asciiCapable)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .focused($isTestStringFocused)
                .onSubmit {
                    dismissKeyboard()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .glassEffect(.regular.interactive(), in: .capsule)
            
            let isRunning = vm.simulationStatus == .running
            Button(action: {
                dismissKeyboard()
                if isRunning {
                    vm.resetSimulation()
                } else {
                    Task {
                        await vm.playSimulation()
                    }
                }
            }) {
                Label(
                    isRunning ? "Stop" : "Run",
                    systemImage: isRunning ? "stop.fill" : "play.fill"
                )
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(isRunning ? .red : .green).interactive(), in: .capsule)
            .animation(.easeInOut(duration: 0.2), value: isRunning)
            
            if vm.isCanvasTransformed {
                Button(action: {
                    dismissKeyboard()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        vm.recenterCanvas()
                    }
                }) {
                    Image(systemName: "scope")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel("Recenter Canvas")
            }
        }
        .animation(.easeInOut(duration: 0.2), value: vm.isCanvasTransformed)
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }
    
    private func boardArea(offset: CGSize, scale: CGFloat) -> some View {
        ZStack {
            InfiniteDotGridView(offset: offset, scale: scale)
            
            ZStack {
                ForEach(vm.transitions) { transition in
                    TransitionEdgeView(transition: transition, vm: vm) { id in
                        editingTransition = EditingTransitionRef(id: id)
                    }
                }
                
                if let startNodeID = vm.drawStartNodeID,
                   let startNode = vm.nodes.first(where: { $0.id == startNodeID }),
                   let currentLoc = vm.currentDragLocation {
                    Path { path in
                        path.move(to: startNode.position)
                        path.addLine(to: currentLoc)
                    }
                    .stroke(Color.gray.opacity(0.5), style: StrokeStyle(lineWidth: 3, dash: [10]))
                }
                
                ForEach(vm.nodes) { node in
                    StateNodeView(node: node, vm: vm, isDrawMode: isDrawModeEnabled, onDrawEdge: { startID, endID in
                        self.pendingTransitionStart = startID
                        self.pendingTransitionEnd = endID
                        self.transitionSymbolParam = "0"
                        self.showingSymbolAlert = true
                    })
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .scaleEffect(scale, anchor: .topLeading)
            .offset(offset)
        }
    }
    
    @ViewBuilder
    private var statusOverlays: some View {
        if vm.simulationStatus == .running {
            VStack {
                Spacer()
                Text("Reading: \(vm.remainingInputString)")
                    .font(.headline)
                    .padding()
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .padding(.bottom, 120)
            }
            .allowsHitTesting(false)
        } else if case .failure(let reason) = vm.simulationStatus {
            VStack {
                Spacer()
                Text("Crashed: \(reason)")
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding()
                    .background(Color.red.opacity(0.8))
                    .clipShape(Capsule())
                    .padding(.bottom, 120)
            }
            .allowsHitTesting(false)
        } else if let toast = vm.toastMessage {
            VStack {
                Spacer()
                Text(toast)
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding()
                    .background(vm.toastColor.opacity(0.92))
                    .clipShape(Capsule())
                    .shadow(radius: 10)
                    .padding(.bottom, 120)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            .allowsHitTesting(false)
        }
    }
    
    private var backgroundGlow: some View {
        Group {
            if vm.simulationStatus == .success {
                Color.green.opacity(0.3).ignoresSafeArea()
            } else if case .failure = vm.simulationStatus {
                Color.red.opacity(0.3).ignoresSafeArea()
            } else {
                Color.clear
            }
        }
        .animation(.easeInOut(duration: 0.5), value: vm.simulationStatus)
    }
}

// MARK: - Infinite Dot Grid Background
struct InfiniteDotGridView: View {
    let offset: CGSize
    var scale: CGFloat = 1.0
    var spacing: CGFloat = 32
    var dotRadius: CGFloat = 1.5
    
    var body: some View {
        Canvas { context, size in
            let scaledSpacing = max(8, spacing * scale)
            let scaledRadius = max(0.8, dotRadius * scale)
            let remX = offset.width.truncatingRemainder(dividingBy: scaledSpacing)
            let remY = offset.height.truncatingRemainder(dividingBy: scaledSpacing)
            let startX = remX < 0 ? remX + scaledSpacing : remX
            let startY = remY < 0 ? remY + scaledSpacing : remY
            
            let dotColor = Color.primary.opacity(0.14)
            var dotsPath = Path()
            var y = startY - scaledSpacing
            while y <= size.height + scaledSpacing {
                var x = startX - scaledSpacing
                while x <= size.width + scaledSpacing {
                    let rect = CGRect(
                        x: x - scaledRadius,
                        y: y - scaledRadius,
                        width: scaledRadius * 2,
                        height: scaledRadius * 2
                    )
                    dotsPath.addEllipse(in: rect)
                    x += scaledSpacing
                }
                y += scaledSpacing
            }
            context.fill(dotsPath, with: .color(dotColor))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Help Instructions View
struct HelpInstructionsView: View {
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        NavigationStack {
            List {
                Section(header: Text("Canvas Controls")) {
                    InstructionRow(icon: "plus.circle", title: "Add a Node", desc: "Tap anywhere on the empty canvas to create a new State Node.")
                    InstructionRow(icon: "hand.draw", title: "Pan & Zoom Canvas", desc: "Drag on the empty dot grid to pan, and pinch with two fingers to zoom in or out. Tap the Recenter icon in the bottom-right to reset the view.")
                    InstructionRow(icon: "hand.tap", title: "Select Start/Accept", desc: "Tap a node once to set it as the START state. Double-tap to toggle it as an ACCEPTING state.")
                    InstructionRow(icon: "arrow.up.and.down.and.arrow.left.and.right", title: "Move Nodes", desc: "Turn OFF Draw Mode, then drag any node to move it freely around the board.")
                }
                
                Section(header: Text("Transitions")) {
                    InstructionRow(icon: "pencil.and.outline", title: "Draw a Transition", desc: "Turn ON Draw Mode, then drag from one node to another to draw a connecting edge.")
                    InstructionRow(icon: "arrow.triangle.2.circlepath", title: "Self-Loop", desc: "Turn ON Draw Mode, and drag from a node slightly outwards and back onto itself.")
                    InstructionRow(icon: "text.cursor", title: "Multiple Symbols", desc: "When prompted to add symbols for a transition, you can type multiple characters (e.g. '0,1') to accept either character along that path.")
                }
                
                Section(header: Text("Editing")) {
                    InstructionRow(
                        icon: "circle.dashed",
                        title: "Edit or Delete a State",
                        desc: "Long-press any state node to open its context menu, where you can Delete Node, toggle Make Accepting / Make Normal, or Set as Start State."
                    )
                    InstructionRow(
                        icon: "tag.fill",
                        title: "Edit or Delete a Transition",
                        desc: "Long-press the symbol label badge (the text box on the transition arrow). For a single symbol, tap Delete Transition. For multiple symbols, choose Edit / Remove Symbols… to remove individual symbols in a sheet (removing the last symbol deletes the transition and closes the sheet), or Delete All Symbols."
                    )
                }
                
                Section(header: Text("Simulation")) {
                    InstructionRow(
                        icon: "checkmark.seal.fill",
                        title: "Strict DFA Mode",
                        desc: "Toggle the seal icon in the bottom bar. When ON, Run checks that every state has transitions for every symbol in the alphabet and no invalid symbols before simulating. When OFF, you can run partial DFAs while building. Grading via Evaluate always enforces strict DFA rules."
                    )
                }
            }
            .navigationTitle("How to Play")
            .navigationBarItems(trailing: Button("Done") {
                dismiss()
            })
        }
    }
}

struct InstructionRow: View {
    let icon: String
    let title: String
    let desc: String
    
    var body: some View {
        HStack(alignment: .top, spacing: 15) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(.blue)
                .frame(width: 30)
            
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.headline)
                Text(desc)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 5)
    }
}

// MARK: - StateNode View
struct StateNodeView: View {
    let node: StateNode
    @ObservedObject var vm: MachineViewModel
    let isDrawMode: Bool
    let onDrawEdge: (UUID, UUID) -> Void
    
    var isActive: Bool {
        vm.currentActiveNodeID == node.id
    }
    
    var body: some View {
        ZStack {
            Circle()
                .fill(isActive ? Color.yellow : Color.blue)
                .frame(width: 60, height: 60)
                .shadow(color: isActive ? .yellow : .clear, radius: 10)
            
            if node.isAcceptingState {
                Circle()
                    .stroke(Color.primary, lineWidth: 2)
                    .frame(width: 70, height: 70)
            }
            
            Text(node.name)
                .font(.headline)
                .foregroundColor(.white)
        }
        .frame(width: 70, height: 70)
        .contentShape(Circle())
        .onTapGesture(count: 2) {
            guard vm.simulationStatus != .running else { return }
            vm.toggleAcceptingState(for: node.id)
        }
        .onTapGesture {
            guard vm.simulationStatus != .running else { return }
            vm.setStartState(to: node.id)
        }
        .contextMenu {
            Button(role: .destructive) {
                withAnimation {
                    vm.deleteNode(id: node.id)
                }
            } label: {
                Label("Delete Node", systemImage: "trash")
            }
            
            Button {
                vm.toggleAcceptingState(for: node.id)
            } label: {
                Label(node.isAcceptingState ? "Make Normal" : "Make Accepting", systemImage: node.isAcceptingState ? "minus.circle" : "checkmark.circle")
            }
            
            Button {
                vm.setStartState(to: node.id)
            } label: {
                Label("Set as Start State", systemImage: "arrowshape.turn.up.left")
            }
        }
        .overlay {
            if node.isStartState {
                HStack(spacing: 0) {
                    Text("START")
                        .font(.caption.bold())
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary)
                        .foregroundColor(Color(UIColor.systemBackground))
                        .clipShape(Capsule())
                    
                    Rectangle()
                        .fill(Color.primary)
                        .frame(width: 15, height: 4)
                    
                    Image(systemName: "arrowtriangle.right.fill")
                        .resizable()
                        .frame(width: 14, height: 16)
                        .foregroundColor(.primary)
                }
                .fixedSize()
                .offset(x: -75)
                .allowsHitTesting(false)
            }
        }
        .position(node.position)
        .gesture(
            DragGesture(minimumDistance: 10)
                .onChanged { value in
                    guard vm.simulationStatus != .running else { return }
                    if isDrawMode {
                        vm.drawStartNodeID = node.id
                        vm.currentDragLocation = value.location
                    } else {
                        vm.moveNode(id: node.id, to: value.location)
                    }
                }
                .onEnded { value in
                    guard vm.simulationStatus != .running else { return }
                    if isDrawMode {
                        if let targetNode = vm.nodes.first(where: { distance($0.position, value.location) < 50 }) {
                            onDrawEdge(node.id, targetNode.id)
                        }
                        vm.drawStartNodeID = nil
                        vm.currentDragLocation = nil
                    }
                }
        )
    }
    
    private func distance(_ p1: CGPoint, _ p2: CGPoint) -> CGFloat {
        return hypot(p1.x - p2.x, p1.y - p2.y)
    }
}

// MARK: - TransitionEdge View
struct EditingTransitionRef: Identifiable {
    let id: UUID
}

struct TransitionEdgeView: View {
    let transition: Transition
    @ObservedObject var vm: MachineViewModel
    var onEditSymbols: (UUID) -> Void = { _ in }
    
    var isActiveGroup: Bool {
        vm.currentActiveTransitionID == transition.id
    }
    
    var body: some View {
        
        let _ = vm.nodes
        let _ = vm.transitions
        
        guard let startNode = vm.nodes.first(where: { $0.id == transition.fromNodeID }),
              let endNode = vm.nodes.first(where: { $0.id == transition.toNodeID }) else {
            return AnyView(EmptyView())
        }
        
        let isSelfLoop = (startNode.id == endNode.id)
        
        let edgesInSameDirection = vm.transitions.filter { $0.fromNodeID == startNode.id && $0.toNodeID == endNode.id }
        let edgesInOppositeDirection = vm.transitions.filter { $0.fromNodeID == endNode.id && $0.toNodeID == startNode.id }
        let hasOpposite = !edgesInOppositeDirection.isEmpty
        let myIndex = edgesInSameDirection.firstIndex(where: { $0.id == transition.id }) ?? 0
        
        var baseOffset: CGFloat = 0
        if hasOpposite { 
            baseOffset = 40 + CGFloat(myIndex) * 40
        } else {
            if myIndex == 0 {
                baseOffset = 0
            } else {
                let magnitude = CGFloat((myIndex + 1) / 2) * 50
                baseOffset = (myIndex % 2 == 1) ? magnitude : -magnitude
            }
        }
        
        let isBidirectional = baseOffset != 0
        
        var loopNx: CGFloat = 0
        var loopNy: CGFloat = -1
        
        if isSelfLoop {
            var angles: [CGFloat] = []
            var connectedNodeIDs = Set<UUID>()
            
            if startNode.isStartState {
                
                angles.append(.pi)
            }
            
            for t in vm.transitions {
                if t.fromNodeID == startNode.id, t.toNodeID != startNode.id { connectedNodeIDs.insert(t.toNodeID) }
                if t.toNodeID == startNode.id, t.fromNodeID != startNode.id { connectedNodeIDs.insert(t.fromNodeID) }
            }
            
            for otherID in connectedNodeIDs {
                if let otherNode = vm.nodes.first(where: { $0.id == otherID }) {
                    let dx = otherNode.position.x - startNode.position.x
                    let dy = otherNode.position.y - startNode.position.y
                    angles.append(atan2(dy, dx))
                }
            }
            
            var uniqueAngles: [CGFloat] = []
            for a in angles.sorted() {
                if uniqueAngles.isEmpty || abs(uniqueAngles.last! - a) > 0.01 {
                    uniqueAngles.append(a)
                }
            }
            
            if uniqueAngles.isEmpty {
                loopNx = 0
                loopNy = -1
            } else if uniqueAngles.count == 1 {
                let opposite = uniqueAngles[0] + .pi
                loopNx = cos(opposite)
                loopNy = sin(opposite)
            } else {
                var maxGap: CGFloat = 0
                var bestAngle: CGFloat = 0
                for i in 0..<uniqueAngles.count {
                    let a1 = uniqueAngles[i]
                    let a2 = uniqueAngles[(i + 1) % uniqueAngles.count]
                    var gap = a2 - a1
                    if gap <= 0 { gap += 2 * .pi }
                    if gap > maxGap + 0.01 {
                        maxGap = gap
                        bestAngle = a1 + gap / 2
                    }
                }
                loopNx = cos(bestAngle)
                loopNy = sin(bestAngle)
            }
        }
        
        return AnyView(
            ZStack {
                if isSelfLoop {
                    let dist: CGFloat = 45 + CGFloat(myIndex) * 20
                    let r: CGFloat = 25 + CGFloat(myIndex) * 5
                    let loopCenter = CGPoint(x: startNode.position.x + loopNx * dist, y: startNode.position.y + loopNy * dist)

                    // Draw a loop above the node
                    Path { path in
                        path.addArc(center: loopCenter, radius: r, startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false)
                    }
                    .stroke(isActiveGroup ? Color.orange : Color.primary, lineWidth: isActiveGroup ? 4 : 2)
                    
                    // Arrowhead for self-loop 
                    let orientationAngle = atan2(loopNy, loopNx)
                    let arrowPointAngle = orientationAngle + .pi / 2
                    let arrowPoint = CGPoint(x: loopCenter.x + cos(arrowPointAngle) * r, y: loopCenter.y + sin(arrowPointAngle) * r)
                    let arrowAngle = arrowPointAngle + .pi / 2
                    
                    ArrowHead(angle: arrowAngle) 
                        .fill(isActiveGroup ? Color.orange : Color.primary)
                        .frame(width: 24, height: 24)
                        .position(arrowPoint)
                    
                    // Symbols Label
                    let combinedSymbols = transition.symbols.map { String($0) }.joined(separator: ", ")
                    let labelPos = CGPoint(x: startNode.position.x + loopNx * (dist + r + 15), y: startNode.position.y + loopNy * (dist + r + 15))
                    
                    Text(combinedSymbols)
                        .font(.caption.bold())
                        .padding(5)
                        .background(isActiveGroup ? Color.orange : Color(white: 0.2))
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Color.white, lineWidth: 1))
                        .padding(6)
                        .contentShape(Capsule())
                        .contextMenu { transitionContextMenu }
                        .position(labelPos)
                    
                } else {
                    let p1 = startNode.position
                    let p2 = endNode.position
                    
                    let dx = p2.x - p1.x
                    let dy = p2.y - p1.y
                    let length = hypot(dx, dy)
                    
                    if length > 0 {
                        let nx = dx / length
                        let ny = dy / length
                        
                        
                        let radius: CGFloat = 35
                        let startP = CGPoint(x: p1.x + nx * radius, y: p1.y + ny * radius)
                        let endP = CGPoint(x: p2.x - nx * radius, y: p2.y - ny * radius)
                        
                        
                        let midP = CGPoint(x: (startP.x + endP.x) / 2, y: (startP.y + endP.y) / 2)
                        
                        let controlP = CGPoint(x: midP.x - ny * baseOffset, y: midP.y + nx * baseOffset)
                        
                        Path { path in
                            path.move(to: startP)
                            if isBidirectional {
                                path.addQuadCurve(to: endP, control: controlP)
                            } else {
                                path.addLine(to: endP)
                            }
                        }
                        .stroke(isActiveGroup ? Color.orange : Color.primary, lineWidth: isActiveGroup ? 4 : 2)
                        
                        
                        let arrowAngle = isBidirectional ? atan2(endP.y - controlP.y, endP.x - controlP.x) : atan2(dy, dx)
                        ArrowHead(angle: arrowAngle)
                            .fill(isActiveGroup ? Color.orange : Color.primary)
                            .frame(width: 24, height: 24)
                            .position(endP)
                        
                        // Symbols Label
                        let labelPos = isBidirectional ? 
                            CGPoint(
                                x: 0.25 * startP.x + 0.5 * controlP.x + 0.25 * endP.x,
                                y: 0.25 * startP.y + 0.5 * controlP.y + 0.25 * endP.y
                            ) : midP
                        
                        let combinedSymbols = transition.symbols.map { String($0) }.joined(separator: ", ")
                        Text(combinedSymbols)
                            .font(.caption.bold())
                            .padding(5)
                            .background(isActiveGroup ? Color.orange : Color(white: 0.2))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Color.white, lineWidth: 1))
                            .padding(6)
                            .contentShape(Capsule())
                            .contextMenu { transitionContextMenu }
                            .position(labelPos)
                    }
                }
            }
        )
    }
    
    @ViewBuilder
    private var transitionContextMenu: some View {
        if transition.symbols.count > 1 {
            Button {
                onEditSymbols(transition.id)
            } label: {
                Label("Edit / Remove Symbols…", systemImage: "slider.horizontal.3")
            }
            Button(role: .destructive) {
                withAnimation {
                    vm.deleteTransition(id: transition.id)
                }
            } label: {
                Label("Delete All Symbols", systemImage: "trash")
            }
        } else {
            Button(role: .destructive) {
                withAnimation {
                    vm.deleteTransition(id: transition.id)
                }
            } label: {
                Label("Delete Transition", systemImage: "trash")
            }
        }
    }
}

struct TransitionSymbolsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let transitionID: UUID
    @ObservedObject var vm: MachineViewModel
    
    private var transition: Transition? {
        vm.transitions.first(where: { $0.id == transitionID })
    }
    
    private var routeTitle: String {
        guard let t = transition else { return "Transition" }
        let fromName = vm.nodes.first(where: { $0.id == t.fromNodeID })?.name ?? "?"
        let toName = vm.nodes.first(where: { $0.id == t.toNodeID })?.name ?? "?"
        return "\(fromName) → \(toName)"
    }
    
    var body: some View {
        NavigationStack {
            Group {
                if let t = transition {
                    List {
                        Section("Symbols on \(routeTitle)") {
                            ForEach(t.symbols, id: \.self) { symbol in
                                HStack {
                                    Text("'\(String(symbol))'")
                                        .font(.title3.monospaced().bold())
                                    Spacer()
                                    Button(role: .destructive) {
                                        withAnimation {
                                            vm.removeSymbol(symbol, from: transitionID)
                                            if vm.transitions.first(where: { $0.id == transitionID }) == nil {
                                                dismiss()
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "trash.fill")
                                            .foregroundColor(.red)
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                        
                        Section {
                            Button(role: .destructive) {
                                withAnimation {
                                    vm.deleteTransition(id: transitionID)
                                    dismiss()
                                }
                            } label: {
                                HStack {
                                    Spacer()
                                    Label("Delete Entire Transition", systemImage: "trash")
                                        .font(.body.bold())
                                    Spacer()
                                }
                            }
                        }
                    }
                } else {
                    Color.clear.onAppear { dismiss() }
                }
            }
            .navigationTitle("Edit Transition")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

extension UIResponder {
    static func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

struct ArrowHead: Shape {
    var angle: CGFloat
    
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let size: CGFloat = 12
        
        path.move(to: .zero)
        
        path.addLine(to: CGPoint(x: -size, y: -size/1.5))
        
        path.addLine(to: CGPoint(x: -size, y: size/1.5))
        
        path.closeSubpath()
        
        let transform = CGAffineTransform(rotationAngle: angle)
        
        let offset = CGAffineTransform(translationX: rect.midX, y: rect.midY)
        return path.applying(transform).applying(offset)
    }
}
