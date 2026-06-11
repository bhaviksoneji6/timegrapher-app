import UIKit
import SwiftUI

enum ReportGenerator {
    static func render(state: AppState) -> UIImage {
        let w: CGFloat = 800
        let h: CGFloat = 480
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: w, height: h))

        return renderer.image { ctx in
            let cg = ctx.cgContext

            // Background
            UIColor(white: 0.05, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: w, height: h))

            // Header
            draw("Timegrapher Report", at: CGPoint(x: w/2, y: 28),
                 font: .boldSystemFont(ofSize: 22), color: .white, align: .center)
            draw("Generated \(formattedDate())", at: CGPoint(x: w/2, y: 54),
                 font: .systemFont(ofSize: 13), color: UIColor(white: 0.5, alpha: 1), align: .center)

            // Divider
            UIColor(white: 0.2, alpha: 1).setFill()
            cg.fill(CGRect(x: 40, y: 74, width: w - 80, height: 1))

            // Metrics row
            let rate = state.rateSPerDay
            let sign = rate >= 0 ? "+" : ""
            let rateStr = "\(sign)\(String(format: "%.1f")) s/day"
            let beatStr = "\(String(format: "%.1f", state.beatErrorMs)) ms"
            let bphStr  = (state.bph ?? 0).formatted() + " BPH"

            drawMetric(label: "Rate",       value: rateStr, color: rateColor(rate),              x: w * 0.17, y: 110, w: w)
            drawMetric(label: "Beat Error", value: beatStr, color: beatColor(state.beatErrorMs), x: w * 0.50, y: 110, w: w)
            drawMetric(label: "Beat Rate",  value: bphStr,  color: .white,                       x: w * 0.83, y: 110, w: w)

            // Trace area placeholder
            UIColor(white: 0.08, alpha: 1).setFill()
            cg.fill(CGRect(x: 40, y: 190, width: w - 80, height: 220))
            draw("Timegrapher Trace", at: CGPoint(x: w/2, y: 295),
                 font: .systemFont(ofSize: 13), color: UIColor(white: 0.3, alpha: 1), align: .center)

            // Footer
            draw("Made with Timegrapher for iPhone", at: CGPoint(x: w/2, y: h - 20),
                 font: .systemFont(ofSize: 11), color: UIColor(white: 0.3, alpha: 1), align: .center)
        }
    }

    // ── Helpers ────────────────────────────────────────────────────────────────

    private static func drawMetric(label: String, value: String, color: UIColor, x: CGFloat, y: CGFloat, w: CGFloat) {
        draw(label, at: CGPoint(x: x, y: y),
             font: .systemFont(ofSize: 12), color: UIColor(white: 0.45, alpha: 1), align: .center)
        draw(value, at: CGPoint(x: x, y: y + 18),
             font: .boldSystemFont(ofSize: 22), color: color, align: .center)
    }

    private static func draw(_ text: String, at point: CGPoint, font: UIFont, color: UIColor, align: NSTextAlignment) {
        let para = NSMutableParagraphStyle()
        para.alignment = align
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: color, .paragraphStyle: para
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let rect = CGRect(x: point.x - size.width / 2, y: point.y, width: size.width, height: size.height)
        (text as NSString).draw(in: rect, withAttributes: attrs)
    }

    private static func rateColor(_ r: Double) -> UIColor {
        let a = abs(r)
        if a <= 5  { return UIColor(red: 0.30, green: 0.69, blue: 0.31, alpha: 1) }
        if a <= 15 { return UIColor(red: 1.00, green: 0.62, blue: 0.29, alpha: 1) }
        return UIColor(red: 0.96, green: 0.26, blue: 0.21, alpha: 1)
    }

    private static func beatColor(_ ms: Double) -> UIColor {
        if ms <= 1.0 { return UIColor(red: 0.30, green: 0.69, blue: 0.31, alpha: 1) }
        if ms <= 2.0 { return UIColor(red: 1.00, green: 0.62, blue: 0.29, alpha: 1) }
        return UIColor(red: 0.96, green: 0.26, blue: 0.21, alpha: 1)
    }

    private static func formattedDate() -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: Date())
    }
}
