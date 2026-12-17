import Foundation

/// A sound the AED thinks may be a cough, located on the session's continuous
/// 16 kHz timeline, so the recorder can later cut exactly the right audio.
struct CoughCandidate {
    let timestamp        : Date      // wall-clock time of the onset
    let startSample      : Int       // absolute sample index of the onset
    let endSample        : Int       // absolute sample index of the offset
    let detectorWindow   : [Float]   // 4 s of real audio for CoughDetection
    let classifierWindow : [Float]   // 2 s centred on the cough for CoughClassifier

    var durationSeconds: Double { Double(endSample - startSample) / 16_000 }
}
