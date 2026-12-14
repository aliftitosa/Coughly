import SwiftUI

/// Layar utama (Figma: "Summary"): status malam terakhir, grafik
/// batuk mingguan, rekomendasi, dan tombol untuk mulai monitoring.
struct HomeView: View {

    @EnvironmentObject private var coughStore: CoughStore
    @StateObject private var session = SleepSessionViewModel()

    private var stats: WeeklyCoughStats {
        WeeklyCoughStats(events: coughStore.events)
    }

    var body: some View {
        let stats = stats

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HomeHeader(status: stats.status)

                    NavigationLink {
                        AnalyticsView()
                    } label: {
                        WeeklyCoughsCard(stats: stats)
                    }
                    .buttonStyle(.plain)

                    RecommendationCard(status: stats.status)

                    Text("Coughly is not a medical device and does not provide a diagnosis.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                }
                .padding()
            }
            .background(HomeBackground(status: stats.status))
            .safeAreaInset(edge: .bottom) {
                RecordButton { session.startSession() }
                    .padding(.bottom, 8)
            }
            .navigationTitle("Summary")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        AboutView()
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("Settings and about")
                }
            }
            // Hasil malam ini setelah user menekan "Wake Up"
            .navigationDestination(isPresented: $session.showSummary) {
                if let summary = session.currentSummary,
                   let recommendation = session.recommendation {
                    SummaryView(summary: summary, recommendation: recommendation)
                } else {
                    ProgressView()
                }
            }
            .fullScreenCover(isPresented: Binding(
                get: { session.isSessionActive },
                set: { _ in }
            )) {
                SleepSessionView(viewModel: session)
            }
            .alert(
                "Can't start monitoring",
                isPresented: Binding(
                    get: { session.errorMessage != nil },
                    set: { if !$0 { session.errorMessage = nil } }
                ),
                actions: { Button("OK", role: .cancel) {} },
                message: { Text(session.errorMessage ?? "") }
            )
            .onAppear {
                session.attach(coughStore)
                session.resumeIfNeeded()
            }
        }
    }
}

// MARK: - Header

private struct HomeHeader: View {
    let status: WeeklyCoughStats.Status

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Illustration(assetName: assetName, fallbackSystemName: fallbackSymbol)
                .frame(width: 130, height: 150)

            VStack(alignment: .leading, spacing: 6) {
                if status == .empty {
                    Text("Hello")
                        .font(.headline)
                    Text("Welcome to")
                        .font(.title3)
                    Text("COUGHLY")
                        .font(.largeTitle.bold())
                } else {
                    Text("We detected that you're...")
                        .font(.subheadline)
                    Text(headline)
                        .font(.title.bold())
                }
            }
            .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var headline: String {
        switch status {
        case .empty             : return ""
        case .healthy           : return "Currently showing no symptoms"
        case .frequentCoughing  : return "Coughing a lot more than usual"
        case .mostlySymptomatic : return "Having mostly symptomatic coughs"
        }
    }

    private var assetName: String {
        switch status {
        case .empty                                : return "HomeEmpty"
        case .healthy                              : return "HomeHealthy"
        case .frequentCoughing, .mostlySymptomatic : return "HomeSick"
        }
    }

    private var fallbackSymbol: String {
        switch status {
        case .empty                                : return "moon.stars.fill"
        case .healthy                              : return "face.smiling"
        case .frequentCoughing, .mostlySymptomatic : return "lungs.fill"
        }
    }
}

// MARK: - Background

private struct HomeBackground: View {
    let status: WeeklyCoughStats.Status

    var body: some View {
        LinearGradient(
            colors     : [topColor, Color(.systemBackground)],
            startPoint : .top,
            endPoint   : .center
        )
        .ignoresSafeArea()
        .animation(.easeInOut, value: status)
    }

    private var topColor: Color {
        switch status {
        case .empty                                : return Color(red: 0.16, green: 0.18, blue: 0.40)
        case .healthy                              : return Color(red: 0.04, green: 0.38, blue: 0.33)
        case .frequentCoughing, .mostlySymptomatic : return Color(red: 0.55, green: 0.02, blue: 0.20)
        }
    }
}

// MARK: - Record Button

private struct RecordButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "waveform")
                .font(.title.bold())
                .foregroundStyle(.white)
                .frame(width: 72, height: 72)
                .background(Color.red.opacity(0.75), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 1))
                .shadow(radius: 8)
        }
        .accessibilityLabel("Start sleep monitoring")
    }
}

#Preview {
    HomeView()
        .environmentObject(CoughStore())
        .preferredColorScheme(.dark)
}
