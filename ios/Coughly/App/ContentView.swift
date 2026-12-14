import SwiftUI

struct ContentView: View {
    
    @StateObject private var viewModel = SleepSessionViewModel()
    @EnvironmentObject private var coughStore: CoughStore
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 32) {
                
                Spacer()
                
                // ── Status indicator ──────────────────────────────
                VStack(spacing: 12) {
                    Circle()
                        .fill(viewModel.isSessionActive ? Color.red : Color.gray.opacity(0.3))
                        .frame(width: 120, height: 120)
                        .overlay {
                            Image(systemName: viewModel.isSessionActive ? "mic.fill" : "mic.slash.fill")
                                .font(.system(size: 44))
                                .foregroundStyle(.white)
                        }
                        .animation(.easeInOut(duration: 0.3), value: viewModel.isSessionActive)
                    
                    Text(viewModel.isSessionActive ? "Recording..." : "Siap Merekam")
                        .font(.headline)
                        .foregroundStyle(viewModel.isSessionActive ? .red : .secondary)
                }
                
                // ── Live counter saat session aktif ───────────────
                if viewModel.isSessionActive {
                    VStack(spacing: 8) {
                        Text("\(viewModel.currentSummary?.totalCoughs ?? 0)")
                            .font(.system(size: 64, weight: .bold, design: .rounded))
                        Text("batuk terdeteksi")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        
                        // Latest cough event
                        if let latest = viewModel.latestCoughEvent {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(latest.label == .symptomatic ? .red : .green)
                                    .frame(width: 8, height: 8)
                                Text("Terakhir: \(latest.label.rawValue) (\(String(format: "%.0f%%", latest.confidence * 100)) confidence)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding()
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
                
                Spacer()
                
                // ── Error message ─────────────────────────────────
                if let error = viewModel.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                
                // ── Start / Stop button ───────────────────────────
                Button {
                    if viewModel.isSessionActive {
                        viewModel.stopSession()
                    } else {
                        viewModel.startSession()
                    }
                } label: {
                    Text(viewModel.isSessionActive ? "Bangun & Lihat Hasil" : "Mulai Tidur")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(
                            viewModel.isSessionActive ? Color.orange : Color.blue,
                            in: RoundedRectangle(cornerRadius: 16)
                        )
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 48)
                
            }
            .navigationTitle("Cough Analysis")
            .navigationBarTitleDisplayMode(.inline)
            // ── Navigasi ke SummaryView setelah stop ──────────────
            .navigationDestination(isPresented: $viewModel.showSummary) {
                if let summary = viewModel.currentSummary,
                   let recommendation = viewModel.recommendation {
                    SummaryView(summary: summary, recommendation: recommendation)
                } else {
                    ProgressView("Memuat hasil...")
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        AnalyticsView()
                    } label: {
                        Image(systemName: "chart.bar.xaxis")
                    }
                    .disabled(viewModel.isSessionActive)
                }
            }
            .onAppear {
                viewModel.attach(coughStore)
                viewModel.resumeIfNeeded()
            }
        }
    }
}
//#Preview {
//    ContentView()
//}
