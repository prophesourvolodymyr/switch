import AppKit

@MainActor
final class StatusBarController {
    private var item: NSStatusItem
    private let showSwitcher: () -> Void
    private let showSettings: () -> Void

    init(showSwitcher: @escaping () -> Void, showSettings: @escaping () -> Void) {
        self.showSwitcher = showSwitcher
        self.showSettings = showSettings
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        configure(item)
        item.isVisible = !SwitchPreferences.shared.hideMenuBarIcon
    }

    private func configure(_ item: NSStatusItem) {
        if let button = item.button {
            let img = NSImage(systemSymbolName: "square.on.square", accessibilityDescription: "SwitchinTosh")
            img?.isTemplate = true
            button.image = img
        }

        let menu = NSMenu()

        let header = NSMenuItem(title: "SwitchinTosh", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        menu.addItem(.separator())

        let switcher = NSMenuItem(title: "Show Switcher", action: #selector(openSwitcher), keyEquivalent: "")
        switcher.target = self
        menu.addItem(switcher)

        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        let about = NSMenuItem(title: "About SwitchinTosh", action: #selector(openAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit SwitchinTosh", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)

        item.menu = menu
    }

    func setHidden(_ hidden: Bool) {
        if hidden {
            item.isVisible = false
        } else {
            NSStatusBar.system.removeStatusItem(item)
            item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            configure(item)
            item.isVisible = true
        }
    }

    @objc private func openSwitcher() {
        MainActor.assumeIsolated { showSwitcher() }
    }

    @objc private func openSettings() {
        MainActor.assumeIsolated { showSettings() }
    }

    @objc private func openAbout() {
        MainActor.assumeIsolated { AboutWindow.shared.show() }
    }
}

