import CoreML

/// Thresholds travel inside the model file (written by ml/notebooks/07-export),
/// so a new model can never ship with an old, hand-typed threshold.
enum ModelMetadata {

    static func threshold(of model: MLModel, fallback: Double) -> Double {
        let metadata = model.modelDescription.metadata[.creatorDefinedKey] as? [String: String]
        guard let value = metadata?["coughly.threshold"], let threshold = Double(value) else {
            print("⚠️ No coughly.threshold in model metadata, using fallback \(fallback)")
            return fallback
        }
        return threshold
    }
}
