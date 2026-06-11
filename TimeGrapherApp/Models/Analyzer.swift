import Foundation

// Standard mechanical beat rates. BPH = beats (half-oscillations) per hour.
// period (s) = 3600 / BPH  →  28800 BPH = 125 ms, 36000 = 100 ms, 18000 = 200 ms.
private let candidatesBPH: [Int] = [18000, 19800, 21600, 25200, 28800, 36000]

// TEMP: when set, bypass auto-detect and force this BPH so we can validate the
// rate / beat-error precision engine independently. Set back to nil for auto-detect.
private let forcedBPH: Int? = 21600

private let minLockSeconds:    Double = 6.0   // accumulate this much before locking BPH
private let detectWindowSec:   Double = 8.0   // detect on a short recent window (avoids fold smear)
private let lockStreakNeeded:  Int    = 4     // consecutive frames agreeing before we lock
private let targetSeconds:     Double = 30.0  // measurement completes here
private let maxWindowSeconds:  Double = 34.0  // rolling envelope window cap
private let recomputeSeconds:  Double = 0.2   // throttle heavy recompute

private let minBeatsForReading: Int    = 30   // ignore rate/beat-error until this many beats
private let rateOutlierSPerDay: Double = 120  // reject pre-convergence estimates beyond this
private let emaAlpha:           Double = 0.2  // display smoothing (≈1s time constant)

/// Envelope-based timegrapher engine.
///
/// The precision math runs entirely on the energy envelope (not on discrete
/// tick timestamps), so it tolerates missed / noisy individual ticks:
///
///   1. BPH auto-detect — epoch-fold the envelope at each of the 6 standard
///      periods and pick the one whose folded profile is sharpest.
///   2. Build an average beat template by folding at the locked period.
///   3. For each beat, cross-correlate its envelope segment against the template
///      to get a sub-sample phase (parabolic-interpolated).
///   4. Least-squares regress beat time vs beat index → measured period → rate.
///      Even/odd interval split → beat error.
final class Analyzer {
    var onUpdate: ((AnalyzerUpdate) -> Void)?

    private var env: [Float] = []
    private var dtSec: Double = 0.001        // true envelope-sample duration (set by SignalProcessor)
    private var totalSeconds: Double = 0     // cumulative, uncapped (drives progress / done)
    private var lastRecompute: Double = -1

    private var lockedBPH: Int? = nil
    private var lockedPeriodSec: Double = 0

    private var candidateBPH: Int = 0        // running winner before lock
    private var candidateStreak: Int = 0     // consecutive frames it has won

    private var smoothedRate: Double? = nil  // EMA-smoothed displayed rate
    private var smoothedBeat: Double? = nil  // EMA-smoothed displayed beat error

    private var tickCounter: Int = 0         // live tick count for the UI only

    func reset() {
        env.removeAll(keepingCapacity: true)
        totalSeconds = 0
        lastRecompute = -1
        lockedBPH = nil
        lockedPeriodSec = 0
        candidateBPH = 0
        candidateStreak = 0
        smoothedRate = nil
        smoothedBeat = nil
        tickCounter = 0
    }

    /// Discrete ticks feed the live counter only — never the precision math.
    func addTick(time: Double) {
        tickCounter += 1
    }

    /// Primary input: a batch of energy-envelope samples and their duration.
    func addEnergy(_ buffer: [Float], dtSec: Double) {
        guard !buffer.isEmpty else { return }
        self.dtSec = dtSec
        env.append(contentsOf: buffer)
        totalSeconds += Double(buffer.count) * dtSec

        let maxN = Int(maxWindowSeconds / dtSec)
        if env.count > maxN { env.removeFirst(env.count - maxN) }

        // Throttle the heavy recompute.
        if totalSeconds - lastRecompute < recomputeSeconds { return }
        lastRecompute = totalSeconds

        // ── 1. Lock BPH ─────────────────────────────────────────────────────────
        if lockedBPH == nil {
            if let forced = forcedBPH {
                // TEMP test scaffold: skip auto-detect to validate the precision engine.
                lockedBPH = forced
                lockedPeriodSec = 3600.0 / Double(forced)
                print("[bph] FORCED \(forced) BPH  (auto-detect bypassed)")
            } else {
                guard totalSeconds >= minLockSeconds, let d = detectBPH() else { return }
                lockedBPH = d.bph
                lockedPeriodSec = d.periodSec
                print("[bph] LOCKED \(d.bph) BPH  (period \(String(format: "%.1f", d.periodSec * 1000))ms)")
            }
        }
        guard let bph = lockedBPH else { return }

        // ── 2–4. Measure rate + beat error from the envelope ───────────────────
        guard let m = measure(nominalSec: lockedPeriodSec) else { return }

        // Feed the display only once converged, rejecting pre-convergence outliers,
        // then EMA-smooth so the reading settles instead of flickering frame to frame.
        if m.beatCount >= minBeatsForReading, abs(m.rate) < rateOutlierSPerDay {
            smoothedRate = smoothedRate.map { $0 + (m.rate - $0) * emaAlpha } ?? m.rate
            smoothedBeat = smoothedBeat.map { $0 + (m.beatError - $0) * emaAlpha } ?? m.beatError
        }
        let displayRate = smoothedRate ?? 0
        let displayBeat = smoothedBeat ?? 0

        let progress = min(totalSeconds / targetSeconds, 1.0)
        let done = totalSeconds >= targetSeconds
        print(String(format: "[measure] %d BPH  rate=%+.1f (disp %+.1f) s/d  beatErr=%.1f (disp %.1f) ms  beats=%d",
                     bph, m.rate, displayRate, m.beatError, displayBeat, m.beatCount))

        onUpdate?(AnalyzerUpdate(
            state:       done ? .done : .measuring,
            bph:         bph,
            periodMs:    lockedPeriodSec * 1000,
            rateSPerDay: displayRate,
            beatErrorMs: displayBeat,
            progress:    progress,
            tickCount:   tickCounter,
            phaseError:  m.phaseErrorMs,
            isEven:      m.isEven
        ))
    }

    // ── BPH detection: epoch folding over the 6 standard periods ────────────────

    private func detectBPH() -> (bph: Int, periodSec: Double, score: Double)? {
        // Detect on a short recent window — folding the full window smears the
        // peak when the watch is off-rate (ticks drift across phase bins over time).
        let winN = min(env.count, Int(detectWindowSec / dtSec))
        guard winN > 50 else { return nil }
        let window = Array(env.suffix(winN))

        // Onset novelty, then gate out the low-level noise floor so wrong periods
        // can't accumulate a spurious baseline.
        let nov = onsetNovelty(window)
        let m  = nov.reduce(0, +) / Float(nov.count)
        let sd = sqrt(nov.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Float(nov.count))
        let threshold = m + 0.5 * sd
        let gated = nov.map { $0 > threshold ? $0 : 0 }

        let bins = 40
        var scored: [(bph: Int, periodSec: Double, score: Double)] = []
        for bph in candidatesBPH {
            let periodSec = 3600.0 / Double(bph)
            let P = periodSec / dtSec
            guard P > 4 else { continue }

            var profile = [Float](repeating: 0, count: bins)
            for k in 0 ..< gated.count where gated[k] > 0 {
                let phase = Double(k).truncatingRemainder(dividingBy: P) / P
                var bin = Int(phase * Double(bins))
                if bin >= bins { bin = bins - 1 }
                profile[bin] += gated[k]
            }
            let total = profile.reduce(0, +)
            guard total > 0 else { scored.append((bph, periodSec, 0)); continue }

            // Score = fraction of onset energy in the best 2 adjacent phase bins.
            // True period concentrates onsets into one bin → high; wrong period scatters → low.
            var peak: Float = 0
            for i in 0 ..< bins {
                let s = profile[i] + profile[(i + 1) % bins]
                if s > peak { peak = s }
            }
            scored.append((bph, periodSec, Double(peak / total)))
        }

        guard scored.count >= 2 else { return nil }
        scored.sort { $0.score > $1.score }
        let best = scored[0], second = scored[1]

        // Full scoreboard so we can see what the watch actually looks like.
        let board = scored.map { "\($0.bph):\(String(format: "%.3f", $0.score))" }.joined(separator: " ")
        print("[bph] " + board)

        // Track how long this winner has been consistent across frames.
        if best.bph == candidateBPH {
            candidateStreak += 1
        } else {
            candidateBPH = best.bph
            candidateStreak = 1
        }

        // Commit only when the winner is strong, well-separated, AND stable.
        // (uniform scatter ≈ 0.05; random clustering ≈ 0.12; true period ≈ 0.3–0.6)
        guard best.score >= 0.18,
              best.score >= 1.25 * second.score,
              candidateStreak >= lockStreakNeeded
        else { return nil }
        return best
    }

    /// Half-wave-rectified novelty: how much each envelope sample exceeds the
    /// slowly-tracked local baseline. Emphasizes tick onsets, suppresses steady noise.
    private func onsetNovelty(_ e: [Float]) -> [Float] {
        var out = [Float](repeating: 0, count: e.count)
        var baseline: Float = 0
        for k in 0 ..< e.count {
            let prev = baseline
            baseline = baseline * 0.9 + e[k] * 0.1   // ~10ms trailing baseline
            let d = e[k] - prev
            out[k] = d > 0 ? d : 0
        }
        return out
    }

    // ── Precision measurement ───────────────────────────────────────────────────

    private struct Beat { let j: Int; let timeSec: Double; let corr: Float }

    private func measure(nominalSec: Double)
        -> (rate: Double, beatError: Double, phaseErrorMs: Double, isEven: Bool, beatCount: Int)?
    {
        let P  = nominalSec / dtSec          // samples per beat (fractional)
        let Bt = Int(P.rounded())            // template / segment length
        guard Bt > 4, env.count >= Bt * 6 else { return nil }

        guard let template = buildTemplate(period: P, length: Bt) else { return nil }
        let beats = beatPhases(template: template, gridPeriod: P, length: Bt)
        guard beats.count >= 6 else { return nil }

        // Rate from the slope of beat time vs beat index.
        let measuredPeriodSec = robustSlope(beats.map { (Double($0.j), $0.timeSec) })
        // Sanity: reject regressions that drift more than ±2% from nominal.
        guard abs(measuredPeriodSec - nominalSec) < nominalSec * 0.02 else { return nil }
        let rate = 86400.0 * (nominalSec / measuredPeriodSec - 1.0)

        let beatError = computeBeatError(beats)

        // Trace value: latest beat's deviation from the nominal grid.
        let last = beats[beats.count - 1]
        let phaseErrorMs = (last.timeSec - Double(last.j) * nominalSec) * 1000.0

        return (rate, beatError, phaseErrorMs, last.j % 2 == 0, beats.count)
    }

    /// Average beat shape, built by folding the whole window at `period`.
    private func buildTemplate(period P: Double, length Bt: Int) -> [Float]? {
        guard P > 1, Bt > 1 else { return nil }
        var t = [Float](repeating: 0, count: Bt)
        var c = [Int](repeating: 0, count: Bt)
        for k in 0 ..< env.count {
            let phase = Double(k).truncatingRemainder(dividingBy: P) / P
            var bin = Int(phase * Double(Bt))
            if bin >= Bt { bin = Bt - 1 }
            t[bin] += env[k]
            c[bin] += 1
        }
        for i in 0 ..< Bt where c[i] > 0 { t[i] /= Float(c[i]) }
        let mean = t.reduce(0, +) / Float(Bt)
        for i in 0 ..< Bt { t[i] -= mean }      // zero-mean for cross-correlation
        return t
    }

    /// Reconstruct each beat's absolute time by matching its envelope segment
    /// against the template. Low-correlation beats are discarded.
    private func beatPhases(template: [Float], gridPeriod P: Double, length Bt: Int) -> [Beat] {
        let maxLag = max(2, Bt / 4)
        var beats: [Beat] = []
        let numBeats = Int(Double(env.count) / P)

        for j in 0 ..< numBeats {
            let start = Int((Double(j) * P).rounded())
            guard start + Bt <= env.count else { break }

            var seg = [Float](repeating: 0, count: Bt)
            var mean: Float = 0
            for i in 0 ..< Bt { let v = env[start + i]; seg[i] = v; mean += v }
            mean /= Float(Bt)
            for i in 0 ..< Bt { seg[i] -= mean }

            // Cross-correlate template[i] · seg[i - lag] over the lag range.
            var corrs = [Float](repeating: 0, count: 2 * maxLag + 1)
            var bestCorr: Float = -.greatestFiniteMagnitude
            var bestLag = 0
            for li in 0 ... (2 * maxLag) {
                let lag = li - maxLag
                var c: Float = 0
                var i = max(0, lag)
                let end = min(Bt, Bt + lag)
                while i < end { c += template[i] * seg[i - lag]; i += 1 }
                corrs[li] = c
                if c > bestCorr { bestCorr = c; bestLag = lag }
            }

            // Parabolic interpolation around the correlation peak → sub-sample lag.
            let bi = bestLag + maxLag
            var frac = 0.0
            if bi > 0, bi < 2 * maxLag {
                let cm = corrs[bi - 1], c0 = corrs[bi], cp = corrs[bi + 1]
                let denom = cm - 2 * c0 + cp
                if denom != 0 { frac = Double(0.5 * (cm - cp) / denom) }
            }
            let lag = Double(bestLag) + frac
            let timeSec = (Double(j) * P - lag) * dtSec
            beats.append(Beat(j: j, timeSec: timeSec, corr: bestCorr))
        }

        // Drop beats whose match is far below the median (weak / missed beats).
        guard !beats.isEmpty else { return beats }
        let sorted = beats.map { $0.corr }.sorted()
        let median = sorted[sorted.count / 2]
        let threshold = median * 0.3
        return beats.filter { $0.corr >= threshold && $0.corr > 0 }
    }

    /// Least-squares slope of (x, y) with one 3σ outlier-rejection pass.
    private func robustSlope(_ points: [(Double, Double)]) -> Double {
        func fit(_ p: [(Double, Double)]) -> (m: Double, b: Double) {
            let n = Double(p.count)
            let sx = p.reduce(0) { $0 + $1.0 }
            let sy = p.reduce(0) { $0 + $1.1 }
            let sxx = p.reduce(0) { $0 + $1.0 * $1.0 }
            let sxy = p.reduce(0) { $0 + $1.0 * $1.1 }
            let denom = n * sxx - sx * sx
            guard denom != 0 else { return (0, 0) }
            let m = (n * sxy - sx * sy) / denom
            return (m, (sy - m * sx) / n)
        }

        let first = fit(points)
        let res = points.map { $0.1 - (first.m * $0.0 + first.b) }
        let mean = res.reduce(0, +) / Double(res.count)
        let sd = sqrt(res.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(res.count))
        guard sd > 0 else { return first.m }

        let kept = points.enumerated()
            .filter { abs(res[$0.offset] - mean) <= 3 * sd }
            .map { $0.element }
        guard kept.count >= 4 else { return first.m }
        return fit(kept).m
    }

    /// Beat error = asymmetry between the two alternating half-beat intervals.
    private func computeBeatError(_ beats: [Beat]) -> Double {
        var evenIntervals: [Double] = []   // interval that starts on an even beat
        var oddIntervals:  [Double] = []
        for i in 0 ..< beats.count - 1 {
            let a = beats[i], b = beats[i + 1]
            guard b.j == a.j + 1 else { continue }   // only truly adjacent beats
            let iv = b.timeSec - a.timeSec
            if a.j % 2 == 0 { evenIntervals.append(iv) } else { oddIntervals.append(iv) }
        }
        guard evenIntervals.count >= 2, oddIntervals.count >= 2 else { return 0 }
        let avgEven = evenIntervals.reduce(0, +) / Double(evenIntervals.count)
        let avgOdd  = oddIntervals.reduce(0, +) / Double(oddIntervals.count)
        return abs(avgEven - avgOdd) * 1000.0
    }
}

struct AnalyzerUpdate {
    enum State { case measuring, done }
    let state:       State
    let bph:         Int
    let periodMs:    Double
    let rateSPerDay: Double
    let beatErrorMs: Double
    let progress:    Double
    let tickCount:   Int
    let phaseError:  Double
    let isEven:      Bool
}
