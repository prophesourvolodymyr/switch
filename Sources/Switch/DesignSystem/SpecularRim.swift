import SwiftUI

struct SpecularRim<S: Shape>: View {
    let shape: S
    var edge: VerticalEdge = .bottom
    var hold: CGFloat = SwitchTheme.BlackGlass.windowHold
    var strength: Double = SwitchTheme.BlackGlass.rimStrength
    var increasedContrast = false

    var body: some View {
        let width: CGFloat = increasedContrast ? 3 : 2
        let towardGlass = edge == .bottom
        ZStack {
            shape
                .stroke(Color.black.opacity(increasedContrast ? 0.62 : 0.34), lineWidth: width + 1.5)
            shape
                .stroke(light(towardGlass: towardGlass), lineWidth: width)
                .mask(falloff(towardGlass: towardGlass))
        }
        .opacity(strength)
    }

    private func light(towardGlass: Bool) -> LinearGradient {
        let stops = zip(SwitchTheme.BlackGlass.rimStops, SwitchTheme.BlackGlass.rimAlphas).map {
            Gradient.Stop(color: Color.white.opacity(increasedContrast ? min($0.1 * 1.6, 1) : $0.1), location: $0.0)
        }
        return LinearGradient(
            stops: stops,
            startPoint: UnitPoint(x: 0.15, y: towardGlass ? 0 : 1),
            endPoint: UnitPoint(x: 0.85, y: towardGlass ? 1 : 0)
        )
    }

    private func falloff(towardGlass: Bool) -> LinearGradient {
        let h = min(max(hold, 0.05), 0.98)
        return LinearGradient(
            stops: [
                .init(color: Color.white.opacity(0), location: 0),
                .init(color: Color.white.opacity(0.08), location: min(0.1, h / 2)),
                .init(color: Color.white.opacity(0.12), location: h),
                .init(color: Color.white.opacity(0.62), location: h + (1 - h) * 0.6),
                .init(color: Color.white, location: 1),
            ],
            startPoint: towardGlass ? .bottom : .top,
            endPoint: towardGlass ? .top : .bottom
        )
    }
}
