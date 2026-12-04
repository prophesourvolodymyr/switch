import SwiftUI

struct ToshSurfaceMode: Equatable {
    var reduceTransparency = false
    var increasedContrast = false
    var reduceMotion = false

    var isOpaque: Bool {
        reduceTransparency || increasedContrast
    }

    static func resolve(
        systemReduceTransparency: Bool,
        contrast: ColorSchemeContrast,
        systemReduceMotion: Bool,
        appReduceTransparency: Bool,
        appReducedMotion: Bool
    ) -> ToshSurfaceMode {
        ToshSurfaceMode(
            reduceTransparency: systemReduceTransparency || appReduceTransparency,
            increasedContrast: contrast == .increased,
            reduceMotion: systemReduceMotion || appReducedMotion
        )
    }
}

private struct ToshSurfaceModeKey: EnvironmentKey {
    static let defaultValue = ToshSurfaceMode()
}

extension EnvironmentValues {
    var toshSurfaceMode: ToshSurfaceMode {
        get { self[ToshSurfaceModeKey.self] }
        set { self[ToshSurfaceModeKey.self] = newValue }
    }
}

private struct ToshSurfaceModeModifier: ViewModifier {
    let appReduceTransparency: Bool
    let appReducedMotion: Bool
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    func body(content: Content) -> some View {
        content.environment(
            \.toshSurfaceMode,
            ToshSurfaceMode.resolve(
                systemReduceTransparency: systemReduceTransparency,
                contrast: contrast,
                systemReduceMotion: systemReduceMotion,
                appReduceTransparency: appReduceTransparency,
                appReducedMotion: appReducedMotion
            )
        )
    }
}

extension View {
    func toshSurfaceMode(reduceTransparency: Bool, reducedMotion: Bool) -> some View {
        modifier(ToshSurfaceModeModifier(appReduceTransparency: reduceTransparency, appReducedMotion: reducedMotion))
    }
}
