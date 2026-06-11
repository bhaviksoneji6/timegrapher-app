import AVFoundation
import Accelerate

final class SignalProcessor {
    // Callbacks → AudioEngine reads these
    var onTick: ((Double) -> Void)?              // currentTime in seconds
    var onEnergy: (([Float], Double) -> Void)?   // (batch of RMS blocks, block duration in sec)
    var onLevel: ((Float, Float) -> Void)?       // (peak, noiseFloor)

    // Sensitivity: multiplier applied to noise floor to get threshold
    var sensitivityMultiplier: Float = 3.5

    private let sampleRate: Double
    private let blockSize: Int          // samples per 5ms energy block

    // Biquad filter state (high-pass + low-pass in series, 2 channels each)
    private var hpState = BiquadState()
    private var lpState = BiquadState()

    // Energy accumulation
    private var energyAccum: Float = 0
    private var energyCount: Int = 0
    private var energyBatch: [Float] = []

    // Adaptive noise floor (slow EMA)
    private var noiseFloor: Float = 0.0001

    // Tick detection state machine
    private enum TickState { case idle, locked, releasing }
    private var tickState: TickState = .idle
    private var peakAmplitude: Float = 0
    private var lockSamplesLeft: Int = 0
    private var releaseSamplesLeft: Int = 0

    private let minLockSamples: Int
    private let maxReleaseSamples: Int
    private let energyBatchThreshold: Int = 100  // send every 100 blocks = 100ms
    private let blockDurSec: Double              // exact duration of one energy block

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        self.blockSize = max(1, Int(sampleRate * 0.001))    // 1ms — fine phase resolution
        self.blockDurSec = Double(self.blockSize) / sampleRate
        self.minLockSamples = Int(sampleRate * 0.040)       // 40ms hard lock
        self.maxReleaseSamples = Int(sampleRate * 0.180)    // 180ms max release

        configureFilters(sampleRate: sampleRate)
    }

    func process(buffer: AVAudioPCMBuffer, timestamp: AVAudioTime) {
        guard let channelData = buffer.floatChannelData else { return }
        let samples = channelData[0]
        let frameCount = Int(buffer.frameLength)
        let startTime = timestamp.toSeconds(sampleRate: sampleRate)

        // Apply HP → LP in-place
        var temp = Array(UnsafeBufferPointer(start: samples, count: frameCount))
        applyBiquad(state: &hpState, input: &temp)
        applyBiquad(state: &lpState, input: &temp)

        var peakInBlock: Float = 0

        for i in 0 ..< frameCount {
            let s   = temp[i]
            let abs = fabsf(s)
            if abs > peakInBlock { peakInBlock = abs }

            // ── Energy blocks ──────────────────────────────────────────────
            energyAccum += s * s
            energyCount += 1
            if energyCount >= blockSize {
                energyBatch.append(energyAccum / Float(energyCount))
                energyAccum = 0
                energyCount = 0
                if energyBatch.count >= energyBatchThreshold {
                    onEnergy?(energyBatch, blockDurSec)
                    energyBatch.removeAll(keepingCapacity: true)
                }
            }

            // ── Tick detection ─────────────────────────────────────────────
            switch tickState {
            case .idle:
                noiseFloor = noiseFloor * 0.9998 + abs * abs * 0.0002
                let threshold = sqrtf(noiseFloor) * sensitivityMultiplier
                if abs > threshold && abs > 0.0001 {
                    let tickTime = startTime + Double(i) / sampleRate
                    onTick?(tickTime)
                    peakAmplitude = abs
                    tickState = .locked
                    lockSamplesLeft = minLockSamples
                }
            case .locked:
                if abs > peakAmplitude { peakAmplitude = abs }
                lockSamplesLeft -= 1
                if lockSamplesLeft <= 0 {
                    tickState = .releasing
                    releaseSamplesLeft = maxReleaseSamples
                }
            case .releasing:
                let releaseThreshold = max(peakAmplitude * 0.15, sqrtf(noiseFloor) * 3)
                releaseSamplesLeft -= 1
                if abs < releaseThreshold || releaseSamplesLeft <= 0 {
                    tickState = .idle
                    peakAmplitude = 0
                }
            }
        }

        onLevel?(peakInBlock, sqrtf(noiseFloor))
    }

    func reset() {
        energyAccum = 0
        energyCount = 0
        energyBatch.removeAll()
        noiseFloor = 0.0001
        tickState = .idle
        peakAmplitude = 0
        hpState = BiquadState()
        lpState = BiquadState()
        configureFilters(sampleRate: sampleRate)
    }

    // ── Biquad filter ──────────────────────────────────────────────────────────

    private struct BiquadState {
        var b0: Float = 1; var b1: Float = 0; var b2: Float = 0
        var a1: Float = 0; var a2: Float = 0
        var x1: Float = 0; var x2: Float = 0
        var y1: Float = 0; var y2: Float = 0
    }

    private func configureFilters(sampleRate: Double) {
        // Chassis-conducted tick energy (watch pressed to phone) lives in the
        // 200–3000Hz mechanical-resonance band, not the higher air-conducted band.
        hpState = makeBiquadHP(freq: 200, q: 0.7, sr: sampleRate)
        lpState = makeBiquadLP(freq: 3000, q: 0.7, sr: sampleRate)
    }

    private func makeBiquadHP(freq: Float, q: Float, sr: Double) -> BiquadState {
        let w0 = 2 * Float.pi * freq / Float(sr)
        let alpha = sinf(w0) / (2 * q)
        let cosW  = cosf(w0)
        let b0 =  (1 + cosW) / 2
        let b1 = -(1 + cosW)
        let b2 =  (1 + cosW) / 2
        let a0 =   1 + alpha
        let a1 =  -2 * cosW
        let a2 =   1 - alpha
        return BiquadState(b0: b0/a0, b1: b1/a0, b2: b2/a0, a1: a1/a0, a2: a2/a0)
    }

    private func makeBiquadLP(freq: Float, q: Float, sr: Double) -> BiquadState {
        let w0 = 2 * Float.pi * freq / Float(sr)
        let alpha = sinf(w0) / (2 * q)
        let cosW  = cosf(w0)
        let b0 = (1 - cosW) / 2
        let b1 =  1 - cosW
        let b2 = (1 - cosW) / 2
        let a0 = 1 + alpha
        let a1 = -2 * cosW
        let a2 =  1 - alpha
        return BiquadState(b0: b0/a0, b1: b1/a0, b2: b2/a0, a1: a1/a0, a2: a2/a0)
    }

    private func applyBiquad(state: inout BiquadState, input: inout [Float]) {
        for i in 0 ..< input.count {
            let x = input[i]
            let y = state.b0 * x + state.b1 * state.x1 + state.b2 * state.x2
                      - state.a1 * state.y1 - state.a2 * state.y2
            state.x2 = state.x1; state.x1 = x
            state.y2 = state.y1; state.y1 = y
            input[i] = y
        }
    }
}

private extension AVAudioTime {
    func toSeconds(sampleRate: Double) -> Double {
        if isSampleTimeValid {
            return Double(sampleTime) / sampleRate
        }
        return hostTimeToSeconds()
    }

    private func hostTimeToSeconds() -> Double {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        let nanos = hostTime * UInt64(info.numer) / UInt64(info.denom)
        return Double(nanos) / 1_000_000_000
    }
}
