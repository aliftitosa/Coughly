import SwiftUI

/// Alur onboarding 5 langkah (sesuai Figma):
/// Welcome → Jam tidur → Jam bangun → iPhone dekat kasur → iPhone dicas.
struct OnboardingView: View {

    @AppStorage(AppSettings.Keys.hasCompletedOnboarding) private var hasCompletedOnboarding = false
    @AppStorage(AppSettings.Keys.sleepTimeMinutes)       private var sleepTimeMinutes = AppSettings.notSet
    @AppStorage(AppSettings.Keys.wakeTimeMinutes)        private var wakeTimeMinutes  = AppSettings.notSet

    @State private var step      : Step = .welcome
    @State private var sleepTime = AppSettings.date(fromMinutes: AppSettings.defaultSleepMinutes)
    @State private var wakeTime  = AppSettings.date(fromMinutes: AppSettings.defaultWakeMinutes)

    enum Step: Int, CaseIterable {
        case welcome, sleepTime, wakeTime, keepClose, pluggedIn
    }

    var body: some View {
        ZStack {
            switch step {
            case .welcome:
                WelcomePage { advance() }

            case .sleepTime:
                TimeSetupPage(
                    title    : "What time do you usually go to sleep?",
                    subtitle : "We'll remind you to start monitoring around this time.",
                    time     : $sleepTime,
                    onSet    : {
                        let minutes = AppSettings.minutes(from: sleepTime)
                        sleepTimeMinutes = minutes
                        Task { await BedtimeReminderService.schedule(atMinutes: minutes) }
                        advance()
                    },
                    onLater  : advance
                )

            case .wakeTime:
                TimeSetupPage(
                    title    : "What time do you usually wake up?",
                    subtitle : "We'll stop monitoring around this time.",
                    time     : $wakeTime,
                    onSet    : {
                        wakeTimeMinutes = AppSettings.minutes(from: wakeTime)
                        advance()
                    },
                    onLater  : advance
                )

            case .keepClose:
                InfoPage(
                    assetName          : "OnboardingKeepClose",
                    fallbackSystemName : "iphone.radiowaves.left.and.right",
                    title              : "Keep your iPhone close to your bed",
                    message            : "Place your iPhone nearby so Coughly can monitor your cough while you sleep.",
                    buttonTitle        : "Continue",
                    action             : advance
                )

            case .pluggedIn:
                InfoPage(
                    assetName          : "OnboardingPluggedIn",
                    fallbackSystemName : "battery.100percent.bolt",
                    title              : "Keep your iPhone plugged in while you sleep.",
                    message            : "This helps keep monitoring running throughout the night. Leave Coughly open: closing it from the app switcher stops monitoring.",
                    buttonTitle        : "Get Started",
                    action             : { hasCompletedOnboarding = true }
                )
            }
        }
        .id(step)
        .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))
        .animation(.easeInOut, value: step)
    }

    private func advance() {
        guard let next = Step(rawValue: step.rawValue + 1) else { return }
        withAnimation { step = next }
    }
}

// MARK: - Welcome

private struct WelcomePage: View {
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 32) {
            Spacer(minLength: 24)

            Illustration(assetName: "OnboardingWelcome", fallbackSystemName: "bed.double.fill")
                .frame(maxHeight: 220)

            Text("Welcome to \(Text("Coughly").foregroundStyle(.pink))")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)

            VStack(alignment: .leading, spacing: 20) {
                FeatureRow(
                    systemImage : "mic.fill",
                    title       : "Monitor Your Cough",
                    message     : "Track cough sounds while you sleep and get a clearer picture of your nightly patterns."
                )
                FeatureRow(
                    systemImage : "person.crop.circle.badge.checkmark",
                    title       : "Understand Your Cough",
                    message     : "See your cough frequency, patterns, and changes from previous nights."
                )
                FeatureRow(
                    systemImage : "list.clipboard.fill",
                    title       : "Take Action for Your Health",
                    message     : "Use your results to better understand your symptoms and discuss them with a healthcare professional when needed."
                )
            }

            Spacer()

            Button("Continue", action: onContinue)
                .buttonStyle(.primary)
        }
        .padding(24)
    }
}

private struct FeatureRow: View {
    let systemImage : String
    let title       : String
    let message     : String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: systemImage)
                .font(.title3)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(message).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Time Setup

private struct TimeSetupPage: View {
    let title    : String
    let subtitle : String
    @Binding var time: Date
    let onSet    : () -> Void
    let onLater  : () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Spacer()

            Text(title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()

            Spacer()

            Button("Set timer", action: onSet)
                .buttonStyle(.primary)
            Button("Set up later", action: onLater)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.vertical, 8)
        }
        .padding(24)
    }
}

// MARK: - Info

private struct InfoPage: View {
    let assetName          : String
    let fallbackSystemName : String
    let title              : String
    let message            : String
    let buttonTitle        : String
    let action             : () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Spacer()

            Illustration(assetName: assetName, fallbackSystemName: fallbackSystemName)
                .frame(maxHeight: 260)
                .padding(.bottom, 16)

            Text(title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Spacer()

            Button(buttonTitle, action: action)
                .buttonStyle(.primary)
        }
        .padding(24)
    }
}

#Preview {
    OnboardingView()
        .preferredColorScheme(.dark)
}
