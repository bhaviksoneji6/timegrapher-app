import SwiftUI

struct MetricsView: View {
    let rate:      Double
    let beatError: Double
    let bph:       Int

    var body: some View {
        HStack(spacing: 0) {
            MetricCell(
                label: "Rate",
                value: (rate >= 0 ? "+" : "") + String(format: "%.1f", rate),
                unit:  (rate >= 0 ? "gaining" : "losing") + " s/day",
                color: rateColor(rate)
            )
            Divider().background(.white.opacity(0.1))
            MetricCell(
                label: "Beat Error",
                value: String(format: "%.1f", beatError),
                unit:  "ms",
                color: beatColor(beatError)
            )
            Divider().background(.white.opacity(0.1))
            MetricCell(
                label: "Beat Rate",
                value: bph.formatted(),
                unit:  "BPH",
                color: .white
            )
        }
        .background(Color(white: 0.1))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func rateColor(_ r: Double) -> Color {
        let a = abs(r)
        if a <= 5  { return Color(red: 0.30, green: 0.69, blue: 0.31) }
        if a <= 15 { return Color(red: 1.00, green: 0.62, blue: 0.29) }
        return Color(red: 0.96, green: 0.26, blue: 0.21)
    }

    private func beatColor(_ ms: Double) -> Color {
        if ms <= 1.0 { return Color(red: 0.30, green: 0.69, blue: 0.31) }
        if ms <= 2.0 { return Color(red: 1.00, green: 0.62, blue: 0.29) }
        return Color(red: 0.96, green: 0.26, blue: 0.21)
    }
}

private struct MetricCell: View {
    let label: String
    let value: String
    let unit:  String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
            Text(value)
                .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
            Text(unit)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.4))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
    }
}
