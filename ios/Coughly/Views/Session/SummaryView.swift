import SwiftUI

struct SummaryView: View {
    
    let summary        : NightSummary
    let recommendation : Recommendation
    
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                
                // ── Header status ─────────────────────────────────
                VStack(spacing: 8) {
                    Image(systemName: iconName)
                        .font(.system(size: 56))
                        .foregroundStyle(accentColor)
                    
                    Text(recommendation.title)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    
                    Text(recommendation.message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
                .frame(maxWidth: .infinity)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                
                // ── Statistik malam ini ───────────────────────────
                HStack(spacing: 16) {
                    StatCard(
                        title : "Total Batuk",
                        value : "\(summary.totalCoughs)x",
                        color : .primary
                    )
                    StatCard(
                        title : "Healthy",
                        value : "\(summary.healthyCount)x",
                        color : .green
                    )
                    StatCard(
                        title : "Symptomatic",
                        value : "\(summary.symptomaticCount)x",
                        color : .red
                    )
                }
                
                // ── Rasio bar ─────────────────────────────────────
                VStack(alignment: .leading, spacing: 8) {
                    Text("Rasio Batuk")
                        .font(.headline)
                    
                    GeometryReader { geo in
                        HStack(spacing: 2) {
                            // Healthy bar
                            Rectangle()
                                .fill(Color.green)
                                .frame(width: geo.size.width * (1 - summary.symptomaticRatio))
                            // Symptomatic bar
                            Rectangle()
                                .fill(Color.red)
                                .frame(width: geo.size.width * summary.symptomaticRatio)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .frame(height: 24)
                    
                    HStack {
                        Label("Healthy \(formatPercent(1 - summary.symptomaticRatio))", systemImage: "circle.fill")
                            .foregroundStyle(.green)
                        Spacer()
                        Label("Symptomatic \(formatPercent(summary.symptomaticRatio))", systemImage: "circle.fill")
                            .foregroundStyle(.red)
                    }
                    .font(.caption)
                }
                .padding()
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                
                // ── Navigasi ke list batuk ────────────────────────
                NavigationLink {
                    CoughListView(events: summary.coughEvents)
                } label: {
                    HStack {
                        Image(systemName: "list.bullet.rectangle")
                        Text("Lihat Rekaman Per Batuk")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .padding()
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
                .foregroundStyle(.primary)
            }
            .padding()
        }
        .navigationTitle("Hasil Malam Ini")
        .navigationBarTitleDisplayMode(.inline)
    }
    
    // MARK: - Helpers
    private var iconName: String {
        switch recommendation.level {
        case .normal   : return "checkmark.circle.fill"
        case .warning  : return "exclamationmark.triangle.fill"
        case .critical : return "cross.circle.fill"
        }
    }
    
    private var accentColor: Color {
        switch recommendation.level {
        case .normal   : return .green
        case .warning  : return .orange
        case .critical : return .red
        }
    }
    
    private func formatPercent(_ value: Double) -> String {
        String(format: "%.0f%%", value * 100)
    }
}

// MARK: - StatCard
struct StatCard: View {
    let title : String
    let value : String
    let color : Color
    
    var body: some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.title2.bold())
                .foregroundStyle(color)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}
