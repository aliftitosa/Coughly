import Foundation

/// Statistik mingguan untuk Home.
///
/// Satu "malam" = tanggal dari timestamp yang digeser mundur 12 jam,
/// jadi batuk jam 02.00 tetap dihitung ke malam sebelumnya.
struct WeeklyCoughStats {

    struct Night: Identifiable {
        let date        : Date  // awal hari dari malam tersebut
        let total       : Int
        let symptomatic : Int
        var id: Date { date }
    }

    enum Status: Equatable {
        case empty              // belum ada data sama sekali
        case healthy
        case frequentCoughing   // jauh lebih sering dari biasanya
        case mostlySymptomatic  // mayoritas batuk symptomatic
    }

    // MARK: - Thresholds (tunable)
    static let frequencyMultiplier       = 1.5  // > 1.5x rata-rata 7 malam sebelumnya
    static let minimumCoughsForConcern   = 5    // di bawah ini selalu dianggap healthy
    static let symptomaticRatioThreshold = 0.6  // sama dengan AnalysisService (> 60% → dokter)

    // MARK: - Output
    let nights        : [Night]  // Senin–Minggu minggu ini
    let averageCoughs : Int      // rata-rata malam yang punya data minggu ini
    let latestNight   : Night?   // malam terakhir yang punya data
    let status        : Status

    init(events: [CoughEvent], referenceDate: Date = Date(), calendar: Calendar = .current) {
        var calendar = calendar
        calendar.firstWeekday = 2  // Senin

        let grouped = Dictionary(grouping: events) {
            Self.nightDate(for: $0.timestamp, calendar: calendar)
        }

        // 7 malam minggu ini
        let tonight   = Self.nightDate(for: referenceDate, calendar: calendar)
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: tonight)?.start ?? tonight
        nights = (0..<7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: weekStart) else { return nil }
            return Self.makeNight(date: day, events: grouped[day] ?? [])
        }

        let nightsWithData = nights.filter { $0.total > 0 }
        if nightsWithData.isEmpty {
            averageCoughs = 0
        } else {
            let sum = nightsWithData.reduce(0) { $0 + $1.total }
            averageCoughs = Int((Double(sum) / Double(nightsWithData.count)).rounded())
        }

        if let latestDate = grouped.keys.max() {
            latestNight = Self.makeNight(date: latestDate, events: grouped[latestDate] ?? [])
        } else {
            latestNight = nil
        }

        status = Self.status(latest: latestNight, grouped: grouped, calendar: calendar)
    }

    // MARK: - Helpers

    static func nightDate(for date: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: date.addingTimeInterval(-12 * 60 * 60))
    }

    private static func makeNight(date: Date, events: [CoughEvent]) -> Night {
        Night(
            date        : date,
            total       : events.count,
            symptomatic : events.filter { $0.label == .symptomatic }.count
        )
    }

    private static func status(
        latest   : Night?,
        grouped  : [Date: [CoughEvent]],
        calendar : Calendar
    ) -> Status {
        guard let latest else { return .empty }
        guard latest.total >= minimumCoughsForConcern else { return .healthy }

        // Bandingkan dengan rata-rata 7 malam sebelumnya
        if let weekBefore = calendar.date(byAdding: .day, value: -7, to: latest.date) {
            let previous = grouped
                .filter { $0.key < latest.date && $0.key >= weekBefore }
                .map { $0.value.count }
            if !previous.isEmpty {
                let average = Double(previous.reduce(0, +)) / Double(previous.count)
                if Double(latest.total) > average * frequencyMultiplier {
                    return .frequentCoughing
                }
            }
        }

        let ratio = Double(latest.symptomatic) / Double(latest.total)
        if ratio >= symptomaticRatioThreshold {
            return .mostlySymptomatic
        }
        return .healthy
    }
}
