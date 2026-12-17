import Foundation
import Accelerate

class AEDService {
    
    // MARK: - Configuration (tunable)
    // Durasi suara yang masuk akal untuk satu batuk (detik)
    private let minCoughDuration : Double = 0.15
    // 06.6: continuous coughs > 1.5 s exist (1.8% of COUGHVID clips) and were dropped here.
    // Keep up to 3 s; the detector still decides whether it is a cough.
    private let maxCoughDuration : Double = 3.00
    // Sedikit audio setelah batuk berhenti
    private let postPadding      : Double = 0.20
    // RMS threshold untuk onset batuk (lebih selektif dari VAD di recorder)
    private let aedThreshold     : Float  = 0.010
    private let sampleRate       : Double = 16000
    private let frameLength      : Int    = 512
    private let hopLength        : Int    = 256
    
    // Event untuk recording & classifier (CoughClassifier window = 2 s)
    private let eventSeconds          : Double = 2.0
    // Jendela untuk detector (CoughDetection window = 4 s).
    // WAJIB audio asli penuh: zero-padding menurunkan specificity detector
    // (lihat ml/notebooks/05-evaluation/01_baseline_createml.ipynb).
    private let detectorWindowSeconds : Double = 4.0
    
    // Buffer akumulasi antar chunk
    private var rollingBuffer: [Float] = []
    
    /// (event 2 s untuk recorder & classifier, jendela 4 s untuk detector, timestamp)
    var onCoughDetected: (([Float], [Float], Date) -> Void)?
    
    // MARK: - Process Audio Chunk
    // Dipanggil dari AudioRecorderService tiap chunk yang lolos VAD
    func process(samples: [Float], timestamp: Date) {
        rollingBuffer.append(contentsOf: samples)
        
        let windowSamples = Int(sampleRate * detectorWindowSeconds)
        let eventSamples  = Int(sampleRate * eventSeconds)
        
        // Tunggu sampai ada 4 detik audio asli, supaya jendela detector
        // tidak pernah perlu ditambal nol.
        guard rollingBuffer.count >= windowSamples else { return }
        
        // Hanya segmen yang berakhir di audio BARU yang diproses.
        // Segmen di history sudah diproses di panggilan sebelumnya,
        // jadi batuk yang sama tidak dikirim dua kali.
        let newAudioStart = rollingBuffer.count - samples.count
        let segments = detectSegments(in: rollingBuffer).filter { $0.end > newAudioStart }
        
        print("🔍 AED: \(segments.count) segmen baru")
        
        for segment in segments {
            let eventEnd = min(
                rollingBuffer.count,
                segment.end + Int(postPadding * sampleRate)
            )
            let event          = window(endingAt: eventEnd, length: eventSamples)
            let detectorWindow = window(endingAt: eventEnd, length: windowSamples)
            
            onCoughDetected?(event, detectorWindow, timestamp)
        }
        
        // Simpan history secukupnya untuk jendela detector berikutnya
        let keepSamples = windowSamples + Int(sampleRate * 0.5)
        if rollingBuffer.count > keepSamples {
            rollingBuffer.removeFirst(rollingBuffer.count - keepSamples)
        }
    }
    
    /// Ambil `length` sampel yang berakhir di `end`.
    /// Kalau terlalu dekat awal buffer, jendela digeser ke kanan:
    /// tetap audio asli, tanpa nol.
    private func window(endingAt end: Int, length: Int) -> [Float] {
        let start = max(0, end - length)
        let stop  = min(rollingBuffer.count, start + length)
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
