import SwiftUI

/// Layar selama monitoring berjalan (full screen).
/// Dulu ada di ContentView; sekarang dibuka dari tombol rekam di Home.
struct SleepSessionView: View {

    @ObservedObject var viewModel: SleepSessionViewModel
    @State private var isPulsing = false

    var body: some View {
        VStack(spacing: 32) {
            Spacer()

            // ── Status indicator ──────────────────────────────
            ZStack {
                Circle()
                    .fill(Color.red.opacity(0.25))
                    .frame(width: 180, height: 180)
                    .scaleEffect(isPulsing ? 1.1 : 0.9)
                Circle()
                    .fill(Color.red)
                    .frame(width: 120, height: 120)
                    .overlay {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(.white)
                    }
            }
            .accessibilityHidden(true)
            .onAppear {
                withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                    isPulsing = true
                }
            }

            Text("Monitoring your cough...")
                .font(.headline)

            // ── Live counter ──────────────────────────────────
            VStack(spacing: 8) {
                Text("\(viewModel.currentSummary?.totalCoughs ?? 0)")
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                Text("coughs detected")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if let latest = viewModel.latestCoughEvent {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(latest.label == .symptomatic ? .red : latest.label == .unclassified ? .gray : .green)
                            .frame(width: 8, height: 8)
                        Text("Last: \(latest.label.displayName) (\(String(format: "%.0f%%", latest.confidence * 100)) confidence)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 4)
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            .accessibilityElement(children: .combine)

            Spacer()

            Text("You can lock your iPhone. Keep it plugged in and don't close Coughly from the app switcher.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("Wake Up & See Results") {
                viewModel.stopSession()
            }
            .buttonStyle(.primary)
        }
        .padding(24)
        .preferredColorScheme(.dark)
    }
}
