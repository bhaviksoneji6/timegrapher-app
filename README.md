# Timegrapher — Native iOS App

A native iOS app that measures mechanical-watch accuracy by listening to the
escapement through the iPhone microphone. Reports **rate** (seconds/day),
**beat error** (ms), and **beat rate** (BPH), with a live oscilloscope and a
scrolling timegrapher trace.

Built with SwiftUI + AVFoundation. Uses `AVAudioSession` in `.measurement` mode
to get raw, unprocessed mic input (the OS-level disabling of AGC / noise
suppression that a web app cannot reach — which is why this is a native app).

---

## Status — working prototype, accuracy not yet reliable

The app builds, deploys to device, captures raw audio, auto-/forced-detects the
beat rate, and produces rate + beat-error readings that **converge within a
single measurement**. The core signal pipeline is sound.

**It is not yet a trustworthy instrument.** Run-to-run repeatability on the same
watch is roughly **±30 s/day** (a real timegrapher repeats within ±2–3). A clean
capture with good contact gives a believable number; a marginal capture gives a
confident *wrong* number, with nothing to flag it.

Test watch: **Citizen NH9112A** (Miyota 8200-series movement, **21,600 BPH**).

> ⚠️ **Temporary test scaffold active.** `forcedBPH` in
> [`Analyzer.swift`](TimeGrapherApp/Models/Analyzer.swift) is currently set to
> `21600` to bypass auto-detect while validating the precision engine. Set it
> back to `nil` to re-enable automatic BPH detection.

---

## Architecture

```
TimeGrapherApp/
├── TimegrapherApp.swift          App entry point
├── AppState.swift                @Observable UI state
├── Models/
│   ├── AudioEngine.swift         AVAudioEngine + .measurement session, mic tap
│   ├── SignalProcessor.swift     Biquad band-pass, 1ms energy envelope, live tick detect
│   └── Analyzer.swift            BPH detection + rate / beat-error precision engine
├── Views/
│   ├── ContentView.swift         State-machine UI, wires engine → analyzer → state
│   ├── OscilloscopeView.swift    Live waveform
│   ├── TraceView.swift           Scrolling timegrapher trace
│   ├── MetricsView.swift         Rate / beat error / BPH cards
│   └── SharedStyles.swift        Buttons, cards
└── Utilities/
    └── ReportGenerator.swift     PNG report + share sheet
```

### Signal pipeline

```
Mic (.measurement mode, raw)
  → Biquad band-pass 200–3000 Hz        (chassis-conducted tick energy)
  → 1 ms RMS energy envelope            (fine phase resolution)
  → Analyzer (runs entirely on the envelope, not on discrete ticks):
      1. BPH auto-detect — epoch-fold a short recent window at each of the 6
         standard rates; score peak concentration; lock the consistent winner.
      2. Build an average beat template by folding at the locked period.
      3. Per-beat phase — cross-correlate each beat's segment against the
         template, parabolic-interpolated to sub-sample precision.
      4. Rate — least-squares slope of beat-time vs beat-index (regression over
         the window). Beat error — even/odd interval asymmetry.
  → EMA-smoothed, outlier-gated display values
```

Standard beat rates supported: 18000 / 19800 / 21600 / 25200 / 28800 / 36000 BPH.

---

## What works

- Native build deploys and runs on device (free Apple ID).
- `.measurement` mode delivers raw mic input — watch ticks are detectable.
- Rate **converges within a run** to a believable value on a clean capture
  (e.g. ~−5 s/day for the test watch).
- Display smoothing (EMA + pre-convergence outlier rejection) keeps the on-screen
  number from flickering.

## Known issues / why it isn't reliable yet

1. **Template smear at off-nominal rates.** The beat template is folded at the
   *nominal* period. A watch tens of s/day off drifts several ms across the
   34 s window, blurring the template and biasing the slope. Worst when the watch
   is far from nominal — the likely cause of "steady but wrong" runs.
2. **Slow slope wander.** Fitting a slope over a sliding window gives the edge
   beats high leverage, and the outlier filter swaps beats in/out each frame, so
   the raw rate random-walks ±50 s/day on a several-second timescale. The EMA
   hides the fast jitter but passes this slow walk through to the final number.
3. **Beat error is currently artifact-dominated.** Readings of 3–9 ms (and
   per-frame swings of 0.5–14 ms) are not the watch's true, fixed beat error —
   they come from averaging tick *and* tock into one template plus noisy beat
   localization. True value is likely ≤ 3 ms.
4. **No capture-quality gate.** A weak/unstable capture still displays a number
   instead of telling the user to hold steady / improve contact.
5. **Auto-detect not yet robust.** Epoch folding ranks the correct rate but with
   thin margins; currently bypassed via `forcedBPH`.

---

## Next steps (in priority order)

1. **Template deskew pass.** Build the template at the *measured* period, not the
   nominal one — removes the off-rate smear and the associated rate bias.
2. **Stability gate.** Only present a result once the raw rate's variance over
   recent frames is below a threshold; otherwise show "hold steady / improve
   contact". This alone would stop the confident-wrong-answer failure mode.
3. **Model tick vs. tock separately** (two templates / phase classes) for a
   stable, trustworthy beat error and tighter rate.
4. **Signal-quality indicator** — reject or warn on weak / noisy input.
5. **Finish auto-detect**, then remove the `forcedBPH` scaffold. Keep a **manual
   BPH override** (picker for the 6 standard rates) as the guaranteed fallback.
6. **Longer regression baseline** (accumulate beats rather than a capped rolling
   window) to reduce slope noise.

### Future (post-MVP)

- Watch profiles: save watches per user, store confirmed BPH, compare
  measurements over time. (Backend likely Supabase + a thin API.)
- Landing page + login.

---

## Build & run

1. Open `TimeGrapherApp.xcodeproj` in Xcode.
2. Select your iPhone as the run destination (Developer Mode must be enabled on
   the device: Settings → Privacy & Security → Developer Mode).
3. Cmd+R. First launch: trust the developer certificate under
   Settings → General → VPN & Device Management.
4. Hold the watch firmly against the **bottom edge** of the phone (near the mic),
   case back to phone back, and keep it still for the measurement.

Minimum deployment: iOS 26.0. iPhone + iPad, iOS only.
