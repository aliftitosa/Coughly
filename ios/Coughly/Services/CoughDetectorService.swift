import Foundation
import CoreML
import SoundAnalysis
import AVFoundation

final class CoughDetectorService: NSObject {
    
    // MARK: - Properties
    private var model         : MLModel?
    private var request       : SNClassifySoundRequest?
    
    private let analysisQueue = DispatchQueue(label: "com.coughanalysis.detector", qos: .userInitiated)
    
    private let threshold     : Double = 0.60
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
    
    //    let inputBuffer = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: AVAudioFrameCount(samples.count))!
    //    func inputBuffer;.frameLength = AVAudioFrameCount(samples.count)
    //    samples.withUnsafeBufferPointer {
    //        inputBuffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count)
    //    }
    //
    //    let outputFrameCapacity = AVAudioFrameCount(Double(samples.count) * 16000 / 48000)
    //    let outputBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: outputFrameCapacity)!
    //
    //    var error: NSError?
    //    func converter;.convert(to: outputBuffer, error: &error) { _, outStatus in
    //        outStatus.pointee = .haveData
    //        return inputBuffer
    //    }
    //
    //    if; let err = error {
    //        print("❌ Resample error: \(err)")
    //        return samples
    //    }
    //
    //        let frameLength = Int(outputBuffer.frameLength)
    //        return Array(UnsafeBufferPointer(start: outputBuffer.floatChannelData![0], count: frameLength))
    //        }
    
    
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
            print("✅ CoughDetector loaded")
        } catch {
            print("❌ CoughDetector error: \(error)")
        }
    }
    
    // MARK: - Detect
    func detect(
        samples: [Float],
        timestamp: Date
    ) {
        print("🔍 detect() dipanggil: \(samples.count) samples")
        
        guard request != nil else {
            print("❌ Request nil! Model tidak ter-load")
            return
        }
        
        let capturedSamples = samples
        let capturedTimestamp = timestamp
        let callback = self.onCoughConfirmed
        
        analysisQueue.async { [weak self] in
            guard let self = self else { return }
            
            // Audio yang masuk ke sini dipertahankan AS-IS.
            // Tidak ada resampling / normalization / perubahan pitch.
            let originalSamples = capturedSamples
            
            print("🎧 Detector input: \(originalSamples.count) samples")
            
            let originalDuration =
            Double(originalSamples.count) / 16000.0
            
            print(
                "🎧 Detector duration: \(String(format: "%.2f", originalDuration))s"
            )
            
            // =========================================================
            // INPUT KE MODEL COUGH DETECTION
            // Create ML window = 4 detik
            // 16,000 Hz × 4 = 64,000 samples
            // =========================================================
            
            let detectionWindowSamples = 64_000
            
            var modelSamples = originalSamples
            
            if modelSamples.count < detectionWindowSamples {
                let paddingCount =
                detectionWindowSamples - modelSamples.count
                
                modelSamples.append(
                    contentsOf: [Float](
                        repeating: 0,
                        count: paddingCount
                    )
                )
                
            } else if modelSamples.count > detectionWindowSamples {
                modelSamples = Array(
                    modelSamples.prefix(detectionWindowSamples)
                )
            }
            
            print(
                "📤 Cough Detection input: \(modelSamples.count) samples"
            )
            
            print(
                "📤 Cough Detection duration: \(String(format: "%.2f", Double(modelSamples.count) / 16000.0))s"
            )
            
            // =========================================================
            // FLOAT ARRAY → PCM BUFFER
            // =========================================================
            
            guard let buffer = self.floatsToPCMBuffer(
                modelSamples,
                format: self.format16k
            ) else {
                print("❌ Buffer Cough Detection nil")
                return
            }
            
            // =========================================================
            // BUFFER → TEMP WAV
            // =========================================================
            
            let tempURL = FileManager.default
                .temporaryDirectory
                .appendingPathComponent(
                    "detect_\(UUID().uuidString).wav"
                )
            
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
            
            // =========================================================
            // SOUND ANALYSIS
            // =========================================================
            
            do {
                let analyzer = try SNAudioFileAnalyzer(
                    url: tempURL
                )
                
                let observer = CoughDetectorObserver(
                    threshold: self.threshold
                ) {
                    DispatchQueue.main.async {
                        
                        print("✅ Cough confirmed!")
                        
                        // PENTING:
                        // originalSamples adalah audio ASLI yang masuk
                        // ke detector.
                        //
                        // Jangan membuat ulang 32,000 samples di sini.
                        // Jangan padding silence di sini.
                        //
                        // Audio ini langsung diteruskan ke pipeline
                        // recording + classifier.
                        
                        print(
                            "🎯 Event audio: \(originalSamples.count) samples"
                        )
                        
                        print(
                            "🎯 Event duration: \(String(format: "%.2f", Double(originalSamples.count) / 16000.0))s"
                        )
                        
                        callback?(
                            originalSamples,
                            capturedTimestamp
                        )
                    }
                }
                
                self.activeObserver = observer
                
                guard let request = self.request else {
                    print("❌ Request hilang sebelum analyze")
                    
                    self.activeObserver = nil
                    
                    try? FileManager.default.removeItem(
                        at: tempURL
                    )
                    
                    return
                }
                
                try analyzer.add(
                    request,
                    withObserver: observer
                )
                
                analyzer.analyze()
                
                print("✅ analyzer.analyze() selesai")
                
                self.activeObserver = nil
                
                try? FileManager.default.removeItem(
                    at: tempURL
                )
                
            } catch {
                print(
                    "❌ CoughDetector analyze error: \(error)"
                )
                
                try? FileManager.default.removeItem(
                    at: tempURL
                )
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
