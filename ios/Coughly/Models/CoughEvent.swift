import Foundation

enum CoughLabel: String, Codable {
    case healthy      = "healthy"
    case symptomatic  = "symptomatic"
    case unclassified = "unclassified"   // classifier missing or failed: still counted as a cough

    var displayName: String {
        switch self {
        case .healthy      : return "Healthy"
        case .symptomatic  : return "Symptomatic"
        case .unclassified : return "Unclassified"
        }
    }
}

struct CoughEvent: Identifiable, Codable {
    let id: UUID
    let timestamp: Date          // kapan batuk terjadi
    let label: CoughLabel        // healthy / symptomatic
    let confidence: Float        // probabilitas dari model
    let audioFileName: String    // nama file di Documents/cough_segments
    let durationSeconds: Double  // durasi batuk

    /// Path lengkap rekaman, disusun ulang tiap dipakai
    /// (folder app bisa pindah setelah install ulang / update).
    var audioFileURL: URL {
        AudioStorage.url(forFileName: audioFileName)
    }

    init(
        id              : UUID,
        timestamp       : Date,
        label           : CoughLabel,
        confidence      : Float,
        audioFileURL    : URL,
        durationSeconds : Double
    ) {
        self.id              = id
        self.timestamp       = timestamp
        self.label           = label
        self.confidence      = confidence
        self.audioFileName   = audioFileURL.lastPathComponent
        self.durationSeconds = durationSeconds
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case id, timestamp, label, confidence, audioFileName, durationSeconds
        case audioFileURL  // format lama (path absolut), hanya untuk dibaca
    }

    init(from decoder: Decoder) throws {
        let container   = try decoder.container(keyedBy: CodingKeys.self)
        id              = try container.decode(UUID.self, forKey: .id)
        timestamp       = try container.decode(Date.self, forKey: .timestamp)
        label           = try container.decode(CoughLabel.self, forKey: .label)
        confidence      = try container.decode(Float.self, forKey: .confidence)
        durationSeconds = try container.decode(Double.self, forKey: .durationSeconds)

        if let fileName = try container.decodeIfPresent(String.self, forKey: .audioFileName) {
            audioFileName = fileName
        } else {
            // Data lama: ambil nama file dari path absolut
            audioFileName = try container.decode(URL.self, forKey: .audioFileURL).lastPathComponent
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(timestamp, forKey: .timestamp)
        try container.encode(label, forKey: .label)
        try container.encode(confidence, forKey: .confidence)
        try container.encode(audioFileName, forKey: .audioFileName)
        try container.encode(durationSeconds, forKey: .durationSeconds)
    }
}
