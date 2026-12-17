import Foundation
import Accelerate

class AEDService {
    
    // MARK: - Configuration (tunable)
    // Durasi suara yang masuk akal untuk satu batuk (detik)
    private let minCoughDuration : Double = 0.15
    // Kept at 1.5 s. Raising it to 3 s (to catch the 1.8% of continuous coughs > 1.5 s,
    // see 06.6) let speech phrases through and caused more false detections on device.
    private let maxCoughDuration : Double = 1.50
    // Sedikit audio setelah batuk berhenti
    private let postPadding      : Double = 0.20
    // RMS threshold untuk onset batuk (lebih selektif dari VAD di recorder)
    private let aedThreshold     : Float  = 0.010
    private let sampleRate       : Double = 16000
    private let frameLength      : Int    = 512
    private let hopLength        : Int    = 256
    
    // Classifier input (CoughClassifier window = 2 s), centred on the cough
    private let eventSeconds          : Double = 2.0
    // Jendela untuk detector (CoughDetection window = 4 s).
    // WAJIB audio asli penuh: zero-padding menurunkan specificity detector
    // (lihat ml/notebooks/05-evaluation/01_baseline_createml.ipynb).
    private let detectorWindowSeconds : Double = 4.0
    
    // Continuous audio (no gaps) + where it sits on the session timeline
    private var rollingBuffer     : [Float] = []
    private var bufferStartSample : Int     = 0     // absolute index of rollingBuffer[0]
    private var bufferStartDate   : Date?           // wall-clock time of rollingBuffer[0]
    
    var onCoughDetected: ((CoughCandidate) -> Void)?
    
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
        
        // Tunggu sampai ada 4 detik audio asli, supaya jendela detector
        // tidak pernah perlu ditambal nol.
        guard rollingBuffer.count >= windowSamples, let startOfBuffer = bufferStartDate else { return }
        
        // Hanya segmen yang berakhir di audio BARU yang diproses.
        // Segmen di history sudah diproses di panggilan sebelumnya,
        // jadi batuk yang sama tidak dikirim dua kali.
        let newAudioStart = rollingBuffer.count - samples.count
        let segments = detectSegments(in: rollingBuffer).filter { $0.end > newAudioStart }
        
        print("🔍 AED: \(segments.count) segmen baru")
        
        for segment in segments {
            let detectorEnd = segment.end + Int(postPadding * sampleRate)
            let centre      = (segment.start + segment.end) / 2
            onCoughDetected?(CoughCandidate(
                timestamp        : startOfBuffer.addingTimeInterval(Double(segment.start) / sampleRate),
                startSample      : bufferStartSample + segment.start,
                endSample        : bufferStartSample + segment.end,
                detectorWindow   : window(endingAt: detectorEnd, length: windowSamples),
                classifierWindow : window(endingAt: centre + eventSamples / 2, length: eventSamples)
            ))
        }
        
        // Simpan history secukupnya untuk jendela detector berikutnya
        let keepSamples = windowSamples + Int(sampleRate * 0.5)
        if rollingBuffer.count > keepSamples {
            let drop = rollingBuffer.count - keepSamples
            rollingBuffer.removeFirst(drop)
            bufferStartSample += drop
            bufferStartDate    = startOfBuffer.addingTimeInterval(Double(drop) / sampleRate)
        }
    }
    
    /// `length` samples ending at `end`, shifted to stay inside the buffer:
    /// always real audio, never zero-padded.
    private func window(endingAt end: Int, length: Int) -> [Float] {
        let stop  = min(rollingBuffer.count, max(end, length))
        let start = max(0, stop - length)
        return Array(rollingBuffer[start..<stop])
    }
    
    // MARK: - Segment Detection
    private func detectSegments(in samples: [Float]) -> [(start: Int, end: Int)] {
        // Hitung RMS per frame — pakai vDSP untuk efisiensi CPU
        let rmsFrames = computeRMSFrames(samples)
        
        // Smoothing ringan — rata-rata 3 frame
        // Mengurangi false positive dari suara pendek (dengkuran, dsb)
        let smoothed = smoothRMS(rmsFrames, windowSize: 3)
        
        // Deteksi onset & offset berdasarkan threshold
        var segments : [(start: Int, end: Int)] = []
        var onsetFrame: Int? = nil
        
        for (i, rms) in smoothed.enumerated() {
            if rms >= aedThreshold && onsetFrame == nil {
                onsetFrame = i  // onset: mulai ada suara
            } else if rms < aedThreshold, let onset = onsetFrame {
                // Offset: suara berhenti
                let startSample   = onset * hopLength
                let endSample     = i * hopLength
                let durationSec   = Double(endSample - startSample) / sampleRate
                
                // Filter berdasarkan durasi — batuk tidak terlalu pendek atau panjang
                if durationSec >= minCoughDuration && durationSec <= maxCoughDuration {
                    segments.append((start: startSample, end: endSample))
                }
                onsetFrame = nil
            }
        }
        
        return segments
    }
    
    // MARK: - Helpers
    
    // Hitung RMS per frame pakai vDSP — jauh lebih efisien dari loop manual
    // vDSP adalah Apple's DSP library, dioptimasi untuk Apple Silicon
    private func computeRMSFrames(_ samples: [Float]) -> [Float] {
        var frames: [Float] = []
        var i = 0
        
        while i + frameLength <= samples.count {
            let frame = Array(samples[i..<i + frameLength])
            var rms   : Float = 0
            // vDSP_rmsqv — hitung RMS dalam satu instruksi SIMD
            // jauh lebih hemat CPU dari manual reduce
            vDSP_rmsqv(frame, 1, &rms, vDSP_Length(frameLength))
            frames.append(rms)
            i += hopLength
        }
        
        return frames
    }
    
    // Smoothing sederhana — rata-rata sliding window
    private func smoothRMS(_ frames: [Float], windowSize: Int) -> [Float] {
        guard frames.count >= windowSize else { return frames }
        var smoothed = [Float](repeating: 0, count: frames.count)
        // vDSP_meanv untuk tiap window — lebih efisien dari manual loop
        for i in 0...(frames.count - windowSize) {
            vDSP_meanv(Array(frames[i..<i + windowSize]), 1, &smoothed[i], vDSP_Length(windowSize))
        }
        return smoothed
    }
    
    // MARK: - Reset
    // Panggil saat session baru dimulai
    func reset() {
        rollingBuffer = []
    }
}
