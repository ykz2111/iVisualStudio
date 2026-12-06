import SwiftUI

@main
struct iDEApp: App {
    @AppStorage("ide.onboarding.complete") private var onboardingComplete = false
    @AppStorage("ide.appearance") private var appearance: IDEAppearance = .dark

    init() {
        IDETheme.configureAppearance()
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                IDETheme.canvas.ignoresSafeArea()
                if onboardingComplete {
                    ContentView()
                } else {
                    OnboardingView {
                        onboardingComplete = true
                    }
                }
            }
            .tint(IDETheme.azure)
            .environment(\.ideTheme, IDEThemeTokens())
            .preferredColorScheme(appearance.colorScheme)
        }
    }
}
