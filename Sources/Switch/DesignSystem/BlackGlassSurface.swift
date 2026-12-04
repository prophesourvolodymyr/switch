import SwiftUI

struct BlackGlassSurface<S: Shape>: View {
    let shape: S
    var hold: CGFloat = SwitchTheme.BlackGlass.windowHold
    var featherEnd: CGFloat = SwitchTheme.BlackGlass.windowFeatherEnd
    var tint: Color = SwitchTheme.BlackGlass.tint
    var edge: VerticalEdge = .bottom
    var readability: CGFloat = SwitchTheme.BlackGlass.windowReadability
    var lift: Double = SwitchTheme.BlackGlass.lift
    var forceOpaque = false
    var frosted = true
    /// Peak opacity of the black body at the solid edge; below 1 keeps glass visible all the way down.
    var strength: Double = SwitchTheme.BlackGlass.windowStrength
    /// Non-nil swaps the liquid glass layer for a plain frosted blur with this corner radius.
    var frostedRadius: CGFloat?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let profile = BlackGlassProfile(hold: hold, featherEnd: featherEnd, readability: readability, lift: lift)
        let opaque = forceOpaque || reduceTransparency || contrast == .increased
        let from: UnitPoint = edge == .bottom ? .bottom : .top
        let to: UnitPoint = edge == .bottom ? .top : .bottom
        ZStack {
            if opaque {
                shape.fill(SwitchTheme.BlackGlass.graphite)
                shape.stroke(Color.white.opacity(contrast == .increased ? 0.32 : 0.14), lineWidth: contrast == .increased ? 2 : 1)
            } else {
                if let frostedRadius {
                    ToshActiveBlur(cornerRadius: frostedRadius)
                } else {
                    BlackGlassLayer(shape: shape, tint: tint, frosted: frosted)
                }
                shape
                    .fill(Color.black.opacity(strength))
                    .mask(LinearGradient(stops: profile.bodyStops(), startPoint: from, endPoint: to))
                if profile.hasBand {
                    shape
                        .fill(Color.black)
                        .mask(LinearGradient(stops: profile.bandStops(), startPoint: from, endPoint: to))
                }
                if profile.hasLift {
                    shape
                        .fill(LinearGradient(stops: profile.liftStops(), startPoint: from, endPoint: to))
                        .blendMode(.plusLighter)
                }
                SpecularRim(shape: shape, edge: edge, hold: hold, increasedContrast: false)
            }
        }
        .clipShape(shape)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
