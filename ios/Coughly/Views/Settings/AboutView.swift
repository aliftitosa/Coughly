import SwiftUI

/// Halaman pengaturan & info (Figma: "About (setting page)").
struct AboutView: View {

    @AppStorage(AppSettings.Keys.sleepTimeMinutes) private var sleepTimeMinutes = AppSettings.notSet
    @AppStorage(AppSettings.Keys.wakeTimeMinutes)  private var wakeTimeMinutes  = AppSettings.notSet

    var body: some View {
        Form {
            Section {
                DatePicker(
                    "Sleeping Time",
                    selection: timeBinding($sleepTimeMinutes, default: AppSettings.defaultSleepMinutes) { minutes in
                        Task { await BedtimeReminderService.schedule(atMinutes: minutes) }
                    },
                    displayedComponents: .hourAndMinute
                )
                DatePicker(
                    "Wake Up Time",
                    selection: timeBinding($wakeTimeMinutes, default: AppSettings.defaultWakeMinutes),
                    displayedComponents: .hourAndMinute
                )
            } header: {
                Text("Schedule")
            } footer: {
                Text("Coughly sends a reminder at your sleeping time so you don't forget to start monitoring.")
            }

            Section("About Coughly") {
                Text("Coughly helps you understand your cough patterns while you sleep.")
                    .font(.headline)
                Text("Coughly uses machine learning to detect cough sounds from audio recorded during your sleep. The app analyzes your cough activity and presents patterns such as the number of detected coughs, when they occurred, and changes across your monitoring sessions.")
                    .foregroundStyle(.secondary)
            }

            Section("What Coughly Can Do") {
                Label("Detect cough sounds during sleep.", systemImage: "waveform")
                Label("Track cough frequency throughout the night.", systemImage: "chart.bar.fill")
                Label("Show when coughing occurs and how it changes over time.", systemImage: "clock")
                Label("Summarize your nightly cough pattern to help you monitor changes.", systemImage: "list.bullet.rectangle")
            }

            Section("What Coughly Can't Do") {
                Text("Coughly does not diagnose diseases or replace professional medical advice. Machine learning predictions may not always be accurate and can sometimes miss a cough or incorrectly identify other sounds as a cough.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Hubungkan DatePicker dengan menit yang disimpan di @AppStorage.
    private func timeBinding(
        _ minutes      : Binding<Int>,
        default value  : Int,
        onChange       : ((Int) -> Void)? = nil
    ) -> Binding<Date> {
        Binding(
            get: {
                let stored = minutes.wrappedValue
                return AppSettings.date(fromMinutes: stored == AppSettings.notSet ? value : stored)
            },
            set: { newDate in
                let newMinutes = AppSettings.minutes(from: newDate)
                minutes.wrappedValue = newMinutes
                onChange?(newMinutes)
            }
        )
    }
}

#Preview {
    NavigationStack { AboutView() }
}
