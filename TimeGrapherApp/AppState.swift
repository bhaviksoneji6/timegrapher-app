import Foundation
import Observation

enum AppPhase {
    case ready, listening, measuring, results
}

@Observable
final class AppState {
    var phase: AppPhase = .ready

    // Signal
    var signalPeak: Float = 0
    var signalFloor: Float = 0
    var waveformBuffer: [Float] = []

    // Detection
    var tickCount: Int = 0
    var lastIntervalMs: Double? = nil

    // Analysis
    var bph: Int? = nil
    var rateSPerDay: Double = 0
    var beatErrorMs: Double = 0
    var progress: Double = 0
    var phaseError: Double = 0
    var isEven: Bool = true

    // Trace points — appended by Analyzer, read by TraceView
    struct TracePoint {
        let time: Double       // seconds (monotonic)
        let phaseError: Double // ms
        let isEven: Bool
    }
    var tracePoints: [TracePoint] = []

    func reset() {
        phase = .ready
        signalPeak = 0
        signalFloor = 0
        waveformBuffer = []
        tickCount = 0
        lastIntervalMs = nil
        bph = nil
        rateSPerDay = 0
        beatErrorMs = 0
        progress = 0
        phaseError = 0
        isEven = true
        tracePoints = []
    }
}
