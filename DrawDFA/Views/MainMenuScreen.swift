import SwiftUI

struct MainMenuScreen: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    
    @State private var navigateToGame = false
    @State private var selectedMode: GameMode = .campaign
    @State private var showingSavedSolutions = false
    @State private var solutionToLoad: SavedDFASolution? = nil
    
    private var isPhone: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
    }
    
    private var isCompactPhonePortrait: Bool {
        isPhone && horizontalSizeClass == .compact && verticalSizeClass == .regular
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                Color(UIColor.systemBackground).ignoresSafeArea()
                
                if isPhone {
                    ScrollView {
                        menuContent(isCompact: isCompactPhonePortrait)
                            .frame(maxWidth: isCompactPhonePortrait ? .infinity : 520)
                            .padding(.vertical, isCompactPhonePortrait ? 24 : 20)
                            .frame(maxWidth: .infinity)
                    }
                    .scrollIndicators(.hidden)
                } else {
                    menuContent(isCompact: false)
                }
            }
            .sheet(isPresented: $showingSavedSolutions) {
                SavedSolutionsView(
                    loadButtonTitle: "Load Puzzle",
                    infoBannerText: "Opening a puzzle loads its question and diagram. Tapping Next or Skip afterwards moves to a new Endless AI puzzle — reopen Saved Solutions to pick another."
                ) { solution in
                    self.solutionToLoad = solution
                    let isCampaign = solution.level.referenceDFA == nil && (0...2).contains(solution.level.id)
                    self.selectedMode = isCampaign ? .campaign : .endlessAI
                    self.navigateToGame = true
                }
            }
            .navigationDestination(isPresented: $navigateToGame) {
                GameOverlayView(initialMode: selectedMode, savedSolutionToLoad: solutionToLoad)
                    .navigationBarBackButtonHidden(true)
            }
        }
    }
    
    @ViewBuilder
    private func menuContent(isCompact: Bool) -> some View {
        VStack(spacing: isCompact ? 20 : 35) {
            VStack(spacing: isCompact ? 8 : 10) {
                Image("MenuLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: isCompact ? 76 : 104, height: isCompact ? 76 : 104)
                    .clipShape(RoundedRectangle(cornerRadius: isCompact ? 18 : 24, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: isCompact ? 18 : 24, style: .continuous)
                            .stroke(Color.white.opacity(0.12), lineWidth: 1)
                    )
                    .shadow(color: Color.indigo.opacity(0.35), radius: 18, x: 0, y: 8)
                Text("Automata Lab")
                    .font(.largeTitle.bold())
                
                Text("Master Automata Theory")
                    .font(isCompact ? .headline : .title3)
                    .foregroundColor(.secondary)
            }
            .padding(.bottom, isCompact ? 8 : 20)
            
            VStack(spacing: isCompact ? 12 : 16) {
                MenuButton(
                    title: "Campaign Mode (Demo Mode)",
                    subtitle: "Play 3 handcrafted DFA puzzles",
                    icon: "flag.checkered",
                    color: .blue,
                    isCompact: isCompact
                ) {
                    solutionToLoad = nil
                    selectedMode = .campaign
                    navigateToGame = true
                }
                
                MenuButton(
                    title: "Endless AI Mode",
                    subtitle: "Infinite generated puzzles",
                    icon: "infinity",
                    color: .purple,
                    isCompact: isCompact
                ) {
                    solutionToLoad = nil
                    selectedMode = .endlessAI
                    navigateToGame = true
                }
                
                MenuButton(
                    title: "Blank Canvas",
                    subtitle: "Test your own machines freely",
                    icon: "square.dashed",
                    color: .orange,
                    isCompact: isCompact
                ) {
                    solutionToLoad = nil
                    selectedMode = .blankCanvas
                    navigateToGame = true
                }
                
                MenuButton(
                    title: "Saved Solutions",
                    subtitle: "Review your past solved DFA diagrams",
                    icon: "bookmark.fill",
                    color: .teal,
                    isCompact: isCompact
                ) {
                    showingSavedSolutions = true
                }
            }
            .padding(.horizontal, isCompact ? 20 : 40)
        }
    }
}

struct MenuButton: View {
    let title: String
    let subtitle: String
    let icon: String
    let color: Color
    var isCompact: Bool = false
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: isCompact ? 14 : 20) {
                Image(systemName: icon)
                    .font(.system(size: isCompact ? 24 : 30))
                    .foregroundColor(color)
                    .frame(width: isCompact ? 32 : 40)
                
                VStack(alignment: .leading, spacing: isCompact ? 3 : 5) {
                    Text(title)
                        .font(isCompact ? .headline.bold() : .title2.bold())
                        .foregroundColor(.primary)
                        .lineLimit(isCompact ? 1 : nil)
                        .minimumScaleFactor(isCompact ? 0.82 : 1.0)
                    
                    Text(subtitle)
                        .font(isCompact ? .caption : .subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(isCompact ? 2 : nil)
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .foregroundColor(.gray)
            }
            .padding(isCompact ? 16 : 20)
            .background(Color(UIColor.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .shadow(color: Color.black.opacity(0.1), radius: 10, x: 0, y: 5)
        }
    }
}
