import SwiftUI
import AVFoundation

struct ContentView: View {
    @State private var appState  = AppState()
    @State private var engine    = AudioEngine()
    @State private var analyzer  = Analyzer()
    @State private var sensitivity: Float = 7
    @State private var smoothedPeak: Float = 0
    @State private var debugLines: [String] = []

    var body: some View {
        ZStack {
            Color(white: 0.05).ignoresSafeArea()

            ScrollView {
                VStack(spacing: 16) {
                    headerView

                    switch appState.phase {
                    case .ready:
                        readyCard
                    case .listening, .measuring:
                        measuringCard
                    case .results:
                        resultsCard
                    }

                    debugCard
                }
                .padding(16)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { wireAnalyzer() }
    }

    // ── Header ─────────────────────────────────────────────────────────────────

    private var headerView: some View {
        VStack(spacing: 2) {
            Text("Timegrapher")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("Watch accuracy meter")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.4))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    // ── Ready ──────────────────────────────────────────────────────────────────

    private var readyCard: some View {
        CardView {
            VStack(spacing: 20) {
                Text(platformTip)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)

                Button("Start Measuring") { startMeasuring() }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .padding(20)
        }
    }

    // ── Measuring ──────────────────────────────────────────────────────────────

    private var measuringCard: some View {
        VStack(spacing: 12) {
            // Oscilloscope
            CardView {
                VStack(spacing: 0) {
                    OscilloscopeView(buffer: appState.waveformBuffer)
                        .frame(height: 100)
                    HStack {
                        Text(appState.tickCount == 0 ? "0 ticks" : "\(appState.tickCount) ticks")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.6))
                        Spacer()
                        if let bph = appState.bph {
                            Text("~\(Int(appState.lastIntervalMs ?? 0)) ms · \(bph.formatted()) BPH")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
            }

            // Signal meter + sensitivity
            CardView {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Signal").font(.caption).foregroundStyle(.white.opacity(0.5))
                        MeterBarView(peak: appState.signalPeak, floor: appState.signalFloor)
                        Text(meterStatusText)
                            .font(.caption2)
                            .foregroundStyle(meterStatusColor)
                    }
                    Divider().background(.white.opacity(0.1))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Sensitivity").font(.caption).foregroundStyle(.white.opacity(0.5))
                        Slider(value: $sensitivity, in: 1...10, step: 1)
                            .tint(.blue)
                            .onChange(of: sensitivity) { engine.sensitivity = $0 }
                        Text(String(Int(sensitivity)))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                .padding(12)
            }

            // Metrics (visible once BPH locked)
            if appState.bph != nil {
                MetricsView(
                    rate:      appState.rateSPerDay,
                    beatError: appState.beatErrorMs,
                    bph:       appState.bph ?? 0
                )

                // Progress bar
                if appState.phase == .measuring {
                    CardView {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Measuring… \(Int(appState.progress * 100))%")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.6))
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(.white.opacity(0.1))
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(.blue)
                                        .frame(width: geo.size.width * appState.progress)
                                }
                            }
                            .frame(height: 6)
                        }
                        .padding(12)
                    }
                }

                // Trace
                CardView {
                    TraceView(points: appState.tracePoints)
                        .frame(height: 120)
                }
            } else {
                CardView {
                    Text("Waiting for BPH lock… hold watch close to mic bottom")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.5))
                        .multilineTextAlignment(.center)
                        .padding(20)
                }
            }

            Button("Stop") { handleStop() }
                .buttonStyle(GhostButtonStyle())
        }
    }

    // ── Results ────────────────────────────────────────────────────────────────

    private var resultsCard: some View {
        VStack(spacing: 12) {
            MetricsView(
                rate:      appState.rateSPerDay,
                beatError: appState.beatErrorMs,
                bph:       appState.bph ?? 0
            )

            CardView {
                TraceView(points: appState.tracePoints)
                    .frame(height: 140)
            }

            Button("Share / Save Report") { shareReport() }
                .buttonStyle(PrimaryButtonStyle())

            Button("Measure Again") { enterReady() }
                .buttonStyle(GhostButtonStyle())
        }
    }

    // ── Debug card ─────────────────────────────────────────────────────────────

    private var debugCard: some View {
        CardView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Debug log")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.3))
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                ScrollView {
                    Text(debugLines.suffix(60).joined(separator: "\n"))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color(red: 0.29, green: 0.60, blue: 1.0))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                }
                .frame(maxHeight: 160)
            }
        }
    }

    // ── Actions ────────────────────────────────────────────────────────────────

    private func startMeasuring() {
        AVAudioApplication.requestRecordPermission { granted in
            DispatchQueue.main.async {
                guard granted else {
                    // TODO: show alert
                    return
                }
                appState.reset()
                appState.phase = .listening
                do {
                    try engine.start()
                } catch {
                    appState.phase = .ready
                    log("Engine start failed: \(error)")
                }
            }
        }
    }

    private func handleStop() {
        engine.stop()
        if appState.bph != nil {
            appState.phase = .results
        } else {
            enterReady()
        }
    }

    private func enterReady() {
        engine.stop()
        analyzer.reset()
        appState.reset()
    }

    private func shareReport() {
        let image = ReportGenerator.render(state: appState)
        let av = UIActivityViewController(activityItems: [image], applicationActivities: nil)
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let root  = scene.windows.first?.rootViewController {
            root.present(av, animated: true)
        }
    }

    // ── Wiring ─────────────────────────────────────────────────────────────────

    private func wireAnalyzer() {
        analyzer.onUpdate = { [self] update in
            DispatchQueue.main.async {
                appState.bph            = update.bph
                appState.lastIntervalMs = update.periodMs
                appState.rateSPerDay    = update.rateSPerDay
                appState.beatErrorMs    = update.beatErrorMs
                appState.progress     = update.progress
                appState.tickCount    = update.tickCount
                appState.phaseError   = update.phaseError
                appState.isEven       = update.isEven

                if appState.phase == .listening { appState.phase = .measuring }

                appState.tracePoints.append(
                    .init(time: Date().timeIntervalSinceReferenceDate,
                          phaseError: update.phaseError,
                          isEven: update.isEven)
                )

                if update.state == .done && (appState.phase == .measuring || appState.phase == .listening) {
                    engine.stop()
                    appState.phase = .results
                }
            }
        }

        engine.onTick = { [self] t in
            DispatchQueue.main.async {
                if appState.phase == .listening { appState.phase = .measuring }
                appState.tickCount += 1
            }
            analyzer.addTick(time: t)
        }

        engine.onEnergy = { buf, dt in
            self.analyzer.addEnergy(buf, dtSec: dt)
        }

        engine.onLevel = { [self] peak, floor in
            DispatchQueue.main.async {
                smoothedPeak = peak > smoothedPeak
                    ? peak * 0.6 + smoothedPeak * 0.4
                    : peak * 0.05 + smoothedPeak * 0.95
                appState.signalPeak  = smoothedPeak
                appState.signalFloor = floor
            }
        }

        engine.onWaveform = { [self] buf in
            DispatchQueue.main.async {
                appState.waveformBuffer = buf
            }
        }
    }

    private func log(_ msg: String) {
        DispatchQueue.main.async { debugLines.append(msg) }
        print(msg)
    }

    // ── Helpers ────────────────────────────────────────────────────────────────

    private var meterStatusText: String {
        if appState.signalPeak > 0.85 { return "Too loud" }
        let snr = appState.signalFloor > 0 ? appState.signalPeak / (appState.signalFloor * 4) : 0
        return snr > 0.25 ? "Signal OK" : "Weak — hold watch closer"
    }

    private var meterStatusColor: Color {
        if appState.signalPeak > 0.85 { return .red }
        let snr = appState.signalFloor > 0 ? appState.signalPeak / (appState.signalFloor * 4) : 0
        return snr > 0.25 ? .green : .yellow
    }

    private var platformTip: String {
        "Hold the watch against the bottom edge of your iPhone, near the microphone."
    }
}
