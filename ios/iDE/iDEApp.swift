import SwiftUI

@main
struct iDEApp: App {
    @AppStorage("ide.onboarding.complete") private var onboardingComplete = false
    @AppStorage("ide.appearance") private var appearance: IDEAppearance = .dark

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
        }
    }
}
