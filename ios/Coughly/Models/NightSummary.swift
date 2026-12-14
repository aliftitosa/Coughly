import Foundation

struct NightSummary: Codable {
    let date: Date
    let coughEvents: [CoughEvent]

    // Computed properties
    var totalCoughs: Int {
        coughEvents.count
    }
    var symptomaticCount: Int {
        coughEvents.filter { $0.label == .symptomatic }.count
    }
    var healthyCount: Int {
        coughEvents.filter { $0.label == .healthy }.count
    }
    var symptomaticRatio: Double {
        guard totalCoughs > 0 else { return 0 }
        return Double(symptomaticCount) / Double(totalCoughs)
    }
    var dominantLabel: CoughLabel {
        symptomaticRatio >= 0.5 ? .symptomatic : .healthy
    }
}
