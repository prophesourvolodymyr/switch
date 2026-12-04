import AppKit
import SwiftUI

/// Back to menu-bar-only once no titled window (Settings, onboarding, Sparkle) is left on screen.
/// The picker panel is borderless, so it never counts. A quick reopen is still visible by the time this runs.
func demoteIfNoWindows() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
        MainActor.assumeIsolated {
            if !NSApp.windows.contains(where: { $0.isVisible && $0.styleMask.contains(.titled) }) {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}

/// Lets any caller ask the open Settings window to jump to a page.
@MainActor
final class SettingsRouter: ObservableObject {
    static let shared = SettingsRouter()
    @Published var requestedPage: SettingsPage?
}

/// Settings window host. Dark liquid-glass chrome shared across Tosh apps.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    static let shared = SettingsWindow()
    static let contentSize = NSSize(width: 1020, height: 720)
    static let minimumSize = NSSize(width: 820, height: 560)

    private var window: NSWindow?

    private override init() { super.init() }

    var isVisible: Bool { window?.isVisible == true }

    /// The dark liquid-glass window chrome shared by Settings and onboarding.
    static func applyGlassChrome(to window: NSWindow) {
        window.title = "SwitchinTosh"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        // ToshWindowControls draws the glass lights in their place.
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(type)?.isHidden = true
        }
    }

    static func configure(_ window: NSWindow) {
        applyGlassChrome(to: window)
        window.minSize = minimumSize
    }

    func show(page: SettingsPage? = nil, hostService: ControlHostService? = nil) {
        // Stays .accessory: an inactive .regular app's activate() calls are ignored, breaking switching.
        if let page { SettingsRouter.shared.requestedPage = page }
        if window == nil {
            let service = hostService ?? AppDelegate.shared?.currentControlHostService
            let win = NSWindow(
                contentRect: NSRect(origin: .zero, size: Self.contentSize),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            Self.configure(win)
            win.contentView = NSHostingView(rootView: SettingsRootView(hostService: service, initialPage: page ?? .general))
            win.delegate = self
            win.center()
            window = win
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        demoteIfNoWindows()
    }
}
