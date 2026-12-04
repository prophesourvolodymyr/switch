import SwiftUI

private struct ToshGlassModifier<S: Shape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    let clear: Bool
    let fallback: Color
    @Environment(\.toshSurfaceMode) private var mode

    func body(content: Content) -> some View {
        if mode.isOpaque {
            content
                .background(shape.fill(fallback))
                .overlay(shape.stroke(ToshGlassStyle.hairline(mode), lineWidth: mode.increasedContrast ? 2 : 1))
        } else if #available(macOS 26.0, *) {
            content.glassEffect(glass, in: shape)
        } else {
            content
                .background(shape.fill(.ultraThinMaterial))
                .overlay { if let tint { shape.fill(tint) } }
                .overlay(shape.stroke(ToshGlassStyle.hairline(mode), lineWidth: 1))
                .environment(\.colorScheme, .dark)
        }
    }

    @available(macOS 26.0, *)
    private var glass: Glass {
        var value: Glass = clear ? .clear : .regular
        if let tint { value = value.tint(tint) }
        return value.interactive(interactive)
    }
}

enum ToshGlassStyle {
    static func hairline(_ mode: ToshSurfaceMode) -> Color {
        Color.white.opacity(mode.increasedContrast ? 0.34 : 0.12)
    }
}

extension View {
    func toshGlass<S: Shape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false,
        clear: Bool = false,
        fallback: Color = Color.white.opacity(0.12)
    ) -> some View {
        modifier(ToshGlassModifier(shape: shape, tint: tint, interactive: interactive, clear: clear, fallback: fallback))
    }
}

struct ToshSelectionHighlight: View {
    let namespace: Namespace.ID
    @Environment(\.toshSurfaceMode) private var mode

    var body: some View {
        Capsule()
            .fill(Color.white.opacity(mode.isOpaque ? 0.18 : 0.14))
            .overlay(Capsule().strokeBorder(Color.white.opacity(mode.increasedContrast ? 0.34 : 0.10), lineWidth: mode.increasedContrast ? 2 : 1))
            .matchedGeometryEffect(id: "toshSelection", in: namespace)
    }
}
