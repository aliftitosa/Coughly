import SwiftUI
import Charts

/// Kartu "Weekly Coughs": rata-rata batuk + grafik batang Senin–Minggu.
struct WeeklyCoughsCard: View {
    let stats: WeeklyCoughStats

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Weekly Coughs", systemImage: "chart.bar.fill")
                    .font(.subheadline.bold())
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Average Coughs")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(stats.averageCoughs)")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                    Text("Coughs")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(minWidth: 90, alignment: .leading)

                Chart {
                    ForEach(stats.nights) { night in
                        BarMark(
                            x: .value("Night", night.date, unit: .day),
                            y: .value("Coughs", night.total)
                        )
                        .foregroundStyle(isLatest(night) ? Color.red : Color.primary.opacity(0.85))
                        .cornerRadius(3)
                    }
                    if stats.averageCoughs > 0 {
                        RuleMark(y: .value("Average", stats.averageCoughs))
                            .foregroundStyle(.orange)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                    }
                }
                .chartYAxis(.hidden)
                .frame(height: 110)
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Weekly coughs. Average \(stats.averageCoughs) coughs per night.")
        .accessibilityHint("Opens analytics")
    }

    private func isLatest(_ night: WeeklyCoughStats.Night) -> Bool {
        night.date == stats.latestNight?.date && night.total > 0
    }
}
