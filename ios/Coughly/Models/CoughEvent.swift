import Foundation

enum CoughLabel: String, Codable {
    case healthy     = "healthy"      // ← harus sama persis dengan nama folder
    case symptomatic = "symptomatic"  //   saat training di CreateML
    
    var displayName: String {
        switch self {
        case .healthy     : return "Healthy"
        case .symptomatic : return "Symptomatic"
        }
    }
}

struct CoughEvent: Identifiable, Codable {
    let id: UUID
    let timestamp: Date          // kapan batuk terjadi
    let label: CoughLabel        // healthy / symptomatic
    let confidence: Float        // probabilitas dari model
    let audioFileURL: URL        // path rekaman segmen batuk ini
    let durationSeconds: Double  // durasi batuk
}
