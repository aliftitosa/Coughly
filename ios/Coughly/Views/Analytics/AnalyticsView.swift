import SwiftUI
import Charts

struct AnalyticsView: View {

    @EnvironmentObject var coughStore: CoughStore
    @State private var selectedDate: Date = Date()

    // MARK: - Derived Data

    private var filteredEvents: [CoughEvent] {
        let cal = Calendar.current
        return coughStore.events.filter { cal.isDate($0.timestamp, inSameDayAs: selectedDate) }
    }

    private var totalCough: Int { filteredEvents.count }

    private var symptomaticCount: Int {
        filteredEvents.filter { $0.label == .symptomatic }.count
    }

    private var symptomaticRatio: Double {
        guard totalCough > 0 else { return 0 }
        return Double(symptomaticCount) / Double(totalCough)
    }

    private var peakHour: String {
        guard !filteredEvents.isEmpty else { return "--:--" }
        let cal = Calendar.current
        let hourCounts = Dictionary(
            grouping: filteredEvents,
            by: { cal.component(.hour, from: $0.timestamp) }
        ).mapValues { $0.count }

        guard let peak = hourCounts.max(by: { $0.value < $1.value })?.key else { return "--:--" }
        return String(format: "%02d.00", peak)
    }

    // Sleep window 20:00 – 05:00 (10 hours)
    private var hourlyCoughData: [HourlyCough] {
        let cal = Calendar.current
        let hourCounts = Dictionary(
            grouping: filteredEvents,
            by: { cal.component(.hour, from: $0.timestamp) }
        ).mapValues { $0.count }

        let window: [(Int, String)] = [
            (20,"20.00"),(21,"21.00"),(22,"22.00"),(23,"23.00"),
            (0,"00.00"),(1,"01.00"),(2,"02.00"),(3,"03.00"),
            (4,"04.00"),(5,"05.00")
        ]
        return window.enumerated().map { idx, pair in
            HourlyCough(index: idx, label: pair.1, count: hourCounts[pair.0] ?? 0)
        }
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {

                // ── Week Calendar ─────────────────────────────
                WeekCalendarView(selectedDate: $selectedDate,
                                 markedDates: coughStore.datesWithEvents)
                
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)

                Divider()

                VStack(spacing: 16) {

                    // ── Date Label ────────────────────────────
                    Text(selectedDate.formatted(
                        .dateTime.weekday(.wide).day().month(.wide).year()
                    ))
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // ── Total Cough Card ──────────────────────
                    TotalCoughCard(totalCough: totalCough, data: hourlyCoughData)

                    // ── Peak Hour + Classification ─────────────
                    HStack(spacing: 12) {
                        PeakHourCard(peakHour: peakHour)
                        ClassificationCard(symptomaticRatio: symptomaticRatio)
                    }

                    // ── See All Recordings ─────────────────────
                    NavigationLink {
                        CoughListView(events: filteredEvents)
                    } label: {
                        SeeAllRecordingsCard()
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle("Analytics")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Helper Model

struct HourlyCough: Identifiable {
    let id    = UUID()
    let index : Int
    let label : String
    let count : Int
}

// MARK: - Total Cough Card

struct TotalCoughCard: View {
    let totalCough : Int
    let data       : [HourlyCough]

    private var yMax: Int {
        max(20, data.map(\.count).max() ?? 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {

            // Header
            HStack(spacing: 6) {
                Image(systemName: "flame.fill")
                    .foregroundStyle(.orange)
                Text("Total Cough")
                    .font(.subheadline.bold())
                    .foregroundStyle(.orange)
            }

            // Total count
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text("\(totalCough)")
                    .font(.system(size: 42, weight: .bold))
                Text("times")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            // Line Chart
            Chart(data) { point in
                LineMark(
                    x: .value("Hour", point.index),
                    y: .value("Count", point.count)
                )
                .foregroundStyle(.orange)
                .interpolationMethod(.catmullRom)

                AreaMark(
                    x: .value("Hour", point.index),
                    y: .value("Count", point.count)
                )
                .foregroundStyle(LinearGradient(
                    colors: [.orange.opacity(0.25), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                .interpolationMethod(.catmullRom)
            }
            .chartXAxis {
                // Only show 4 labels: 20.00, 23.00, 02.00, 05.00
                AxisMarks(values: [0, 3, 6, 9]) { value in
                    AxisValueLabel {
                        if let idx = value.as(Int.self), idx < data.count {
                            Text(data[idx].label)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: [0, 10, 20]) { value in
                    AxisGridLine()
                        .foregroundStyle(Color.secondary.opacity(0.15))
                    AxisValueLabel {
                        if let v = value.as(Int.self) {
                            Text(v <= 1 ? "\(v) cough" : "\(v) coughs")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .chartYScale(domain: 0...yMax)
            .frame(height: 120)
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - Peak Hour Card

struct PeakHourCard: View {
    let peakHour: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {

            HStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(Color.purple.opacity(0.2))
                        .frame(width: 28, height: 28)
                    Image(systemName: "clock.fill")
                        .font(.caption)
                        .foregroundStyle(.purple)
                }
                Text("Peak Hour")
                    .font(.subheadline.bold())
            }

            Spacer()

            Text(peakHour)
                .font(.system(size: 34, weight: .bold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .frame(height: 140)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - Classification Card

struct ClassificationCard: View {
    let symptomaticRatio: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {

            HStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.blue.opacity(0.2))
                        .frame(width: 28, height: 28)
                    Image(systemName: "diamond.fill")
                        .font(.caption)
                        .foregroundStyle(.blue)
                }
                Text("Classification")
                    .font(.subheadline.bold())
            }

            Spacer()

            HStack(spacing: 12) {
                DonutChartView(symptomaticRatio: symptomaticRatio)
                    .frame(width: 72, height: 72)

                VStack(alignment: .leading, spacing: 6) {
                    Label("Healthy", systemImage: "circle.fill")
                        .font(.caption2)
                        .foregroundStyle(.blue)
                    Label("Symtomatic", systemImage: "circle.fill")
                        .font(.caption2)
                        .foregroundStyle(.red)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .frame(height: 140)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - Donut Chart

struct DonutChartView: View {
    let symptomaticRatio: Double

    var body: some View {
        ZStack {
            // Full blue ring (healthy base)
            Circle()
                .stroke(Color.blue, lineWidth: 14)

            // Red arc overlay (symptomatic), starts from 12 o'clock
            Circle()
                .trim(from: 0, to: CGFloat(symptomaticRatio))
                .stroke(Color.red, style: StrokeStyle(lineWidth: 14, lineCap: .butt))
                .rotationEffect(.degrees(-90))

            // Center percentage label
            Text("\(Int(symptomaticRatio * 100))%")
                .font(.subheadline.bold())
        }
    }
}

// MARK: - See All Recordings Card

struct SeeAllRecordingsCard: View {
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("See all recordings")
                    .font(.subheadline.bold())
                    .foregroundStyle(.primary)
                Text("Review the cough sounds detected during your sleep.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
            }

            Spacer(minLength: 8)

            ZStack {
                Circle()
                    .fill(Color(.tertiarySystemBackground))
                    .frame(width: 36, height: 36)
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}
