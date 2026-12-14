import Foundation
import Accelerate

class AEDService {
    
    // MARK: - Power Configuration (tunable)
    // Record/pause duration di-tune dari AudioRecorderService
    // AED sendiri hanya aktif saat ada suara (sudah difilter VAD)
    
    // Minimum durasi suara untuk dianggap batuk (detik)
    private let minCoughDuration : Double = 0.15
    // Maximum durasi suara untuk dianggap batuk (detik)
    private let maxCoughDuration : Double = 1.50
    // Padding sebelum & sesudah segmen batuk (detik)
    private let prePadding       : Double = 0.10
    private let postPadding      : Double = 0.20
    // RMS threshold untuk deteksi onset batuk
    // Lebih tinggi dari VAD threshold di AudioRecorderService
    // karena AED butuh lebih selektif
    private let aedThreshold     : Float  = 0.010
    private let sampleRate       : Double = 16000
    private let frameLength      : Int    = 512
    private let hopLength        : Int    = 256
    
    // Buffer akumulasi antar chunk
    private var rollingBuffer    : [Float] = []
    
    // Callback saat batuk terdeteksi
    // Mengembalikan samples segmen batuk + timestamp
    var onCoughDetected: (([Float], Date) -> Void)?
    
    // MARK: - Process Audio Chunk
    // Dipanggil dari AudioRecorderService tiap chunk yang lolos VAD
    func process(samples: [Float], timestamp: Date) {
        rollingBuffer.append(contentsOf: samples)
        
        // Kita butuh minimal 2 detik audio asli
        // agar event 2 detik tidak perlu diisi silence.
        let minimumBufferSamples = Int(sampleRate * 2.0)
        
        guard rollingBuffer.count >= minimumBufferSamples else {
            return
        }
        
        let segments = detectSegments(in: rollingBuffer)
        
        print(
            "🔍 AED: \(segments.count) segmen ditemukan"
        )
        
        for segment in segments {
            
            // Posisi akhir event:
            // sedikit setelah cough berhenti.
            let eventEnd = min(
                rollingBuffer.count,
                segment.end + Int(postPadding * sampleRate)
            )
            
            // Event SELALU 2 detik.
            let eventDurationSamples = Int(
                2.0 * sampleRate
            )
            
            let eventStart = max(
                0,
                eventEnd - eventDurationSamples
            )
            
            var eventSamples = Array(
                rollingBuffer[eventStart..<eventEnd]
            )
            
            // Safety:
            // kalau ternyata masih kurang dari 2 detik,
            // tambahkan silence di AWAL, bukan di tengah.
            if eventSamples.count < eventDurationSamples {
                
                let missing =
                eventDurationSamples - eventSamples.count
                
                eventSamples.insert(
                    contentsOf: [Float](
                        repeating: 0,
                        count: missing
                    ),
                    at: 0
                )
            }
            
            print(
                "🦠 AED event: \(eventSamples.count) samples"
            )
            
            print(
                "🦠 AED event duration: \(String(format: "%.2f", Double(eventSamples.count) / sampleRate))s"
            )
            
            onCoughDetected?(
                eventSamples,
                timestamp
            )
        }
        
        // Simpan cukup banyak history untuk mendukung
        // event 2 detik berikutnya.
        let keepSamples = Int(
            sampleRate * 2.5
        )
        
        if rollingBuffer.count > keepSamples {
            rollingBuffer = Array(
                rollingBuffer.suffix(keepSamples)
            )
        }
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
