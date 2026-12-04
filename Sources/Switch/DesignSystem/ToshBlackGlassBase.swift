import SwiftUI

struct ToshBaseCutout: Equatable {
    var frame: CGRect
    var cornerRadius: CGFloat
    var opacity: Double = 1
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
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            BlackGlassSurface(
                shape: shape,
                hold: SwitchTheme.BlackGlass.windowHold,
                featherEnd: SwitchTheme.BlackGlass.windowFeatherEnd,
                forceOpaque: mode.isOpaque || prefs.glassBase == .solid,
                frostedRadius: prefs.glassBase == .frosted ? radius : nil
            )
            if let accent {
                RadialGradient(colors: [accent.opacity(0.10), .clear], center: .topTrailing, startRadius: 0, endRadius: 460)
                    .clipShape(shape)
                    .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
        .mask {
            ZStack(alignment: .topLeading) {
                Rectangle()
                if let cutout, !mode.isOpaque {
                    RoundedRectangle(cornerRadius: cutout.cornerRadius, style: .continuous)
                        .frame(width: cutout.frame.width, height: cutout.frame.height)
                        .offset(x: cutout.frame.minX, y: cutout.frame.minY)
                        .opacity(cutout.opacity)
                        .blendMode(.destinationOut)
                }
            }
            .compositingGroup()
            .ignoresSafeArea()
        }
    }
}
