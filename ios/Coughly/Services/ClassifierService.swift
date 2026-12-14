import Foundation
import CoreML
import SoundAnalysis
import AVFoundation
import Combine

class ClassifierService: NSObject, ObservableObject {

    // MARK: - Properties
    private var request       : SNClassifySoundRequest?
    private let analysisQueue = DispatchQueue(label: "com.coughanalysis.classifier", qos: .userInitiated)
    private let threshold     : Double = 0.40

    // 16,000 Hz × 2 detik = 32,000 samples
    private static let classifierWindowSamples = 32_000

    /// (label, confidence label tsb, timestamp batuk asal).
    /// Timestamp dipakai ViewModel untuk memasangkan hasil ini
    /// dengan rekaman batuk yang sama.
    var onClassificationResult: ((CoughLabel, Float, Date) -> Void)?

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
            let model           = try MLModel(contentsOf: modelURL, configuration: config)
            request             = try SNClassifySoundRequest(mlModel: model)
            print("✅ CoreML model loaded")
        } catch {
            print("❌ Gagal load model: \(error)")
        }
    }

    // MARK: - Classify
    // Tiap batuk dianalisis dengan analyzer + observer BARU:
    // - hasil batuk A tidak bisa tertukar dengan batuk B
    // - frame position 0 aman karena analyzer tidak dipakai ulang
    // - semua window dari satu klip dirata-rata → tepat 1 hasil per batuk
    func classify(samples: [Float], timestamp: Date) {
        guard let request else {
            print("❌ Request nil! Model tidak ter-load")
            return
        }

        let format        = format16k
        let threshold     = self.threshold
        let windowSamples = Self.classifierWindowSamples

        analysisQueue.async { [weak self] in
            let input = Self.fitToWindow(samples, length: windowSamples)
            guard let buffer = Self.makeBuffer(input, format: format) else {
                print("❌ Buffer nil")
                return
            }

            let collector = SymptomaticConfidenceCollector()
            let analyzer  = SNAudioStreamAnalyzer(format: format)
            do {
                try analyzer.add(request, withObserver: collector)
            } catch {
                print("❌ Gagal menambah request ke analyzer: \(error)")
                return
            }

            analyzer.analyze(buffer, atAudioFramePosition: 0)
            analyzer.completeAnalysis()  // flush: semua hasil sudah terkirim setelah ini

            guard let symptomaticConf = collector.meanConfidence else {
                print("⚠️ Classifier tidak menghasilkan output")
                return
            }

            let label: CoughLabel = symptomaticConf >= threshold ? .symptomatic : .healthy
            // Confidence = keyakinan terhadap label yang dipilih
            let confidence = label == .symptomatic ? symptomaticConf : 1 - symptomaticConf

            print("📊 Classifier → \(label.rawValue) (symptomatic conf: \(String(format: "%.2f", symptomaticConf)))")

            DispatchQueue.main.async {
                self?.onClassificationResult?(label, Float(confidence), timestamp)
            }
        }
    }

    // MARK: - Helpers

    /// Pad dengan nol / potong supaya panjangnya tepat `length`.
    nonisolated private static func fitToWindow(_ samples: [Float], length: Int) -> [Float] {
        if samples.count < length {
            return samples + [Float](repeating: 0, count: length - samples.count)
        }
        return Array(samples.prefix(length))
    }

    nonisolated private static func makeBuffer(_ samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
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

// MARK: - Results Observer

/// Kumpulkan confidence "symptomatic" dari semua window dalam satu analisis.
/// Satu instance hanya dipakai untuk satu batuk.
private final class SymptomaticConfidenceCollector: NSObject, SNResultsObserving {

    nonisolated(unsafe) private var confidences: [Double] = []

    nonisolated var meanConfidence: Double? {
        guard !confidences.isEmpty else { return nil }
        return confidences.reduce(0, +) / Double(confidences.count)
    }

    nonisolated func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let result = result as? SNClassificationResult else { return }
        confidences.append(result.classification(forIdentifier: "symptomatic")?.confidence ?? 0)
    }

    nonisolated func request(_ request: SNRequest, didFailWithError error: Error) {
        print("❌ SoundAnalysis error: \(error)")
    }
}
