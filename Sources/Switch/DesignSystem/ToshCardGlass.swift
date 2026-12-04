import SwiftUI

enum CardGlass: String, CaseIterable, Identifiable {
    case clear
    case frosted

    var id: String { rawValue }

    var label: String {
        switch self {
        case .clear: "Clear"
        case .frosted: "Frosted"
        }
    }

    var detail: String {
        switch self {
        case .clear: "Cards bend what is behind them and stay see-through."
        case .frosted: "Cards blur what is behind them for a softer, easier-to-read surface."
        }
    }
}

@available(macOS 26.0, *)
extension CardGlass {
    var glass: Glass {
        switch self {
        case .clear: .clear
        case .frosted: .regular
        }
    }
}

struct ToshCardGlass<S: InsettableShape>: View {
    let shape: S
    var interactive = false
    var flat: Color?
    @ObservedObject private var prefs = SwitchPreferences.shared
    @Environment(\.toshSurfaceMode) private var mode

    var body: some View {
        if mode.isOpaque || !prefs.glassCards {
            if let flat {
                shape.fill(flat)
            }
        } else {
            let body = prefs.cardGlass == .clear ? 0.05 : 0.10
            ZStack {
                if #available(macOS 26.0, *) {
                    Color.clear.glassEffect(
                        prefs.cardGlass.glass.tint(Color.white.opacity(prefs.cardGlassTint)).interactive(interactive),
                        in: shape
                    )
                } else {
                    shape.fill(.ultraThinMaterial)
                }
                shape.fill(LinearGradient(
                    colors: [Color.white.opacity(body + 0.05), Color.white.opacity(body * 0.3)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.40), Color.white.opacity(0.05), Color.white.opacity(0.16)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
            }
            .allowsHitTesting(false)
        }
    }
}

struct ToshGlassGroup<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder var content: () -> Content
    @ObservedObject private var prefs = SwitchPreferences.shared

    var body: some View {
        if #available(macOS 26.0, *), prefs.glassCards {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
    }
}
