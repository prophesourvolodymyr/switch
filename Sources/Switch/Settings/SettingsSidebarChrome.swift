import AppKit
import SwiftUI

struct SettingsSidebarToggle: View {
    let isVisible: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "sidebar.left")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.white.opacity(hovering ? 1 : 0.62))
                .frame(width: SettingsStyle.toggleSize, height: SettingsStyle.toggleSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(SettingsGlyphPressStyle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .keyboardShortcut("s", modifiers: [.option, .command])
        .help(isVisible ? "Hide Sidebar (⌥⌘S)" : "Show Sidebar (⌥⌘S)")
        .accessibilityLabel(isVisible ? "Hide Sidebar" : "Show Sidebar")
    }
}

struct SettingsGlyphPressStyle: ButtonStyle {
    @Environment(\.toshSurfaceMode) private var mode

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !mode.reduceMotion ? 0.9 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(mode.reduceMotion ? SettingsMotion.reducedFade : SettingsMotion.down, value: configuration.isPressed)
    }
}

struct SidebarEdgeHandle: NSViewRepresentable {
    let onBegin: () -> Void
    let onDrag: (CGFloat) -> Void
    let onEnd: (CGFloat) -> Void
    let onReset: () -> Void

    func makeNSView(context: Context) -> EdgeView {
        let view = EdgeView()
        view.configure(onBegin: onBegin, onDrag: onDrag, onEnd: onEnd, onReset: onReset)
        return view
    }

    func updateNSView(_ view: EdgeView, context: Context) {
        view.configure(onBegin: onBegin, onDrag: onDrag, onEnd: onEnd, onReset: onReset)
    }

    final class EdgeView: NSView {
        private var onBegin: () -> Void = {}
        private var onDrag: (CGFloat) -> Void = { _ in }
        private var onEnd: (CGFloat) -> Void = { _ in }
        private var onReset: () -> Void = {}
        private var startX: CGFloat = 0
        private var isResetClick = false

        override var mouseDownCanMoveWindow: Bool { false }
        override var acceptsFirstResponder: Bool { false }

        func configure(
            onBegin: @escaping () -> Void,
            onDrag: @escaping (CGFloat) -> Void,
            onEnd: @escaping (CGFloat) -> Void,
            onReset: @escaping () -> Void
        ) {
            self.onBegin = onBegin
            self.onDrag = onDrag
            self.onEnd = onEnd
            self.onReset = onReset
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .resizeLeftRight)
        }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount >= 2 {
                isResetClick = true
                onReset()
                return
            }
            isResetClick = false
            startX = event.locationInWindow.x
            onBegin()
        }

        override func mouseDragged(with event: NSEvent) {
            guard !isResetClick else { return }
            onDrag(event.locationInWindow.x - startX)
        }

        override func mouseUp(with event: NSEvent) {
            guard !isResetClick else { return }
            onEnd(event.locationInWindow.x - startX)
        }
    }
}
