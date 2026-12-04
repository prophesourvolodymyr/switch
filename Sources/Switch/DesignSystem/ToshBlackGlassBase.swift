import SwiftUI

struct ToshBaseCutout: Equatable {
    var frame: CGRect
    var cornerRadius: CGFloat
}

struct ToshCutoutShape: Shape {
    var cornerRadius: CGFloat
    var cutout: CGRect
    var cutoutRadius: CGFloat

    var animatableData: CGRect.AnimatableData {
        get { cutout.animatableData }
        set { cutout.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let outer = Path(roundedRect: rect, cornerRadius: cornerRadius, style: .continuous)
        guard cutout.width > 1, cutout.height > 1 else { return outer }
        let hole = Path(roundedRect: cutout, cornerRadius: cutoutRadius, style: .continuous)
        return Path(outer.cgPath.subtracting(hole.cgPath))
    }
}

struct ToshBlackGlassBase: View {
    var accent: Color?
    var cutout: ToshBaseCutout?
    @Environment(\.toshSurfaceMode) private var mode
    @ObservedObject private var prefs = SwitchPreferences.shared

    static var windowCornerRadius: CGFloat {
        if #available(macOS 26.0, *) { 26 } else { 10 }
    }

    var body: some View {
        let radius = Self.windowCornerRadius
        let hole = mode.isOpaque ? nil : cutout
        let shape = ToshCutoutShape(
            cornerRadius: radius,
            cutout: hole?.frame ?? .zero,
            cutoutRadius: hole?.cornerRadius ?? 0
        )
        ZStack {
            BlackGlassSurface(
                shape: shape,
                hold: SwitchTheme.BlackGlass.windowHold,
                featherEnd: SwitchTheme.BlackGlass.windowFeatherEnd,
                forceOpaque: mode.isOpaque || !prefs.glassBackground,
                blurRadius: radius
            )
            if let accent {
                RadialGradient(colors: [accent.opacity(0.10), .clear], center: .topTrailing, startRadius: 0, endRadius: 460)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
    }
}
