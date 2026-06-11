import SwiftUI

// ── Card container ─────────────────────────────────────────────────────────────

struct CardView<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .background(Color(white: 0.10))
            .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

// ── Meter bar ──────────────────────────────────────────────────────────────────

struct MeterBarView: View {
    let peak:  Float
    let floor: Float

    private var level: CGFloat {
        guard floor > 0 else { return 0 }
        return CGFloat(min(peak / (floor * 4), 1))
    }

    private var fillColor: Color {
        if peak > 0.85 { return .red }
        return level > 0.25 ? .green : .yellow
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.1))
                RoundedRectangle(cornerRadius: 3)
                    .fill(fillColor)
                    .frame(width: geo.size.width * level)
            }
        }
        .frame(height: 6)
    }
}

// ── Button styles ──────────────────────────────────────────────────────────────

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Color.blue.opacity(configuration.isPressed ? 0.7 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.4 : 0.7))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}
