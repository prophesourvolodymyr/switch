import AppKit
import SwiftUI

/// Settings window host. The host app remains a regular macOS app so it stays visible in ⌘Tab.
@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()

    private var window: NSWindow?

    var isVisible: Bool { window?.isVisible == true }

    private init() {}

    func show(hostService: ControlHostService? = nil) {

        if let existing = window {
            NSApp.activate()
            existing.makeKeyAndOrderFront(nil)
            existing.orderFrontRegardless()
            return
        }

        let effectiveHostService = hostService ?? (NSApp.delegate as? AppDelegate)?.currentControlHostService
        let host = NSHostingController(rootView: SettingsView(hostService: effectiveHostService))
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 680),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "SwitchinTosh Settings"
        win.contentMinSize = NSSize(width: 900, height: 600)
        win.contentViewController = host
        win.center()
        win.isReleasedWhenClosed = false
        win.delegate = SettingsWindowDelegate.shared

        window = win
        NSApp.activate()
        win.makeKeyAndOrderFront(nil)
        win.orderFrontRegardless()
    }

    func handleClose() {
        window = nil
    }
}

private final class SettingsWindowDelegate: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowDelegate()

    func windowWillClose(_ notification: Notification) {
        Task { @MainActor in
            SettingsWindow.shared.handleClose()
        }
    }
}
