import SwiftUI

struct BlackGlassLayer<S: Shape>: View {
    let shape: S
    var tint: Color = SwitchTheme.BlackGlass.tint

    var body: some View {
        if #available(macOS 26.0, *) {
            Color.clear.glassEffect(.clear.tint(tint), in: shape)
        } else {
            shape
                .fill(.ultraThinMaterial)
                .overlay { shape.fill(tint) }
                .environment(\.colorScheme, .dark)
        }
    }
}
