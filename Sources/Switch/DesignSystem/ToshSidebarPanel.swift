import SwiftUI

struct ToshSidebarPanel: View {
    var cornerRadius: CGFloat = 24
    @Environment(\.toshSurfaceMode) private var mode

    static let tint = Color.black.opacity(0.45)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            if mode.isOpaque {
                shape.fill(Color(white: 0.115))
                shape.stroke(ToshGlassStyle.hairline(mode), lineWidth: mode.increasedContrast ? 2 : 1)
            } else {
                if #available(macOS 26.0, *) {
                    Color.clear.glassEffect(.regular.tint(Self.tint), in: shape)
                } else {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(Self.tint)
                }
                SpecularRim(shape: shape, edge: .bottom, hold: 0.0, strength: 0.9)
            }
        }
        .accessibilityHidden(true)
    }
}
