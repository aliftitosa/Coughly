import SwiftUI
import AVFoundation

struct CoughListView: View {
    
    let events         : [CoughEvent]
    @State private var playingID   : UUID?          = nil
    @State private var audioPlayer : AVAudioPlayer? = nil
    @State private var selectedDate: Date           = Date()
    @EnvironmentObject var coughStore: CoughStore
    
    private var filteredEvents: [CoughEvent] {
        let calendar = Calendar.current
        return events.filter { calendar.isDate($0.timestamp, inSameDayAs: selectedDate) }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            
            // ── Week Calendar ─────────────────────────────────
            WeekCalendarView(selectedDate: $selectedDate,
                             markedDates: coughStore.datesWithEvents)
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            
            Divider()
            
            // ── Date Label ────────────────────────────────────
            Text(selectedDate.formatted(.dateTime.weekday(.wide).day().month(.wide).year()))
                .font(.subheadline.bold())
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            
            // ── List ──────────────────────────────────────────
            ScrollView {
                LazyVStack(spacing: 12) {
                    if filteredEvents.isEmpty {
                        Text("Tidak ada rekaman batuk hari ini")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.top, 40)
                    } else {
                        ForEach(filteredEvents) { event in
                            CoughEventRow(
                                event     : event,
                                isPlaying : playingID == event.id,
                                onPlay    : { handlePlay(event: event) }
                            )
                            .padding(.horizontal, 16)
                        }
                    }
                }
                .padding(.bottom, playingID != nil ? 100 : 24)
            }
        }
        
        // ── Bottom Player Bar ──────────────────────────────────
        .overlay(alignment: .bottom) {
            if let playing = events.first(where: { $0.id == playingID }) {
                BottomPlayerBar(event: playing, onStop: {
                    audioPlayer?.stop()
                    playingID = nil
                })
            }
        }
        .navigationTitle("Recordings")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            audioPlayer?.stop()
            playingID = nil
        }
    }
    
    // MARK: - Audio Player
    private func handlePlay(event: CoughEvent) {
        if playingID == event.id {
            audioPlayer?.stop()
            playingID = nil
            return
        }
        
        audioPlayer?.stop()
        
        do {
            let audioSession = AVAudioSession.sharedInstance()
            
            try audioSession.setCategory(
                .playback,
                mode: .default,
                options: [.mixWithOthers]
            )
            
            try audioSession.setActive(true)
            
            let player = try AVAudioPlayer(contentsOf: event.audioFileURL)
            player.volume = 1.0
            player.prepareToPlay()
            
            guard player.play() else {
                print("❌ AudioPlayer gagal mulai playback")
                return
            }
            
            audioPlayer = player
            playingID = event.id
            
            print("▶️ Playing: \(event.audioFileURL.lastPathComponent)")
            print("   Duration: \(player.duration)s")
            
            DispatchQueue.main.asyncAfter(
                deadline: .now() + player.duration
            ) {
                if playingID == event.id {
                    playingID = nil
                }
            }
            
        } catch {
            print("❌ Gagal play: \(error)")
            playingID = nil
        }
    }
}


// MARK: - Week Calendar
struct WeekCalendarView: View {

    @Binding var selectedDate: Date
    let markedDates: Set<DateComponents>

    @State private var weekOffset: Int = 0
    private let calendar = Calendar.current

    private var weekDates: [Date] {
        let today          = Date()
        let weekday        = calendar.component(.weekday, from: today)
        let daysFromMonday = (weekday - 2 + 7) % 7
        guard let monday = calendar.date(
            byAdding: .day,
            value: -daysFromMonday + (weekOffset * 7),
            to: today
        ) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
    }

    private var monthYearLabel: String {
        guard weekDates.count >= 4 else { return "" }
        // Gunakan hari tengah (Kamis) agar label bulan tidak jumping saat minggu cross-month
        return weekDates[3].formatted(.dateTime.month(.wide).year())
    }

    var body: some View {
        VStack(spacing: 8) {

            // ── Month / Year Header ───────────────────────────
            HStack {

                // Tombol minggu sebelumnya
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { weekOffset -= 1 }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.bold())
                        .padding(8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                // Tap → kembali ke minggu ini + pilih hari ini
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        weekOffset   = 0
                        selectedDate = Date()
                    }
                } label: {
                    Text(monthYearLabel)
                        .font(.subheadline.bold())
                        .animation(.none, value: monthYearLabel)
                }
                .buttonStyle(.plain)

                Spacer()

                // Tombol minggu selanjutnya (disabled jika sudah di minggu ini)
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { weekOffset += 1 }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.bold())
                        .padding(8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(weekOffset >= 0)
                .opacity(weekOffset >= 0 ? 0.25 : 1.0)
            }
            .padding(.horizontal, 4)

            // ── Day Cells ─────────────────────────────────────
            HStack(spacing: 0) {
                ForEach(weekDates, id: \.self) { date in
                    let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
                    let isToday    = calendar.isDateInToday(date)
                    let isFuture   = date > Date()
                    let dateComponents = calendar.dateComponents(
                        [.year, .month, .day],
                        from: date
                    )
                    let hasData = markedDates.contains(dateComponents)
                    let dayNumber  = calendar.component(.day, from: date)
                    let dayLetter  = date.formatted(.dateTime.weekday(.narrow))

                    Button {
                        guard !isFuture else { return }
                        selectedDate = date
                    } label: {
                        VStack(spacing: 6) {
                            Text(dayLetter)
                                .font(.caption2)
                                .foregroundStyle(isFuture ? Color.secondary.opacity(0.3) : .secondary)

                            ZStack {
                                // Background lingkaran selected
                                Circle()
                                    .fill(isSelected ? Color.blue : Color.clear)
                                    .frame(width: 32, height: 32)

                                // Ring hari ini (jika belum dipilih)
                                if isToday && !isSelected {
                                    Circle()
                                        .strokeBorder(Color.blue.opacity(0.5), lineWidth: 1.5)
                                        .frame(width: 32, height: 32)
                                }

                                Text("\(dayNumber)")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(
                                        isSelected ? Color.white :
                                        isFuture   ? Color.secondary.opacity(0.3) : Color.primary
                                    )
                            }
                            .overlay(alignment: .bottom) {
                                if hasData && !isSelected {
                                    Circle()
                                        .fill(Color.blue)
                                        .frame(width: 5, height: 5)
                                        .offset(y: 7)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }
            // ── Swipe Gesture ─────────────────────────────────
            .gesture(
                DragGesture(minimumDistance: 40, coordinateSpace: .local)
                    .onEnded { value in
                        let isHorizontal = abs(value.translation.width) > abs(value.translation.height)
                        guard isHorizontal else { return }

                        withAnimation(.easeInOut(duration: 0.2)) {
                            if value.translation.width < 0 && weekOffset < 0 {
                                // Swipe kiri → minggu berikutnya (tidak boleh melewati minggu ini)
                                weekOffset += 1
                            } else if value.translation.width > 0 {
                                // Swipe kanan → minggu sebelumnya
                                weekOffset -= 1
                            }
                        }
                    }
            )
        }
    }
}

// MARK: - Cough Event Row
struct CoughEventRow: View {
    
    let event     : CoughEvent
    let isPlaying : Bool
    let onPlay    : () -> Void
    
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                
                // ── Play Button ───────────────────────────────
                Button(action: onPlay) {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(isPlaying ? .orange : .primary)
                }
                .buttonStyle(.plain)
                
                // ── Info ──────────────────────────────────────
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if event.label == .symptomatic {
                            Image(systemName: "cross.case.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                        Text(event.label == .symptomatic ? "Symptomatic Cough" : event.label == .unclassified ? "Cough" : "Normal Cough")
                            .font(.subheadline.bold())
                            .foregroundStyle(event.label == .symptomatic ? .red : .primary)
                    }
                    
                    HStack(spacing: 4) {
                        Text(event.timestamp, format: .dateTime.hour().minute())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("-")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Confidence \(String(format: "%.0f%%", event.confidence * 100))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                
                Spacer()
                
                // ── Duration ──────────────────────────────────
//                Text("\(max(1, Int(event.durationSeconds)))s")
                Text(String(format: "%.1fs", event.recordingSeconds))   // matches the audio player
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            
            // ── Waveform ──────────────────────────────────────
            WaveformView(isPlaying: isPlaying, seed: event.id.hashValue)
                .frame(height: 36)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - Waveform View
struct WaveformView: View {
    
    let isPlaying : Bool
    let seed      : Int
    private let barCount = 40
    
    private var bars: [CGFloat] {
        var rng = seed
        return (0..<barCount).map { _ in
            rng = rng &* 1664525 &+ 1013904223
            return max(0.1, CGFloat(abs(rng) % 100) / 100.0)
        }
    }
    
    var body: some View {
        GeometryReader { geo in
            let barWidth = (geo.size.width - CGFloat(barCount - 1) * 2) / CGFloat(barCount)
            HStack(spacing: 2) {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, height in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(isPlaying ? Color.primary : Color.secondary.opacity(0.4))
                        .frame(width: barWidth, height: geo.size.height * height)
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
    }
}

// MARK: - Bottom Player Bar
struct BottomPlayerBar: View {
    
    let event  : CoughEvent
    let onStop : () -> Void
    
    var body: some View {
        HStack(spacing: 16) {
            WaveformView(isPlaying: true, seed: event.id.hashValue)
                .frame(height: 40)
            
            Button(action: onStop) {
                Image(systemName: "stop.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }
}
