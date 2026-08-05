import SwiftUI

@main
struct SwitchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") {
                        appDelegate.showSettings()
                    }
                    .keyboardShortcut(",", modifiers: [.command])
                }
                CommandGroup(after: .appSettings) {
                    Button("Show Switcher") {
                        appDelegate.showSwitcher()
                    }
                }
            }
    }
}
