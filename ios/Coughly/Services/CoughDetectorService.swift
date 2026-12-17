import Foundation
import CoreML
import SoundAnalysis
import AVFoundation

final class CoughDetectorService: NSObject {
    
    // MARK: - Properties
    private var model         : MLModel?
    private var request       : SNClassifySoundRequest?
    
    private let analysisQueue = DispatchQueue(label: "com.coughanalysis.detector", qos: .userInitiated)
    
    // Replaced in loadModel() by the threshold stored inside the model (06.2: recall ≥ 0.90)
    private var threshold     : Double = 0.60
    private let format16k     = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16000,
        channels: 1,
        interleaved: false
    )!
    
    private var activeObserver: CoughDetectorObserver?
    
    var onCoughConfirmed      : (([Float], Date) -> Void)?
    
    // MARK: - Init
    override init() {
        super.init()
        loadModel()
    }
    
    
    // MARK: - Load Model
    private func loadModel() {
        guard let modelURL = Bundle.main.url(
            forResource: "CoughDetection",
            withExtension: "mlmodelc")
        else { return }
        
        do {
            let config          = MLModelConfiguration()
            config.computeUnits = .cpuAndNeuralEngine
            model               = try MLModel(
                contentsOf: modelURL,
                configuration: config
            )
            
            request             = try SNClassifySoundRequest(mlModel: model!)
            threshold = ModelMetadata.threshold(of: model!, fallback: threshold)
            print("✅ CoughDetector loaded, threshold \(threshold)")
        } catch {
            print("❌ CoughDetector error: \(error)")
        }
    }
    
    // MARK: - Detect
    // MARK: - Detect
    /// - Parameters:
    ///   - window: tepat 4 s audio asli untuk model (tanpa zero-padding)
    ///   - event:  2 s audio di sekitar batuk, diteruskan ke recorder & classifier
    func detect(window: [Float], event: [Float], timestamp: Date) {
        
        guard request != nil else {
            print("❌ Request nil! Model tidak ter-load")
            return
        }
        
        // CoughDetection dilatih dengan jendela 4 detik = 64,000 samples.
        // Input yang tidak pas ditolak, bukan ditambal nol (lihat AEDService).
        let detectionWindowSamples = 64_000
        guard window.count == detectionWindowSamples else {
            print("⚠️ Detector window \(window.count) samples, expected \(detectionWindowSamples). Skipped.")
            return
        }
        
        let capturedWindow    = window
        let capturedEvent     = event
        let capturedTimestamp = timestamp
        let callback          = self.onCoughConfirmed
        
        analysisQueue.async { [weak self] in
            guard let self else { return }
            
            guard let buffer = self.floatsToPCMBuffer(
                capturedWindow,
                format: self.format16k
            ) else {
                print("❌ Buffer Cough Detection nil")
                return
            }
            
            // Buffer → temp WAV (SNAudioFileAnalyzer butuh file)
            let tempURL = FileManager.default
                .temporaryDirectory
                .appendingPathComponent("detect_\(UUID().uuidString).wav")
            
            defer { try? FileManager.default.removeItem(at: tempURL) }
            
            do {
                let writeFile = try AVAudioFile(
                    forWriting: tempURL,
                    settings: self.format16k.settings
                )
                try writeFile.write(from: buffer)
            } catch {
                print("❌ File write error: \(error)")
                return
            }
            
            do {
                let analyzer = try SNAudioFileAnalyzer(url: tempURL)
                
                let observer = CoughDetectorObserver(threshold: self.threshold) {
                    DispatchQueue.main.async {
                        print("✅ Cough confirmed! Forwarding \(capturedEvent.count) event samples")
                        // Recorder & classifier menerima event 2 s, bukan jendela 4 s
                        callback?(capturedEvent, capturedTimestamp)
                    }
                }
                
                guard let request = self.request else {
                    print("❌ Request hilang sebelum analyze")
                    return
                }
                
                self.activeObserver = observer
                try analyzer.add(request, withObserver: observer)
                analyzer.analyze()
                self.activeObserver = nil
                
            } catch {
                print("❌ CoughDetector analyze error: \(error)")
            }
        }
    }
    
    
    // MARK: - Float → PCM Buffer
    private func floatsToPCMBuffer(_ samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: format,
            frameCapacity: AVAudioFrameCount(samples.count))
        else { return nil }
        
        buffer.frameLength = AVAudioFrameCount(samples.count)
        
        samples.withUnsafeBufferPointer {
            buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count)
        }
        return buffer
    }
}

// MARK: - Sound Analysis Observer
private final class CoughDetectorObserver: NSObject, SNResultsObserving {
    
    private let threshold        : Double
    private let onCoughConfirmed : @Sendable () -> Void
    
    init(
        threshold: Double,
        onCoughConfirmed: @escaping @Sendable () -> Void) {
            
            self.threshold        = threshold
            self.onCoughConfirmed = onCoughConfirmed
            
            super.init()
        }
    
    nonisolated func request(
        _ request: SNRequest,
        didProduce result: SNResult
    ) {
        
        guard let classificationResult = result as? SNClassificationResult
        else { return }
        
        let coughConfidence = classificationResult.classification(
            forIdentifier: "cough")?.confidence ?? 0
        
        print("🎯 CoughDetector: cough=\(String(format: "%.2f", coughConfidence))")
        
        if coughConfidence >= threshold {
            print("✅ Confirmed cough!")
            onCoughConfirmed()
        }
    }
    
    nonisolated func request(
        _ request: SNRequest,
        didFailWithError error: Error) {
            
            print("❌ CoughDetector error: \(error)")
        }
}
