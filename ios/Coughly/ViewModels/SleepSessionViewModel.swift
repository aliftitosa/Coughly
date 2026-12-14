import Foundation
import Combine
import AVFoundation

@MainActor
class SleepSessionViewModel: ObservableObject {
    
    // MARK: - Services
    private let recorderService   = AudioRecorderService()
    private let aedService        = AEDService()
    private let detectorService   = CoughDetectorService()
    private let classifierService = ClassifierService()
    private let analysisService   = AnalysisService()
    
    // Penyimpanan permanen (dipakai AnalyticsView & CoughListView).
    // Di-inject dari CoughlyApp lewat ContentView.onAppear.
    private weak var coughStore   : CoughStore?
    
    // MARK: - Published State
    @Published var isSessionActive  = false
    @Published var currentSummary   : NightSummary?
    @Published var recommendation   : Recommendation?
    @Published var latestCoughEvent : CoughEvent?
    @Published var errorMessage     : String?
    @Published var showSummary      = false
    
    // MARK: - Pending State
    // Rekaman & klasifikasi selesai di waktu berbeda. Keduanya disimpan
    // per timestamp batuk, lalu dipasangkan saat dua-duanya sudah ada.
    private struct PendingRecording {
        let url      : URL
        let duration : Double
    }
    private struct PendingClassification {
        let label      : CoughLabel
        let confidence : Float
    }
    private var pendingRecordings      : [Date: PendingRecording]      = [:]
    private var pendingClassifications : [Date: PendingClassification] = [:]
    private var sessionStartDate       : Date?
    
    // MARK: - Init
    init() {
        setupPipeline()
    }
    
    func attach(_ store: CoughStore) {
        coughStore = store
    }
    
    // MARK: - Pipeline Setup
    private func setupPipeline() {
        
        // 1. AudioRecorderService → AEDService
        recorderService.onAudioChunkReady = { [weak self] samples, timestamp in
            guard let self else { return }
            self.aedService.process(samples: samples, timestamp: timestamp)
        }
        
        // 2. AEDService → CoughDetectorService
        aedService.onCoughDetected = { [weak self] event, detectorWindow, timestamp in
            guard let self else { return }
            self.detectorService.detect(window: detectorWindow, event: event, timestamp: timestamp)
        }
        
        // 3. CoughDetectorService → ClassifierService
        detectorService.onCoughConfirmed = { [weak self] samples, timestamp in
            guard let self else { return }
            print("✅ Cough confirmed by detector!")

            // Kalau recorder masih sibuk dengan batuk sebelumnya, batuk ini
            // sudah ikut terekam di sana → jangan buat event terpisah.
            let accepted = self.recorderService.startCoughRecording(
                samples: samples,
                timestamp: timestamp
            )
            guard accepted else { return }
            
            self.classifierService.classify(samples: samples, timestamp: timestamp)
        }
        
        // 4a. Recording selesai → simpan URL, coba finalize
        recorderService.onCoughRecordingReady = { [weak self] audioURL, timestamp, duration in
            guard let self else { return }
            self.pendingRecordings[timestamp] = PendingRecording(url: audioURL, duration: duration)
            self.finalizeCoughEventIfReady(for: timestamp)
        }
        
        // 4b. Klasifikasi selesai → simpan label, coba finalize
        classifierService.onClassificationResult = { [weak self] label, confidence, timestamp in
            guard let self else { return }
            self.pendingClassifications[timestamp] = PendingClassification(label: label, confidence: confidence)
            self.finalizeCoughEventIfReady(for: timestamp)
        }
    }
        
    
    // MARK: - Finalize Cough Event
    // Dipanggil dari dua callback — hanya jalan kalau keduanya sudah siap
    private func finalizeCoughEventIfReady(for timestamp: Date) {
        guard
            let recording      = pendingRecordings[timestamp],
            let classification = pendingClassifications[timestamp]
        else { return }
        
        pendingRecordings[timestamp]      = nil
        pendingClassifications[timestamp] = nil
        
        let label      = classification.label
        let confidence = classification.confidence
        
        // Buat CoughEvent (session) lalu simpan permanen ke CoughStore
        let event = analysisService.addCoughEvent(
            label      : label,
            confidence : confidence,
            timestamp  : timestamp,
            audioURL   : recording.url,
            duration   : recording.duration
        )
        coughStore?.add(event)
        
        currentSummary   = analysisService.generateSummary(for: sessionStartDate ?? Date())
        latestCoughEvent = currentSummary?.coughEvents.last
        
        print("✅ CoughEvent finalized — \(label.displayName) (\(String(format: "%.0f%%", confidence * 100)))")
    }
    
    // MARK: - Session Control
    func startSession() {
        recorderService.requestPermission { [weak self] granted in
            guard let self else { return }
            guard granted else {
                self.errorMessage = "Izin mikrofon diperlukan untuk merekam batuk."
                return
            }
            
            do {
                // Reset semua service
                self.aedService.reset()
                self.analysisService.reset()
                self.currentSummary   = nil
                self.recommendation   = nil
                self.latestCoughEvent = nil
                self.pendingRecordings.removeAll()
                self.pendingClassifications.removeAll()
                self.sessionStartDate = Date()
                
                try self.recorderService.startSession()
                self.isSessionActive = true
                print("✅ Sleep session dimulai: \(self.sessionStartDate!)")
                
            } catch {
                self.errorMessage = "Gagal memulai recording: \(error.localizedDescription)"
            }
        }
    }
    
    func stopSession() {
        _ = recorderService.stopSession()
        
        // ← Ambil summary dari analysisService, bukan recorderService
        let summary    = analysisService.generateSummary(for: sessionStartDate ?? Date())
        recommendation = analysisService.generateRecommendation(from: summary)
        currentSummary = summary
        isSessionActive = false
        showSummary    = true
        
        print("🛑 Sleep session selesai")
        print("   Total batuk : \(summary.totalCoughs)")
        print("   Symptomatic : \(summary.symptomaticCount)")
        print("   Rekomendasi : \(recommendation?.title ?? "-")")
    }
    
    // MARK: - Resume
    func resumeIfNeeded() {
        guard !isSessionActive else { return }
        analysisService.loadFromDisk()
        let summary = analysisService.generateSummary(for: sessionStartDate ?? Date())
        guard summary.totalCoughs > 0 else { return }
        currentSummary   = summary
        latestCoughEvent = summary.coughEvents.last
        print("📂 Resume: \(summary.totalCoughs) event")
    }
}
