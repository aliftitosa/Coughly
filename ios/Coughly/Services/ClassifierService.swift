import Foundation
import CoreML
import SoundAnalysis
import Accelerate
import AVFoundation
import Combine

class ClassifierService: NSObject, ObservableObject {
    
    // MARK: - Properties
    private var model         : MLModel?
    private var request       : SNClassifySoundRequest?
    private let analysisQueue = DispatchQueue(label: "com.coughanalysis.classifier", qos: .userInitiated)
    private let threshold     : Double = 0.40
    
    // ← Jadikan property supaya tidak di-deallocate
    private var analyzer      : SNAudioStreamAnalyzer?
    private var observer      : CoughSoundObserver?
    
    var onClassificationResult: ((CoughLabel, Float, [Float]) -> Void)?
    
    private let format16k = AVAudioFormat(
        commonFormat : .pcmFormatFloat32,
        sampleRate   : 16000,
        channels     : 1,
        interleaved  : false
    )!
    
    // MARK: - Init
    override init() {
        super.init()
        loadModel()
    }
    
    // MARK: - Load Model
    private func loadModel() {
        guard let modelURL = Bundle.main.url(
            forResource  : "CoughClassifier",
            withExtension: "mlmodelc"
        ) else {
            print("❌ CoreML model tidak ditemukan")
            return
        }
        
        do {
            let config          = MLModelConfiguration()
            config.computeUnits = .cpuAndNeuralEngine
            model               = try MLModel(contentsOf: modelURL, configuration: config)
            request             = try SNClassifySoundRequest(mlModel: model!)
            
//            // ← Setup analyzer sekali saja saat load model
//            let format16k = AVAudioFormat(
//                commonFormat : .pcmFormatFloat32,
//                sampleRate   : 16000,
//                channels     : 1,
//                interleaved  : false
//            )!
            
            analyzer = SNAudioStreamAnalyzer(format: format16k)
            observer = CoughSoundObserver(
                threshold: threshold,
                onResult : { [weak self] label, confidence in
                    guard let self else { return }
                    DispatchQueue.main.async {
                        self.onClassificationResult?(label, Float(confidence), [])
                    }
                }
            )
            
            try analyzer?.add(request!, withObserver: observer!)
            print("✅ CoreML model loaded")
            
        } catch {
            print("❌ Gagal load model: \(error)")
        }
    }
    
    // MARK: - Classify
    func classify(samples: [Float], timestamp: Date) {
        guard let analyzer else {
            print("❌ Analyzer nil")
            return
        }
        
        let capturedSamples = samples
        let capturedFormat  = format16k  // ← capture sebelum masuk closure
        
        observer?.currentSamples = capturedSamples
        observer?.onResultWithSamples = { [weak self] label, confidence in
            guard let self else { return }
            DispatchQueue.main.async {
                self.onClassificationResult?(label, Float(confidence), capturedSamples)
            }
        }
        
        analysisQueue.async { [weak self] in
            guard let self else { return }
            
            // ========================================================
            // CLASSIFIER WINDOW = 2 DETIK
            //
            // 16,000 Hz × 2 detik = 32,000 samples
            //
            // Audio tidak:
            // - di-resample
            // - di-normalize
            // - diubah pitch
            // - diubah speed
            // ========================================================
            
            let classifierWindowSamples = 32_000
            
            var classifierSamples = capturedSamples
            
            if classifierSamples.count < classifierWindowSamples {
                
                classifierSamples.append(
                    contentsOf: [Float](
                        repeating: 0,
                        count: classifierWindowSamples
                            - classifierSamples.count
                    )
                )
                
            } else if classifierSamples.count > classifierWindowSamples {
                
                classifierSamples = Array(
                    classifierSamples.prefix(
                        classifierWindowSamples
                    )
                )
            }
            
            print(
                "📤 Classifier input: \(classifierSamples.count) samples"
            )
            
            print(
                "📤 Classifier duration: \(String(format: "%.2f", Double(classifierSamples.count) / 16000.0))s"
            )
            
            guard let buffer = self.floatsToPCMBuffer(
                classifierSamples,
                format: capturedFormat
            ) else {
                print("❌ Buffer nil")
                return
            }
            
            analyzer.analyze(
                buffer,
                atAudioFramePosition: 0
            )
        }
    }
    
    // MARK: - Helpers
//    private func normalizeAmplitude(_ samples: [Float]) -> [Float] {
//        var peak: Float = 0
//        vDSP_maxmgv(samples, 1, &peak, vDSP_Length(samples.count))
//        guard peak > 0 else { return samples }
//        var result = samples
//        var scalar = 0.95 / peak
//        vDSP_vsmul(result, 1, &scalar, &result, 1, vDSP_Length(result.count))
//        return result
//    }
    
    private func floatsToPCMBuffer(_ samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat     : format,
            frameCapacity : AVAudioFrameCount(samples.count)
        ) else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer {
            buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count)
        }
        return buffer
    }
}

// MARK: - Sound Observer
class CoughSoundObserver: NSObject, SNResultsObserving {
    
    private let threshold           : Double
    var currentSamples              : [Float] = []
    nonisolated(unsafe) var onResultWithSamples : ((CoughLabel, Double) -> Void)?
    nonisolated let onResult        : (CoughLabel, Double) -> Void
    
    init(threshold: Double, onResult: @escaping (CoughLabel, Double) -> Void) {
        self.threshold = threshold
        self.onResult  = onResult
    }
    
    nonisolated func request(_ request: SNRequest, didProduce result: SNResult) {
        print("📨 SoundAnalysis result diterima")
        guard let classificationResult = result as? SNClassificationResult else {
            print("❌ Bukan SNClassificationResult")
            return
        }
        
        let symptomaticConf = classificationResult.classification(forIdentifier: "symptomatic")?.confidence ?? 0
        let healthyConf     = classificationResult.classification(forIdentifier: "healthy")?.confidence ?? 0
        
        print("📊 Conf → symptomatic: \(symptomaticConf) | healthy: \(healthyConf)")
        
        let label: CoughLabel = symptomaticConf >= threshold ? .symptomatic : .healthy
        
        // Pakai onResultWithSamples kalau ada, fallback ke onResult
        if let callback = onResultWithSamples {
            DispatchQueue.main.async { callback(label, symptomaticConf) }
        } else {
            DispatchQueue.main.async { self.onResult(label, symptomaticConf) }
        }
    }
    
    nonisolated func request(_ request: SNRequest, didFailWithError error: Error) {
        print("❌ SoundAnalysis error: \(error)")
    }
}
