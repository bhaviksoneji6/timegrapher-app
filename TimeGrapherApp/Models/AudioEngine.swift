import AVFoundation

final class AudioEngine {
    var onTick: ((Double) -> Void)?
    var onEnergy: (([Float], Double) -> Void)?
    var onLevel: ((Float, Float) -> Void)?
    var onWaveform: (([Float]) -> Void)?

    private var engine: AVAudioEngine?
    private var processor: SignalProcessor?

    var sensitivity: Float = 7 {
        didSet { processor?.sensitivityMultiplier = sensitivityMultiplier(from: sensitivity) }
    }

    func start() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [])
        try session.setActive(true)

        let eng = AVAudioEngine()
        engine = eng

        let inputNode = eng.inputNode
        let format    = inputNode.outputFormat(forBus: 0)
        let sr        = format.sampleRate

        let proc = SignalProcessor(sampleRate: sr)
        processor = proc

        proc.sensitivityMultiplier = sensitivityMultiplier(from: sensitivity)

        proc.onTick   = { [weak self] t in self?.onTick?(t) }
        proc.onEnergy = { [weak self] buf, dt in self?.onEnergy?(buf, dt) }
        proc.onLevel  = { [weak self] p, f in self?.onLevel?(p, f) }

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak proc, weak self] buffer, time in
            proc?.process(buffer: buffer, timestamp: time)

            // Forward raw (pre-filter) waveform for oscilloscope
            if let data = buffer.floatChannelData {
                let count = Int(buffer.frameLength)
                let arr   = Array(UnsafeBufferPointer(start: data[0], count: count))
                self?.onWaveform?(arr)
            }
        }

        try eng.start()
    }

    func stop() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        processor?.reset()
        processor = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func sensitivityMultiplier(from value: Float) -> Float {
        // Slider 1–10: high value = more sensitive = lower multiplier
        return 7.0 - (value - 1) * (5.5 / 9)
    }
}
