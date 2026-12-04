import AppKit
import SwiftUI

/// The three system window controls plus the picker's quit button, drawn as the iOS/macOS 27 glass orbs:
/// a thin border, a gloss on top and a bounce of light below, and a glyph that appears on hover.
enum ToshTrafficLightKind: CaseIterable, Hashable {
    case close
    case minimize
    case zoom
    case quit

    var symbol: String {
        switch self {
        case .close: "xmark"
        case .minimize: "minus"
        case .zoom: "arrow.up.left.and.arrow.down.right"
        case .quit: "power"
        }
    }

    var windowLabel: String {
        switch self {
        case .close: "Close"
        case .minimize: "Minimize"
        case .zoom: "Zoom"
        case .quit: "Quit"
        }
    }

    fileprivate var glyphScale: CGFloat {
        switch self {
        case .close: 0.46
        case .minimize: 0.52
        case .zoom: 0.40
        case .quit: 0.46
        }
    }

    fileprivate var base: Color {
        switch self {
        case .close: Color(red: 1.00, green: 0.23, blue: 0.20)
        case .minimize: Color(red: 1.00, green: 0.74, blue: 0.05)
        case .zoom: Color(red: 0.10, green: 0.80, blue: 0.25)
        case .quit: Color(red: 0.58, green: 0.34, blue: 0.94)
        }
    }

    fileprivate var lit: Color {
        switch self {
        case .close: Color(red: 1.00, green: 0.45, blue: 0.40)
        case .minimize: Color(red: 1.00, green: 0.87, blue: 0.30)
        case .zoom: Color(red: 0.38, green: 0.93, blue: 0.46)
        case .quit: Color(red: 0.73, green: 0.55, blue: 1.00)
        }
    }

    fileprivate var deep: Color {
        switch self {
        case .close: Color(red: 0.80, green: 0.08, blue: 0.09)
        case .minimize: Color(red: 0.88, green: 0.50, blue: 0.00)
        case .zoom: Color(red: 0.03, green: 0.54, blue: 0.15)
        case .quit: Color(red: 0.40, green: 0.20, blue: 0.74)
        }
    }
}

struct ToshTrafficLightOrb: View {
    let kind: ToshTrafficLightKind
    var diameter: CGFloat = 14
    var isLit = true
    var showsGlyph = false

    private static let restBase = Color(white: 0.34)
    private static let restLit = Color(white: 0.52)
    private static let restDeep = Color(white: 0.22)

    var body: some View {
        let d = diameter
        let base = isLit ? kind.base : Self.restBase
        let lit = isLit ? kind.lit : Self.restLit
        let deep = isLit ? kind.deep : Self.restDeep
        let rim = max(0.6, d * 0.058)
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [lit, base, deep], startPoint: .top, endPoint: .bottom))
            Circle()
                .fill(RadialGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .clear, location: 0.56),
                        .init(color: deep.opacity(isLit ? 0.78 : 0.45), location: 1),
                    ],
                    center: .center,
                    startRadius: 0,
                    endRadius: d * 0.5
                ))
            Circle()
                .fill(RadialGradient(
                    colors: [Color.white.opacity(isLit ? 0.30 : 0.14), .clear],
                    center: UnitPoint(x: 0.5, y: 1.08),
                    startRadius: 0,
                    endRadius: d * 0.58
                ))
            Ellipse()
                .fill(LinearGradient(
                    colors: [Color.white.opacity(isLit ? 0.70 : 0.30), Color.white.opacity(0.02)],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                .frame(width: d * 0.58, height: d * 0.32)
                .offset(y: -d * 0.27)
            Circle()
                .strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(isLit ? 0.62 : 0.36), location: 0),
                            .init(color: Color.white.opacity(0.10), location: 0.36),
                            .init(color: Color.white.opacity(0.10), location: 0.64),
                            .init(color: Color.white.opacity(isLit ? 0.46 : 0.26), location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: rim
                )
            Image(systemName: kind.symbol)
                .font(.system(size: d * kind.glyphScale, weight: .heavy))
                .foregroundStyle(Color.black.opacity(0.58))
                .opacity(showsGlyph && isLit ? 1 : 0)
                .scaleEffect(showsGlyph ? 1 : 0.6)
        }
        .frame(width: d, height: d)
        .clipShape(Circle())
        .overlay(Circle().inset(by: -0.5).strokeBorder(Color.black.opacity(0.30), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.38), radius: d * 0.09, y: d * 0.06)
        .accessibilityHidden(true)
    }
}

private struct ToshTrafficLightPressStyle: ButtonStyle {
    @Environment(\.toshSurfaceMode) private var mode

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !mode.reduceMotion ? 0.84 : 1)
            .brightness(configuration.isPressed ? -0.10 : 0)
            .animation(
                mode.reduceMotion ? SwitchTheme.Motion.reducedFade : SwitchTheme.Motion.press,
                value: configuration.isPressed
            )
    }
}

struct ToshTrafficLightButton: View {
    let kind: ToshTrafficLightKind
    var diameter: CGFloat = 14
    var isLit = true
    var showsGlyph = false
    var label: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ToshTrafficLightOrb(kind: kind, diameter: diameter, isLit: isLit, showsGlyph: showsGlyph)
                .padding(2)
                .contentShape(Circle())
        }
        .buttonStyle(ToshTrafficLightPressStyle())
        .padding(-2)
        .accessibilityLabel(label ?? kind.windowLabel)
    }
}

/// Reveals every glyph in the row while the pointer is over any of them, like the system lights.
struct ToshTrafficLightGroup<Content: View>: View {
    var spacing: CGFloat = 9
    @ViewBuilder let content: (_ hovering: Bool) -> Content
    @State private var hovering = false

    var body: some View {
        HStack(spacing: spacing) { content(hovering) }
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Window controls for the glass windows. The system lights are hidden in `SettingsWindow.applyGlassChrome`.
struct ToshWindowControls: View {
    var kinds: [ToshTrafficLightKind] = [.close, .minimize, .zoom]
    @State private var window: NSWindow?
    @Environment(\.controlActiveState) private var activeState

    static let leading: CGFloat = 9
    static let top: CGFloat = 9

    var body: some View {
        ToshTrafficLightGroup { hovering in
            ForEach(kinds, id: \.self) { kind in
                ToshTrafficLightButton(
                    kind: kind,
                    diameter: 14,
                    isLit: activeState != .inactive || hovering,
                    showsGlyph: hovering
                ) { perform(kind) }
            }
        }
        .padding(.leading, Self.leading)
        .padding(.top, Self.top)
        .background(ToshWindowResolver { window = $0 }.allowsHitTesting(false))
    }

    private func perform(_ kind: ToshTrafficLightKind) {
        switch kind {
        case .close: window?.performClose(nil)
        case .minimize: window?.performMiniaturize(nil)
        case .zoom: window?.performZoom(nil)
        case .quit: NSApp.terminate(nil)
        }
    }
}

struct ToshWindowResolver: NSViewRepresentable {
    let onResolve: (NSWindow) -> Void

    func makeNSView(context: Context) -> ResolverView {
        let view = ResolverView()
        view.onResolve = onResolve
        return view
    }

    func updateNSView(_ nsView: ResolverView, context: Context) {
        nsView.onResolve = onResolve
    }

    final class ResolverView: NSView {
        var onResolve: ((NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            DispatchQueue.main.async { [weak self] in self?.onResolve?(window) }
        }
    }
}
