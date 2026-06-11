import SwiftUI

struct TraceView: View {
    let points: [AppState.TracePoint]

    private let yRange: Double = 20   // ±20ms shown
    private let xWindow: Double = 60  // show last 60 seconds

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))

            // Centre line (zero phase error)
            var centre = Path()
            centre.move(to:    CGPoint(x: 0,          y: size.height / 2))
            centre.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            ctx.stroke(centre, with: .color(.white.opacity(0.08)), lineWidth: 1)

            guard points.count >= 2 else { return }

            let tMax = points.last!.time
            let tMin = tMax - xWindow

            func toX(_ t: Double) -> CGFloat {
                CGFloat((t - tMin) / xWindow) * size.width
            }
            func toY(_ e: Double) -> CGFloat {
                let clamped = max(-yRange, min(yRange, e))
                return size.height / 2 - CGFloat(clamped / yRange) * (size.height / 2 - 6)
            }

            for pt in points where pt.time >= tMin {
                let x = toX(pt.time)
                let y = toY(pt.phaseError)
                let dot = Path(ellipseIn: CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5))
                ctx.fill(dot, with: .color(pt.isEven
                    ? Color(red: 0.29, green: 0.60, blue: 1.0)   // tick  — blue
                    : Color(red: 1.0,  green: 0.62, blue: 0.29))) // tock — orange
            }
        }
    }
}
