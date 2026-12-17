import Foundation
import AVFoundation
import Combine

class AudioRecorderService: NSObject, ObservableObject {
    
    // MARK: - Configuration
    // No duty cycle: the mic must stay on anyway (background audio), and the VAD +
    // AED gates already keep the models idle during silence. A 10 s / 2.5 s cycle
    // made the app blind ~20% of the night.
    private let sampleRate      : Double       = 16000
    
    private let preRollDuration: TimeInterval = 1
    private let postRollDuration: TimeInterval = 1
    
    private let modelChunkDuration: TimeInterval = 2.0
    
    // MARK: - Properties
    private var audioEngine     = AVAudioEngine()
    private var recordingSession = AVAudioSession.sharedInstance()
    private var sessionStartTime: Date?
    
    // Continuous session timeline (16 kHz). Every sample has an absolute index, so a
    // cough confirmed seconds later can still be cut out exactly: [onset − 1 s, offset + 1 s].
    private let historySeconds     : Double  = 20
    private var history            : [Float] = []
    private var historyStartSample : Int     = 0      // absolute index of history[0]
    private var totalSamples       : Int     = 0      // absolute index of the next sample
    
    private struct PendingClip {
        let startSample  : Int
        let endSample    : Int
        let timestamp    : Date
        let coughSeconds : Double
    }
    private struct ReadyClip {
        let clip    : PendingClip
        let samples : [Float]
    }
    private var pendingClips = [PendingClip]()
    private let lock         = NSLock()               // audio thread vs main thread
    private let fileQueue    = DispatchQueue(label: "com.coughly.recordings", qos: .utility)
    
    // Consecutive 2 s chunks of the same timeline, sent to the AED
    private var modelChunkBuffer    : [Float] = []
    private var modelChunkStart     : Int     = 0
    private var modelChunkStartDate : Date    = Date()
    
    // Tambah property untuk expose actual format
    private(set) var actualFormat: AVAudioFormat?
    
    // Folder penyimpanan segmen batuk
    private let segmentsDir: URL = AudioStorage.segmentsDirectory
    
    @Published var isRecording  = false
    @Published var coughEvents  : [CoughEvent] = []
    
    /// Every consecutive 2 s chunk: (samples, absolute start index, wall-clock start time)
    var onAudioChunkReady: (([Float], Int, Date) -> Void)?
    /// (recording URL, cough timestamp, cough duration, recording length), in seconds
    var onCoughRecordingReady: ((URL, Date, Double, Double) -> Void)?
    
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
    
    
    // MARK: - Audio Session
    private func configureAudioSession() throws {
        try recordingSession.setCategory(
            .record,
            mode       : .measurement,
            options    : []
        )
        try recordingSession.setPreferredSampleRate(sampleRate)  // paksa 16kHz dari awal
        try recordingSession.setPreferredIOBufferDuration(0.02)  // 20ms buffer — balance antara latency & daya
        try recordingSession.setActive(true)
    }
    
    // MARK: - Start Session
    func startSession() throws {
        
        try configureAudioSession()
        
        sessionStartTime = Date()
        isRecording      = true
        
        // Reset the session timeline
        lock.lock()
        history.removeAll(keepingCapacity: true)
        historyStartSample = 0
        totalSamples       = 0
        pendingClips.removeAll()
        lock.unlock()
        modelChunkBuffer.removeAll(keepingCapacity: true)
        
        // Engine jalan terus selama sesi (wajib supaya iOS tidak
        // men-suspend app saat layar terkunci).
        addSessionObservers()
        do {
            try installTapAndStartEngine()
        } catch {
            removeSessionObservers()
            isRecording = false
            throw error
        }
        print("✅ Session dimulai: \(sessionStartTime!)")
        print("🎯 Model input chunk: \(modelChunkDuration)s")
        print("🎯 Target sample rate: \(sampleRate) Hz")
    }
    
    // MARK: - Start Audio Engine
    private func installTapAndStartEngine() throws {
        let inputNode   = audioEngine.inputNode
        inputNode.removeTap(onBus: 0)  // aman dipanggil ulang saat restart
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
            
            let now        = Date()
            let firstIndex = self.appendToHistory(samples)
            
            // ====================================================
            // MODEL CHUNKS: consecutive 2 s pieces of the timeline
            // ====================================================
            if self.modelChunkBuffer.isEmpty {
                self.modelChunkStart     = firstIndex
                self.modelChunkStartDate = now.addingTimeInterval(-Double(samples.count) / self.sampleRate)
            }
            self.modelChunkBuffer.append(contentsOf: samples)
            
            let target = Int(self.sampleRate * self.modelChunkDuration)
            while self.modelChunkBuffer.count >= target {
                let chunk      = Array(self.modelChunkBuffer.prefix(target))
                let chunkStart = self.modelChunkStart
                let chunkDate  = self.modelChunkStartDate
                self.modelChunkBuffer.removeFirst(target)
                self.modelChunkStart     += target
                self.modelChunkStartDate  = chunkDate.addingTimeInterval(self.modelChunkDuration)
                
                // Every chunk goes to the AED (no VAD gate): the AED needs an unbroken
                // timeline, and its own RMS threshold already ignores silence.
                DispatchQueue.main.async {
                    self.onAudioChunkReady?(chunk, chunkStart, chunkDate)
                }
            }
        }
        
        if !audioEngine.isRunning {
            audioEngine.prepare()
            try audioEngine.start()
        }
    }
    
    private func restartEngineIfNeeded(reason: String) {
        guard isRecording else { return }
        do {
            try recordingSession.setActive(true)
            try installTapAndStartEngine()
            print("🔁 Audio engine restarted (\(reason))")
        } catch {
            print("❌ Gagal restart audio engine (\(reason)): \(error)")
        }
    }
    
    // MARK: - Interruptions & Route Changes
    // Telepon masuk, alarm, Siri, atau headphone dicabut bisa menghentikan
    // engine. Untuk sleep tracking, rekaman selalu dicoba dilanjutkan.
    private func addSessionObservers() {
        let center = NotificationCenter.default
        center.addObserver(
            self,
            selector: #selector(handleInterruption(_:)),
            name    : AVAudioSession.interruptionNotification,
            object  : recordingSession
        )
        center.addObserver(
            self,
            selector: #selector(handleEngineConfigurationChange(_:)),
            name    : .AVAudioEngineConfigurationChange,
            object  : nil
        )
        center.addObserver(
            self,
            selector: #selector(handleMediaServicesReset(_:)),
            name    : AVAudioSession.mediaServicesWereResetNotification,
            object  : recordingSession
        )
    }
    
    private func removeSessionObservers() {
        NotificationCenter.default.removeObserver(self)
    }
    
    @objc nonisolated private func handleInterruption(_ notification: Notification) {
        guard let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type    = AVAudioSession.InterruptionType(rawValue: rawType)
        else { return }
        
        DispatchQueue.main.async {
            switch type {
            case .began:
                print("⏸️ Audio interrupted (telepon / alarm / Siri)")
            case .ended:
                // Sengaja tidak cek .shouldResume: sesi tidur harus lanjut.
                self.restartEngineIfNeeded(reason: "interruption ended")
            @unknown default:
                break
            }
        }
    }
    
    @objc nonisolated private func handleEngineConfigurationChange(_ notification: Notification) {
        DispatchQueue.main.async {
            self.restartEngineIfNeeded(reason: "configuration change")
        }
    }
    
    @objc nonisolated private func handleMediaServicesReset(_ notification: Notification) {
        DispatchQueue.main.async {
            guard self.isRecording else { return }
            // Semua objek audio lama sudah tidak valid → buat ulang.
            self.audioEngine = AVAudioEngine()
            do {
                try self.configureAudioSession()
                try self.installTapAndStartEngine()
                print("🔁 Audio stack dibuat ulang (media services reset)")
            } catch {
                print("❌ Gagal pulih dari media services reset: \(error)")
            }
        }
    }
    
    // MARK: - Stop Session
    func stopSession() -> NightSummary {
        removeSessionObservers()
        audioEngine.inputNode.removeTap(onBus: 0)
        audioEngine.stop()
        
        try? recordingSession.setActive(false)
        isRecording = false
        
        modelChunkBuffer.removeAll(keepingCapacity: true)
        
        // Save coughs still waiting for their post-roll with the audio we have
        lock.lock()
        let remaining = takeReadyClips(final: true)
        history.removeAll(keepingCapacity: true)
        lock.unlock()
        remaining.forEach(save)
        
        print("🛑 Session selesai. Total batuk: \(coughEvents.count)")
        return NightSummary(date: sessionStartTime ?? Date(), coughEvents: coughEvents)
    }
    
    // MARK: - Cough Recording
    /// Save `[onset − 1 s, offset + 1 s]` of the timeline as soon as that audio exists.
    /// Several coughs can wait at the same time; none is dropped for being "busy".
    func requestRecording(for candidate: CoughCandidate) {
        lock.lock()
        pendingClips.append(PendingClip(
            startSample  : candidate.startSample,
            endSample    : candidate.endSample,
            timestamp    : candidate.timestamp,
            coughSeconds : candidate.durationSeconds
        ))
        let ready = takeReadyClips(final: false)
        lock.unlock()
        ready.forEach(save)
    }
    
    // MARK: - Session Timeline
    /// Called on the audio thread. Returns the absolute index of the first new sample.
    private func appendToHistory(_ samples: [Float]) -> Int {
        lock.lock()
        let firstIndex = totalSamples
        history.append(contentsOf: samples)
        totalSamples += samples.count
        
        let maxSamples = Int(historySeconds * sampleRate)
        if history.count > maxSamples {
            let drop = history.count - maxSamples
            history.removeFirst(drop)
            historyStartSample += drop
        }
        let ready = takeReadyClips(final: false)
        lock.unlock()
        
        ready.forEach(save)
        return firstIndex
    }
    
    /// Clips whose audio is complete (or everything left, when `final`). Call with `lock` held.
    private func takeReadyClips(final: Bool) -> [ReadyClip] {
        let preRoll  = Int(preRollDuration * sampleRate)
        let postRoll = Int(postRollDuration * sampleRate)
        var ready    = [ReadyClip]()
        
        pendingClips.removeAll { clip in
            let wantedEnd = clip.endSample + postRoll
            guard final || wantedEnd <= totalSamples else { return false }
            
            let from = max(historyStartSample, clip.startSample - preRoll)
            let to   = min(totalSamples, wantedEnd)
            guard from < to else {
                print("⚠️ Cough audio already left the \(Int(historySeconds)) s history, clip dropped")
                return true
            }
            ready.append(ReadyClip(
                clip    : clip,
                samples : Array(history[(from - historyStartSample)..<(to - historyStartSample)])
            ))
            return true
        }
        return ready
    }
    
    private func save(_ ready: ReadyClip) {
        fileQueue.async { [weak self] in
            guard let self else { return }
            let url = self.saveSegment(ready.samples, timestamp: ready.clip.timestamp)
            let recordingSeconds = Double(ready.samples.count) / self.sampleRate
            print("✅ Cough clip saved: \(url.lastPathComponent), \(String(format: "%.2f", recordingSeconds)) s")
            DispatchQueue.main.async {
                self.onCoughRecordingReady?(url, ready.clip.timestamp, ready.clip.coughSeconds, recordingSeconds)
            }
        }
    }
    
    
    // MARK: - Save Segment
    // Dipanggil oleh AEDService saat konfirmasi batuk
    func saveSegment(_ samples: [Float], timestamp: Date) -> URL {
        let fileName = "cough_\(Int((timestamp.timeIntervalSince1970 * 1_000).rounded())).wav"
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

