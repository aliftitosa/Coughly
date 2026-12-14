import Foundation
import AVFoundation
import Combine

class AudioRecorderService: NSObject, ObservableObject {
    
    // MARK: - Power Configuration
    // Duty cycle: record 10 detik, pause 2.5 detik
    // Trade-off: hemat daya vs continuous recording
    private let recordDuration  : TimeInterval = 10.0
    private let pauseDuration   : TimeInterval = 2.5
    private let sampleRate      : Double       = 16000
    
    // VAD threshold — kalau RMS di bawah ini, langsung skip (senyap)
    // Nilai 0.01 = sangat pelan, naikkan kalau terlalu sensitif
    private let vadThreshold    : Float        = 0.0015
    
    private let preRollDuration: TimeInterval = 1
    private let postRollDuration: TimeInterval = 1
    
    private let modelChunkDuration: TimeInterval = 2.0
    
    // MARK: - Properties
    private var audioEngine     = AVAudioEngine()
    private var recordingSession = AVAudioSession.sharedInstance()
    private var dutyCycleTimer  : Timer?
    private var sessionStartTime: Date?
    private var isPaused        = false
    
    private var audioHistory: [Float] = []
    private var pendingCoughSamples: [Float]?
    private var pendingCoughTimestamp: Date?
    private var pendingPostRollSamples: Int = 0
    
    private var modelChunkBuffer: [Float] = []
    
    // Tambah property untuk expose actual format
    private(set) var actualFormat: AVAudioFormat?
    
    // Folder penyimpanan segmen batuk
    private let segmentsDir: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir  = docs.appendingPathComponent("cough_segments")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    
    @Published var isRecording  = false
    @Published var coughEvents  : [CoughEvent] = []
    
    // Callback ke AEDService — hanya dipanggil kalau VAD detect ada suara
    var onAudioChunkReady: (([Float], Date) -> Void)?
    var onCoughRecordingReady: ((URL, Date, Double) -> Void)?
    
    // MARK: - Permission
    func requestPermission(completion: @escaping (Bool) -> Void) {
        if #available(iOS 17.0, *) {
            AVAudioApplication.requestRecordPermission { granted in
                DispatchQueue.main.async { completion(granted) }
            }
        } else {
            // Fallback untuk iOS 16 ke bawah
            recordingSession.requestRecordPermission { granted in
                DispatchQueue.main.async { completion(granted) }
            }
        }
    }
    
    // MARK: - Resample to 16KHz
    // Tambah function resample sebelum kirim ke AEDService
    
    private func resampleTo16k(_ buffer: AVAudioPCMBuffer) -> [Float]? {
        guard let targetFormat = AVAudioFormat(
            commonFormat : .pcmFormatFloat32,
            sampleRate   : sampleRate,
            channels     : 1,
            interleaved  : false
        ) else { return nil }
        
        // Kalau sudah 16kHz, langsung extract
        if buffer.format.sampleRate == sampleRate {
            return extractSamples(from: buffer)
        }
        
        guard let converter = AVAudioConverter(from: buffer.format, to: targetFormat) else {
            print("❌ Gagal buat converter")
            return nil
        }
        
        let ratio            = sampleRate / buffer.format.sampleRate
        let targetFrameCount = AVAudioFrameCount(ceil(Double(buffer.frameLength) * ratio))
        
        guard let outputBuffer = AVAudioPCMBuffer(
            pcmFormat     : targetFormat,
            frameCapacity : targetFrameCount
        ) else { return nil }
        
        var error: NSError?
        
        let inputBlock: AVAudioConverterInputBlock = { _, outStatus in
            outStatus.pointee = .haveData
            return buffer
        }
        
        converter.convert(to: outputBuffer, error: &error, withInputFrom: inputBlock)
        
        if let error {
            print("❌ Resample error: \(error)")
            return nil
        }
        
        return extractSamples(from: outputBuffer)
    }
    
    
    // MARK: - Start Session
    func startSession() throws {
        
        try recordingSession.setCategory(
            .record,
            mode       : .measurement,
            options    : []
        )
        try recordingSession.setPreferredSampleRate(sampleRate)  // paksa 16kHz dari awal
        try recordingSession.setPreferredIOBufferDuration(0.02)  // 20ms buffer — balance antara latency & daya
        try recordingSession.setActive(true)
        
        sessionStartTime = Date()
        isRecording      = true
        
        // Reset buffer cough recording
        audioHistory.removeAll(keepingCapacity: true)
        pendingCoughSamples = nil
        pendingCoughTimestamp = nil
        pendingPostRollSamples = 0
        
        // Mulai duty cycle
        startRecordingCycle()
        print("✅ Session dimulai: \(sessionStartTime!)")
        print("🎯 Model input chunk: \(modelChunkDuration)s")
        print("🎯 Target sample rate: \(sampleRate) Hz")
    }
    
    // MARK: - Duty Cycle
    private func startRecordingCycle() {
        guard isRecording else { return }
        
        // Fase record
        try? startAudioEngine()
        
        // Setelah recordDuration, masuk fase pause
        dutyCycleTimer = Timer.scheduledTimer(
            withTimeInterval: recordDuration,
            repeats         : false
        ) { [weak self] _ in
            guard let self else { return }
            self.pauseAudioEngine()
            
            // Setelah pauseDuration, record lagi
            self.dutyCycleTimer = Timer.scheduledTimer(
                withTimeInterval: self.pauseDuration,
                repeats         : false
            ) { [weak self] _ in
                self?.startRecordingCycle()  // rekursif → cycle terus
            }
        }
    }
    
    // MARK: - Start Audio Engine
    private func startAudioEngine() throws {
        let inputNode   = audioEngine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        //        let bufferSize  = AVAudioFrameCount(sampleRate)  // 1 detik per chunk
        actualFormat    = inputFormat
        
        print("📱 Device format: \(inputFormat.sampleRate)Hz, channels: \(inputFormat.channelCount)")
        
        let inputBufferSize = AVAudioFrameCount(
            max(1024, Int(inputFormat.sampleRate * 0.1))
        )
        
        inputNode.installTap(
            onBus      : 0,
            bufferSize : inputBufferSize,
            format     : inputFormat
        ) { [weak self] buffer, time in
            guard let self else { return }
            
            // ✅ Resample dulu ke 16kHz sebelum VAD
            guard let samples = self.resampleTo16k(buffer) else { return }
            
            self.audioHistory.append(contentsOf: samples)
            self.processAudioForPostRoll(samples)
            
            let maxHistorySamples = Int((self.preRollDuration + 2.0) * self.sampleRate)
            
            if self.audioHistory.count > maxHistorySamples {
                self.audioHistory.removeFirst(
                    self.audioHistory.count - maxHistorySamples
                )
            }
            
            // ====================================================
            // MODEL CHUNK BUFFER
            // ====================================================
            
            self.modelChunkBuffer.append(
                contentsOf: samples
            )
            
            let targetSamples = Int(
                self.sampleRate * self.modelChunkDuration
            )
            
            // Belum mencapai 2 detik
            guard self.modelChunkBuffer.count >= targetSamples else {
                return
            }
            
            // Ambil TEPAT 2 detik.
            let modelSamples = Array(
                self.modelChunkBuffer.prefix(targetSamples)
            )
            
            // Hapus 2 detik yang sudah dikirim.
            self.modelChunkBuffer.removeFirst(targetSamples)
            
            let rms = self.computeRMS(modelSamples)
            
            print("🎙️ Model chunk: \(String(format: "%.2f", Double(modelSamples.count) / self.sampleRate))s"
            )
            print("🎙️ RMS: \(String(format: "%.6f", rms)), threshold: \(self.vadThreshold)"
            )
            
            guard rms >= self.vadThreshold else { return }
            
            let chunkTime = Date()
            DispatchQueue.main.async {
                self.onAudioChunkReady?(modelSamples, chunkTime)
            }
        }
        
        if !audioEngine.isRunning {
            try audioEngine.start()
        }
        isPaused = false
    }
    
    private func pauseAudioEngine() {
        audioEngine.inputNode.removeTap(onBus: 0)
        audioEngine.pause()
        modelChunkBuffer.removeAll(keepingCapacity: true)
        isPaused = true
    }
    
    // MARK: - Stop Session
    func stopSession() -> NightSummary {
        dutyCycleTimer?.invalidate()
        dutyCycleTimer = nil
        audioEngine.inputNode.removeTap(onBus: 0)
        audioEngine.stop()
        
        try? recordingSession.setActive(false)
        isRecording = false
        
        modelChunkBuffer.removeAll(keepingCapacity: true)
        
        // Bersihkan pending cough recording
        pendingCoughSamples = nil
        pendingCoughTimestamp = nil
        pendingPostRollSamples = 0
        
        audioHistory.removeAll(keepingCapacity: true)
        
        print("🛑 Session selesai. Total batuk: \(coughEvents.count)")
        return NightSummary(date: sessionStartTime ?? Date(), coughEvents: coughEvents)
    }
    
    // MARK: - Start Cough Recording
    func startCoughRecording(samples: [Float], timestamp: Date) {
        
        if pendingCoughSamples != nil {
            print("⏭️ Cough detection diabaikan — recording sebelumnya masih berlangsung")
            return
        }
        
        let preRollSamples = Int(
            preRollDuration * sampleRate
        )
        
        let preRoll: [Float]
        let historyBeforeCough: [Float]
        
        
        if audioHistory.count >= samples.count {
            historyBeforeCough = Array(
                audioHistory.dropLast(samples.count)
            )
        } else {
            historyBeforeCough = audioHistory
        }
        
        
        if historyBeforeCough.count >= preRollSamples {
            preRoll = Array(
                historyBeforeCough.suffix(preRollSamples)
            )
        } else {
            preRoll = historyBeforeCough
        }
        
        pendingCoughSamples = preRoll + samples
        pendingCoughTimestamp = timestamp
        
        pendingPostRollSamples = Int(
            postRollDuration * sampleRate
        )
        
        print("🎙️ Cough recording started")
        print(
            "   Pre-roll: \(String(format: "%.2f", Double(preRoll.count) / sampleRate))s"
        )
        print(
            "   Cough samples: \(String(format: "%.2f", Double(samples.count) / sampleRate))s"
        )
        print(
            "   Waiting post-roll: \(String(format: "%.2f", postRollDuration))s"
        )
    }
    
    // MARK: - Process Audio Post-Roll
    
    private func processAudioForPostRoll(_ samples: [Float]) {
        
        guard pendingCoughSamples != nil,
              pendingCoughTimestamp != nil else {
            return
        }
        
        let remaining = pendingPostRollSamples
        
        if samples.count <= remaining {
            
            pendingCoughSamples?.append(contentsOf: samples)
            pendingPostRollSamples -= samples.count
            
        } else {
            
            let postRollPart = Array(
                samples.prefix(remaining)
            )
            
            pendingCoughSamples?.append(contentsOf: postRollPart)
            pendingPostRollSamples = 0
        }
        
        // Post-roll 1.5 detik sudah lengkap
        guard pendingPostRollSamples <= 0 else {
            return
        }
        
        guard let finalSamples = pendingCoughSamples,
              let timestamp = pendingCoughTimestamp else {
            return
        }
        
        // Bersihkan pending state
        pendingCoughSamples = nil
        pendingCoughTimestamp = nil
        pendingPostRollSamples = 0
        
        // Simpan recording final
        let url = saveSegment(
            finalSamples,
            timestamp: timestamp
        )
        
        let duration =
        Double(finalSamples.count) / sampleRate
        
        print("✅ Final cough recording saved")
        print("   Duration: \(String(format: "%.2f", duration))s")
        print("   File: \(url.lastPathComponent)")
        
        DispatchQueue.main.async {
            self.onCoughRecordingReady?(url, timestamp, duration)
        }
    }
    
    
    // MARK: - Save Segment
    // Dipanggil oleh AEDService saat konfirmasi batuk
    func saveSegment(_ samples: [Float], timestamp: Date) -> URL {
        let fileName = "cough_\(Int(timestamp.timeIntervalSince1970)).wav"
        let fileURL  = segmentsDir.appendingPathComponent(fileName)
        
        let format   = AVAudioFormat(
            commonFormat : .pcmFormatFloat32,
            sampleRate   : sampleRate,
            channels     : 1,
            interleaved  : false
        )!
        
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat     : format,
            frameCapacity : AVAudioFrameCount(samples.count)
        ) else { return fileURL }
        
        buffer.frameLength = AVAudioFrameCount(samples.count)
        
        samples.withUnsafeBufferPointer {
            guard let baseAddress = $0.baseAddress else {
                return
            }
            
            buffer.floatChannelData![0].update(from: baseAddress, count: samples.count)
        }
        do {
            let file = try AVAudioFile(
                forWriting: fileURL,
                settings: format.settings
            )
            
            try file.write(from: buffer)
            
        } catch {
            print(
                "❌ Gagal menyimpan WAV: \(error)"
            )
        }
        
        return fileURL
    }
    //        try? AVAudioFile(forWriting: fileURL, settings: format.settings).write(from: buffer)
    //        return fileURL
    //    }
    
    // MARK: - Helpers
    
    // Ekstrak samples dari buffer — ambil channel 0 saja (mono)
    private func extractSamples(from buffer: AVAudioPCMBuffer) -> [Float] {
        guard let channelData = buffer.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: channelData, count: Int(buffer.frameLength)))
    }
    
    // Hitung RMS energy — operasi sangat ringan, O(n) sederhana
    private func computeRMS(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let sumOfSquares = samples.reduce(0) { $0 + $1 * $1 }
        return sqrt(sumOfSquares / Float(samples.count))
    }
}

