import SwiftUI

@main
struct StateMachineApp: App {
    init() {
        // Wake GameManager on cold launch so the Endless AI puzzle buffer starts filling on the Main Menu.
        _ = GameManager.shared
    }
    
    var body: some Scene {
        WindowGroup {
            MainMenuScreen()
                .preferredColorScheme(.dark)
        }
    }
}
