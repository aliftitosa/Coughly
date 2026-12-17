import Foundation
import Accelerate

/// Acoustic event detection: finds short, loud sounds on the continuous session timeline
/// and hands each one to the cough detector as a `CoughCandidate`.
class AEDService {
    
    // MARK: - Configuration (tunable)
    // Duration of one sound that can be a cough (seconds)
    private let minCoughDuration : Double = 0.15
    // Kept at 1.5 s. Raising it to 3 s (to catch the 1.8% of continuous coughs > 1.5 s,
    // see 06.6) let speech phrases through and caused more false detections on device.
    private let maxCoughDuration : Double = 1.50
    // A cough often has a short dip between its explosive and voiced phases. Sounds
    // separated by less than this are one event (otherwise one cough = two events).
    private let mergeGapSeconds  : Double = 0.30
    // A candidate must be at least this loud relative to the loudest sound in its 4 s
    // detector window (RMS ratio, ≈ −10 dB). The detector was trained on windows where the
    // cough is the loudest part, so a quiet noise next to a cough would otherwise be
    // "confirmed" because of the cough beside it.
    private let dominanceRatio   : Float  = 0.30
    // RMS threshold for an onset (more selective than silence)
    private let aedThreshold     : Float  = 0.010
    private let sampleRate       : Double = 16000
    private let frameLength      : Int    = 512
    private let hopLength        : Int    = 256
    
    // Classifier input (CoughClassifier window = 2 s), centred on the cough
    private let eventSeconds          : Double = 2.0
    // Detector input (CoughDetection window = 4 s), centred on the cough.
    // Always real audio: zero-padding lowered detector specificity
    // (ml/notebooks/05-evaluation/01_baseline_createml.ipynb).
    private let detectorWindowSeconds : Double = 4.0
    
    // Continuous audio (no gaps) + where it sits on the session timeline
    private var rollingBuffer     : [Float] = []
    private var bufferStartSample : Int     = 0      // absolute index of rollingBuffer[0]
    private var bufferStartDate   : Date?            // wall-clock time of rollingBuffer[0]
    private var lastEmittedEnd    : Int     = .min   // absolute end of the last candidate sent
    
    var onCoughDetected: ((CoughCandidate) -> Void)?
    
    private struct Segment {
        var start : Int     // index in rollingBuffer
        var end   : Int
        var peak  : Float   // loudest smoothed frame RMS inside the segment
    }
    
    // MARK: - Process Audio Chunk
    // Called with every consecutive 2 s chunk of the session timeline.
    func process(samples: [Float], startSample: Int, startDate: Date) {
        // A gap in the timeline (engine restart, interruption): start over, so no
        // window ever stitches together audio from different moments.
        if rollingBuffer.isEmpty || startSample != bufferStartSample + rollingBuffer.count {
            if !rollingBuffer.isEmpty { print("↩️ AED: audio gap, buffer reset") }
            rollingBuffer     = []
            bufferStartSample = startSample
            bufferStartDate   = startDate
        }
        rollingBuffer.append(contentsOf: samples)
        
        let windowSamples = Int(sampleRate * detectorWindowSeconds)
        let eventSamples  = Int(sampleRate * eventSeconds)
        let mergeGap      = Int(sampleRate * mergeGapSeconds)
        
        // Wait for 4 s of real audio so the detector window never needs padding.
        guard rollingBuffer.count >= windowSamples, let startOfBuffer = bufferStartDate else { return }
        
        let frames        = smoothRMS(computeRMSFrames(rollingBuffer), windowSize: 3)
        let newAudioStart = rollingBuffer.count - samples.count
        
        // Only events that end in the NEW audio; older ones were handled in earlier calls.
        let segments = mergeClose(detectSegments(frames), gap: mergeGap).filter { $0.end > newAudioStart }
        
        for segment in segments {
            // Already part of the previous candidate (e.g. its second phase finished later)
            guard bufferStartSample + segment.start >= lastEmittedEnd + mergeGap else { continue }
            
            let centre   = (segment.start + segment.end) / 2
            let detector = bounds(endingAt: centre + windowSamples / 2, length: windowSamples)
            
            // Quieter sounds right before/after a cough are not candidates of their own
            let windowPeak = peak(of: frames, samplesFrom: detector.start, to: detector.end)
            guard segment.peak >= dominanceRatio * windowPeak else {
                print("🔇 AED: skipped a quieter sound next to a louder one")
                continue
            }
            
            let classifier = bounds(endingAt: centre + eventSamples / 2, length: eventSamples)
            lastEmittedEnd = bufferStartSample + segment.end
            
            onCoughDetected?(CoughCandidate(
                timestamp        : startOfBuffer.addingTimeInterval(Double(segment.start) / sampleRate),
                startSample      : bufferStartSample + segment.start,
                endSample        : bufferStartSample + segment.end,
                detectorWindow   : Array(rollingBuffer[detector.start..<detector.end]),
                classifierWindow : Array(rollingBuffer[classifier.start..<classifier.end])
            ))
        }
        
        // Keep just enough history for the next detector window
        let keepSamples = windowSamples + Int(sampleRate * 0.5)
        if rollingBuffer.count > keepSamples {
            let drop = rollingBuffer.count - keepSamples
            rollingBuffer.removeFirst(drop)
            bufferStartSample += drop
            bufferStartDate    = startOfBuffer.addingTimeInterval(Double(drop) / sampleRate)
        }
    }
    
    // MARK: - Segment Detection
    private func detectSegments(_ smoothed: [Float]) -> [Segment] {
        var segments   = [Segment]()
        var onsetFrame : Int?
        var segmentPeak: Float = 0
        
        for (i, rms) in smoothed.enumerated() {
            if rms >= aedThreshold {
                if onsetFrame == nil { onsetFrame = i; segmentPeak = 0 }
                segmentPeak = max(segmentPeak, rms)
            } else if let onset = onsetFrame {
                let start    = onset * hopLength
                let end      = i * hopLength
                let duration = Double(end - start) / sampleRate
                if duration >= minCoughDuration && duration <= maxCoughDuration {
                    segments.append(Segment(start: start, end: end, peak: segmentPeak))
                }
                onsetFrame = nil
            }
        }
        // A sound still going on at the end of the buffer is handled in the next call.
        return segments
    }
    
    /// Sounds separated by a gap shorter than `gap` samples become one event.
    private func mergeClose(_ segments: [Segment], gap: Int) -> [Segment] {
        var merged = [Segment]()
        for segment in segments {
            if var last = merged.last, segment.start - last.end <= gap {
                last.end  = segment.end
                last.peak = max(last.peak, segment.peak)
                merged[merged.count - 1] = last
            } else {
                merged.append(segment)
            }
        }
        return merged
    }
    
    // MARK: - Helpers
    
    /// `length` samples ending at `end`, shifted to stay inside the buffer (always real audio).
    private func bounds(endingAt end: Int, length: Int) -> (start: Int, end: Int) {
        let stop = min(rollingBuffer.count, max(end, length))
        return (max(0, stop - length), stop)
    }
    
    /// Loudest smoothed frame RMS whose frame lies inside `[from, to)` samples.
    private func peak(of frames: [Float], samplesFrom from: Int, to: Int) -> Float {
        let first = max(0, from / hopLength)
        let last  = min(frames.count - 1, (to - frameLength) / hopLength)
        guard first <= last else { return 0 }
        return frames[first...last].max() ?? 0
    }
    
    // RMS per frame with vDSP (Accelerate)
    private func computeRMSFrames(_ samples: [Float]) -> [Float] {
        var frames: [Float] = []
        var i = 0
        while i + frameLength <= samples.count {
            var rms: Float = 0
            samples.withUnsafeBufferPointer { pointer in
                vDSP_rmsqv(pointer.baseAddress! + i, 1, &rms, vDSP_Length(frameLength))
            }
            frames.append(rms)
            i += hopLength
        }
        return frames
    }
    
    // Light smoothing: 3-frame moving average
    private func smoothRMS(_ frames: [Float], windowSize: Int) -> [Float] {
        guard frames.count >= windowSize else { return frames }
        var smoothed = [Float](repeating: 0, count: frames.count)
        for i in 0...(frames.count - windowSize) {
            vDSP_meanv(Array(frames[i..<i + windowSize]), 1, &smoothed[i], vDSP_Length(windowSize))
        }
        return smoothed
    }
    
    // MARK: - Reset
    // Call when a new session starts
    func reset() {
        rollingBuffer     = []
        bufferStartSample = 0
        bufferStartDate   = nil
        lastEmittedEnd    = .min
    }
}
