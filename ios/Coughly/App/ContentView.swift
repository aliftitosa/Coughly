import SwiftUI

/// Root: tampilkan onboarding sekali, setelah itu langsung ke Home.
struct ContentView: View {

    @AppStorage(AppSettings.Keys.hasCompletedOnboarding) private var hasCompletedOnboarding = false

    var body: some View {
        Group {
            if hasCompletedOnboarding {
                HomeView()
            } else {
                OnboardingView()
            }
        }
        .animation(.easeInOut, value: hasCompletedOnboarding)
    }
}

#Preview {
    ContentView()
        .environmentObject(CoughStore())
}
