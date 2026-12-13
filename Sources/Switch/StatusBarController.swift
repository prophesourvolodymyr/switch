import AppKit

@MainActor
final class StatusBarController {
    private var item: NSStatusItem
    /// Why hotkeys aren't working, if they aren't (#198). Kept here so a recreated item shows it too.
    private var warning: String?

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
            let img = warning == nil
                ? NSImage(named: "MenuBarIcon")
                : NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            img?.accessibilityDescription = "SwitchinTosh"
            img?.isTemplate = true
            button.image = img
            button.toolTip = warning
        }

        let menu = NSMenu()

        let header = NSMenuItem(title: "SwitchinTosh", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        if let warning {
            let note = NSMenuItem(title: warning, action: nil, keyEquivalent: "")
            note.isEnabled = false
            menu.addItem(note)
        }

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

    // Showing recreates the item: macOS won't reliably bring back an icon the user dragged off via isVisible alone.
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

    func setWarning(_ text: String?) {
        guard text != warning else { return }
        warning = text
        configure(item)
    }

    @objc private func openSwitcher() { showSwitcher() }

    @objc private func openSettings() { showSettings() }

    @objc private func openAbout() { SettingsWindow.shared.show(page: .about) }
}
