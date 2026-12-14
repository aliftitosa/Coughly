import Foundation
import Combine

/// Pusat penyimpanan semua data batuk.
/// Simpan ke disk otomatis setiap kali `events` berubah.
/// Gunakan sebagai @StateObject / @EnvironmentObject di SwiftUI.
final class CoughStore: ObservableObject {

    // MARK: - Published State

    @Published private(set) var events: [CoughEvent] = []

    // MARK: - Private

    private let saveURL: URL
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Init

    init() {
        // Simpan file JSON di Documents/cough_events.json
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        saveURL = docs.appendingPathComponent("cough_events.json")

        load()

        // Auto-save setiap kali events berubah (debounce 0.5 dtk agar tidak terlalu sering)
        $events
            .dropFirst()                         // skip nilai awal dari load()
            .debounce(for: .milliseconds(500), scheduler: DispatchQueue.global(qos: .background))
            .sink { [weak self] _ in self?.save() }
            .store(in: &cancellables)
    }

    // MARK: - Public API

    /// Tambah satu event batuk baru.
    func add(_ event: CoughEvent) {
        DispatchQueue.main.async {
            self.events.append(event)
        }
    }

    /// Hapus event batuk (dan file audionya dari disk).
    func delete(_ event: CoughEvent) {
        DispatchQueue.main.async {
            self.events.removeAll { $0.id == event.id }
        }
        deleteAudioFile(for: event)
    }

    /// Hapus beberapa event sekaligus (misal dari swipe-to-delete di List).
    func delete(at offsets: IndexSet, from dayEvents: [CoughEvent]) {
        let toDelete = offsets.map { dayEvents[$0] }
        toDelete.forEach { delete($0) }
    }

    /// Semua event di tanggal tertentu, diurutkan dari yang terbaru.
    func events(on date: Date) -> [CoughEvent] {
        let calendar = Calendar.current
        return events
            .filter { calendar.isDate($0.timestamp, inSameDayAs: date) }
            .sorted { $0.timestamp > $1.timestamp }
    }

    /// Tanggal-tanggal yang punya minimal 1 event (untuk highlight di kalender).
    var datesWithEvents: Set<DateComponents> {
        let calendar = Calendar.current
        return Set(events.map {
            calendar.dateComponents([.year, .month, .day], from: $0.timestamp)
        })
    }

    // MARK: - Persistence

    private func load() {
        guard FileManager.default.fileExists(atPath: saveURL.path) else {
            print("📂 CoughStore: belum ada data tersimpan.")
            return
        }

        do {
            let data    = try Data(contentsOf: saveURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            events = try decoder.decode([CoughEvent].self, from: data)
            print("✅ CoughStore: berhasil load \(events.count) event.")
        } catch {
            print("❌ CoughStore load error: \(error)")
        }
    }

    private func save() {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting     = .prettyPrinted
            let data = try encoder.encode(events)
            try data.write(to: saveURL, options: .atomicWrite)
            print("💾 CoughStore: \(events.count) event tersimpan.")
        } catch {
            print("❌ CoughStore save error: \(error)")
        }
    }

    private func deleteAudioFile(for event: CoughEvent) {
        let url = event.audioFileURL
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
            print("🗑️ Audio dihapus: \(url.lastPathComponent)")
        } catch {
            print("❌ Gagal hapus audio: \(error)")
        }
    }
}
