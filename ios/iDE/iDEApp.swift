import SwiftUI

@main
struct iDEApp: App {
    @AppStorage("ide.onboarding.complete") private var onboardingComplete = false
    @AppStorage("ide.appearance") private var appearance: IDEAppearance = .dark
    @AppStorage("ide.theme") private var theme: IDEThemeName = .obsidian

    var body: some Scene {
        WindowGroup {
            ZStack {
                if onboardingComplete {
                    ContentView()
                } else {
                    OnboardingView {
                        onboardingComplete = true
                    }
                }
            }
            .preferredColorScheme(appearance.colorScheme)
            // Rebuilding on theme change keeps every surface — including the
            // UIKit-backed editor and terminal, which colour themselves
            // imperatively — on the selected palette.
            .id(theme)
        }
    }
}
