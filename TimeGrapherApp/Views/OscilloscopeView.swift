import SwiftUI

struct OscilloscopeView: View {
    let buffer: [Float]

    var body: some View {
        Canvas { ctx, size in
            // Background
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))

            // Centre line
            var centre = Path()
            centre.move(to: CGPoint(x: 0, y: size.height / 2))
            centre.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            ctx.stroke(centre, with: .color(.white.opacity(0.06)), lineWidth: 1)

            guard !buffer.isEmpty else { return }

            // Waveform
            let step = size.width / CGFloat(buffer.count)
            var wave = Path()
            for (i, sample) in buffer.enumerated() {
                let x = CGFloat(i) * step
                let y = size.height / 2 - CGFloat(sample) * size.height * 2.5
                if i == 0 { wave.move(to: CGPoint(x: x, y: y)) }
                else       { wave.addLine(to: CGPoint(x: x, y: y)) }
            }
            ctx.stroke(wave, with: .color(Color(red: 0.29, green: 0.60, blue: 1.0)), lineWidth: 1.5)
        }
        .animation(.none, value: buffer.first)
    }
}
