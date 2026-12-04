import SwiftUI

struct BlackGlassLayer<S: Shape>: View {
    let shape: S
    var tint: Color = SwitchTheme.BlackGlass.tint
    /// Regular glass blurs and frosts what is behind it; clear glass only bends it.
    var frosted = true

    var body: some View {
        if #available(macOS 26.0, *) {
            Color.clear.glassEffect((frosted ? Glass.regular : Glass.clear).tint(tint), in: shape)
        } else {
            shape
                .fill(.ultraThinMaterial)
                .overlay { shape.fill(tint) }
                .environment(\.colorScheme, .dark)
        }
    }
}
