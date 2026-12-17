import Foundation
import CoreML

/// Healthy vs symptomatic for one detected cough (2 s @ 16 kHz).
/// Runs the distilled student (ml/notebooks/06-retraining/07) directly with Core ML.
/// No SoundAnalysis: the AED already hands over exactly 2 s of audio.
final class ClassifierService {

    nonisolated private static let windowSamples = 32_000          // model input: 2 s @ 16 kHz

    private let queue = DispatchQueue(label: "com.coughly.classifier", qos: .userInitiated)
    private var model: MLModel?
    private var threshold: Double = 0.5                             // replaced by the model's own value

    /// (label, confidence in that label, timestamp of the cough it belongs to)
    var onClassificationResult: ((CoughLabel, Float, Date) -> Void)?

    init() {
        loadModel()
    }

    // MARK: - Load Model

    private func loadModel() {
        guard let url = Bundle.main.url(forResource: "CoughClassifier", withExtension: "mlmodelc") else {
            print("⚠️ CoughClassifier not bundled: coughs are counted but not classified. "
                  + "Rebuild it with ml/notebooks/07-export (HeAR-derived, not committed to git).")
            return
        }
        do {
            let config          = MLModelConfiguration()
            config.computeUnits = .all
            let loaded          = try MLModel(contentsOf: url, configuration: config)
            model               = loaded
            threshold           = ModelMetadata.threshold(of: loaded, fallback: threshold)
            print("✅ CoughClassifier loaded, threshold \(threshold)")
        } catch {
            print("❌ Failed to load CoughClassifier: \(error)")
        }
    }

    // MARK: - Classify

    func classify(samples: [Float], timestamp: Date) {
        guard let model else {
            report(.unclassified, confidence: 0, timestamp: timestamp)
            return
        }
        let threshold = self.threshold

        queue.async { [weak self] in
            do {
                let output = try model.prediction(from: Self.makeInput(samples))
                guard let probability = output.featureValue(for: "symptomaticProbability")?
                        .multiArrayValue?[0].doubleValue else {
                    throw NSError(domain: "ClassifierService", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "missing symptomaticProbability"])
                }
                let label: CoughLabel = probability >= threshold ? .symptomatic : .healthy
                let confidence = Float(label == .symptomatic ? probability : 1 - probability)
                self?.report(label, confidence: confidence, timestamp: timestamp)
            } catch {
                print("❌ CoughClassifier prediction failed: \(error)")
                self?.report(.unclassified, confidence: 0, timestamp: timestamp)
            }
        }
    }

    // MARK: - Helpers

    private func report(_ label: CoughLabel, confidence: Float, timestamp: Date) {
        DispatchQueue.main.async { [weak self] in
            self?.onClassificationResult?(label, confidence, timestamp)
        }
    }

    /// Exactly 2 s. Shorter input is looped, never zero-padded (same as training).
    nonisolated private static func makeInput(_ samples: [Float]) throws -> MLFeatureProvider {
        guard !samples.isEmpty else {
            throw NSError(domain: "ClassifierService", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "empty audio"])
        }
        let array   = try MLMultiArray(shape: [1, NSNumber(value: windowSamples)], dataType: .float32)
        let pointer = array.dataPointer.bindMemory(to: Float.self, capacity: windowSamples)
        for i in 0..<windowSamples {
            pointer[i] = samples[i % samples.count]
        }
        return try MLDictionaryFeatureProvider(dictionary: ["audioSamples": MLFeatureValue(multiArray: array)])
    }
}
