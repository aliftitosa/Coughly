import Foundation
import AVFoundation

class AnalysisService {
    
    // MARK: - Thresholds (tunable)
    // Persentase symptomatic untuk tiap level rekomendasi
    private let lowThreshold    : Double = 0.30  // < 30% → aman
    private let mediumThreshold : Double = 0.60  // 30-60% → waspada
                                                  // > 60% → ke dokter
    
    // Minimum batuk untuk hasil yang reliable
    // Kalau terlalu sedikit, analisis tidak representatif
    private let minCoughsForReliableAnalysis: Int = 3
    
    // MARK: - Accumulate
    // Dipanggil tiap kali ClassifierService selesai klasifikasi
    // Simpan event ke storage — tidak hold semua di memory
    private var sessionEvents: [CoughEvent] = []
    
    @discardableResult
    func addCoughEvent(
        label      : CoughLabel,
        confidence : Float,
        timestamp  : Date,
        audioURL   : URL,
        duration   : Double  // ← parameter ini kita abaikan
    ) -> CoughEvent {
        // ✅ Hitung dari file audio langsung, lebih akurat
        let realDuration: Double
        if let player = try? AVAudioPlayer(contentsOf: audioURL) {
            realDuration = player.duration
        } else {
            realDuration = duration  // fallback ke parameter kalau file gagal dibaca
        }
        
        let event = CoughEvent(
            id              : UUID(),
            timestamp       : timestamp,
            label           : label,
            confidence      : confidence,
            audioFileURL    : audioURL,
            durationSeconds : realDuration  // ← pakai yang asli
        )
        sessionEvents.append(event)
        
        // Auto-persist ke disk tiap event
        // Supaya data tidak hilang kalau app crash atau iPhone restart
        persistToDisk()
        return event
    }
    
    // MARK: - Generate Summary
    func generateSummary(for date: Date) -> NightSummary {
        return NightSummary(
            date        : date,
            coughEvents : sessionEvents
        )
    }
    
    // MARK: - Recommendation Logic
    // Rule-based — tidak butuh model tambahan, hemat daya
    func generateRecommendation(from summary: NightSummary) -> Recommendation {
        
        // Kalau batuk terlalu sedikit, tidak bisa simpulkan apapun
        guard summary.totalCoughs >= minCoughsForReliableAnalysis else {
            return Recommendation(
                level   : .normal,
                title   : "Data Belum Cukup",
                message : "Batuk terdeteksi hanya \(summary.totalCoughs)x malam ini. "
                        + "Butuh minimal \(minCoughsForReliableAnalysis)x untuk analisis yang akurat.",
                actions : []
            )
        }
        
        let ratio = summary.symptomaticRatio
        
        switch ratio {
            
        case ..<lowThreshold:
            // < 30% symptomatic → aman
            return Recommendation(
                level   : .normal,
                title   : "Batuk Kamu Normal 👍",
                message : "Malam ini \(summary.totalCoughs)x batuk terdeteksi, "
                        + "\(summary.symptomaticCount)x (\(formatPercent(ratio))) symptomatic. "
                        + "Tidak ada yang perlu dikhawatirkan.",
                actions : [
                    .init(title: "Pantau malam berikutnya", isPrimary: false)
                ]
            )
            
        case lowThreshold..<mediumThreshold:
            // 30–60% symptomatic → waspada
            return Recommendation(
                level   : .warning,
                title   : "Ada Batuk yang Perlu Diperhatikan ⚠️",
                message : "Malam ini \(summary.totalCoughs)x batuk terdeteksi, "
                        + "\(summary.symptomaticCount)x (\(formatPercent(ratio))) symptomatic. "
                        + "Istirahat cukup dan pantau beberapa malam ke depan.",
                actions : [
                    .init(title: "Dengarkan rekaman batuk", isPrimary: false),
                    .init(title: "Pantau malam berikutnya",  isPrimary: true)
                ]
            )
            
        default:
            // > 60% symptomatic → ke dokter
            return Recommendation(
                level   : .critical,
                title   : "Disarankan Konsultasi ke Dokter 🏥",
                message : "Malam ini \(summary.totalCoughs)x batuk terdeteksi, "
                        + "\(summary.symptomaticCount)x (\(formatPercent(ratio))) symptomatic. "
                        + "Bawa rekaman batuk ini ke dokter untuk diagnosa lebih lanjut.",
                actions : [
                    .init(title: "Dengarkan rekaman batuk", isPrimary: false),
                    .init(title: "Bagikan ke dokter",        isPrimary: true)
                ]
            )
        }
    }
    
    // MARK: - Persistence
    // Simpan events ke disk secara incremental — tidak load semua ke memory
    private func persistToDisk() {
        // Snapshot di thread pemanggil supaya tidak race dengan append()
        let snapshot = sessionEvents
        DispatchQueue.global(qos: .background).async {
            let encoder = JSONEncoder()
            guard let data = try? encoder.encode(snapshot) else { return }
            
            let url = Self.persistenceURL()
            try? data.write(to: url, options: .atomic)
        }
    }
    
    // Load events dari disk — untuk resume kalau app restart di tengah malam
    func loadFromDisk() {
        guard let data = try? Data(contentsOf: Self.persistenceURL()),
              let events = try? JSONDecoder().decode([CoughEvent].self, from: data)
        else { return }
        sessionEvents = events
        print("✅ Resume: \(events.count) event loaded dari disk")
    }
    
    // Reset saat session baru dimulai
    func reset() {
        sessionEvents = []
        try? FileManager.default.removeItem(at: Self.persistenceURL())
    }
    
    private static func persistenceURL() -> URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("session_events.json")
        }
    
    // MARK: - Helpers
    private func formatPercent(_ value: Double) -> String {
        String(format: "%.0f%%", value * 100)
    }
}

// MARK: - Supporting Types

struct Recommendation {
    let level   : RecommendationLevel
    let title   : String
    let message : String
    let actions : [RecommendationAction]
}

enum RecommendationLevel {
    case normal, warning, critical
}

struct RecommendationAction {
    let title    : String
    let isPrimary: Bool
}
