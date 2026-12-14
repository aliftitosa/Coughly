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
    private var pendingAudioURL   : URL?
    private var pendingTimestamp  : Date?
    private var pendingDuration   : Double?
    private var pendingLabel      : CoughLabel?
    private var pendingConfidence : Float?
    private var sessionStartDate  : Date?
    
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
        aedService.onCoughDetected = { [weak self] samples, timestamp in
            guard let self else { return }
                
            self.detectorService.detect(samples: samples, timestamp: timestamp)
        }
        
        // 3. CoughDetectorService → ClassifierService
        detectorService.onCoughConfirmed = { [weak self] samples, timestamp in
            guard let self else { return }
            print("✅ Cough confirmed by detector!")

            self.recorderService.startCoughRecording(
                samples: samples,
                timestamp: timestamp
            )
            
            self.classifierService.classify(samples: samples, timestamp: timestamp)
        }
        
        // 4a. Recording selesai → simpan URL, coba finalize
        recorderService.onCoughRecordingReady = { [weak self] audioURL, timestamp, duration in
            guard let self else { return }
            self.pendingAudioURL  = audioURL
            self.pendingTimestamp = timestamp
            self.pendingDuration  = duration
            self.finalizeCoughEventIfReady()
        }
        
        // 4b. Klasifikasi selesai → simpan label, coba finalize
        classifierService.onClassificationResult = { [weak self] label, confidence, _ in
            guard let self else { return }
            self.pendingLabel      = label
            self.pendingConfidence = confidence
            self.finalizeCoughEventIfReady()
        }
    }
        
    
    // MARK: - Finalize Cough Event
    // Dipanggil dari dua callback — hanya jalan kalau keduanya sudah siap
    private func finalizeCoughEventIfReady() {
        guard
            let audioURL   = pendingAudioURL,
            let timestamp  = pendingTimestamp,
            let duration   = pendingDuration,
            let label      = pendingLabel,
            let confidence = pendingConfidence
        else { return }
        
        // Buat CoughEvent (session) lalu simpan permanen ke CoughStore
        let event = analysisService.addCoughEvent(
            label      : label,
            confidence : confidence,
            timestamp  : timestamp,
            audioURL   : audioURL,
            duration   : duration
        )
        coughStore?.add(event)
        
        currentSummary   = analysisService.generateSummary(for: sessionStartDate ?? Date())
        latestCoughEvent = currentSummary?.coughEvents.last
        
        print("✅ CoughEvent finalized — \(label.displayName) (\(String(format: "%.0f%%", confidence * 100)))")
        
        // Reset pending state
        pendingAudioURL   = nil
        pendingTimestamp  = nil
        pendingDuration   = nil
        pendingLabel      = nil
        pendingConfidence = nil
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
                self.pendingAudioURL  = nil
                self.pendingTimestamp = nil
                self.pendingDuration   = nil
                self.pendingLabel     = nil
                self.pendingConfidence = nil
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
