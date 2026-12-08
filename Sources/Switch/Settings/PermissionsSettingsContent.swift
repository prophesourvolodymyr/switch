import AppKit
import SwiftUI

struct PermissionsSettingsContent: View {
    @StateObject private var model = PermissionStatusModel()
    @ObservedObject private var prefs = SwitchPreferences.shared
    @Environment(\.settingsAccent) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsStyle.sectionSpacing) {
            SettingsStatusCard(
                symbol: model.allGranted ? "checkmark.shield.fill" : "lock.shield",
                family: model.allGranted ? .green : .amber,
                title: model.allGranted ? "Ready to switch" : "Permission needed",
                value: model.allGranted
                    ? "Hold ⌘Tab to open the picker."
                    : "Grant Accessibility so SwitchinTosh can take over ⌘Tab.",
                isActive: model.allGranted,
                trailing: { EmptyView() }
            )

            SettingsGroup(
                title: "Required",
                footer: "macOS ties these permissions to the app's code signature. A rebuilt copy signed differently needs them granted again."
            ) {
                SettingsRow(
                    title: "Accessibility",
                    detail: "Lets SwitchinTosh intercept ⌘Tab and ⌥` and raise the window you pick.",
                    symbol: "accessibility",
                    family: .blue
                ) {
                    control(granted: model.accessibility, action: model.openAccessibility)
                }
                SettingsDivider()
                SettingsRow(
                    title: "Screen Recording",
                    detail: "Live window thumbnails in the picker, and the Screen page on your iPhone.",
                    symbol: "rectangle.dashed.badge.record",
                    family: .rose
                ) {
                    control(granted: model.screenCapture, action: model.openScreenCapture)
                }
                SettingsDivider()
                SettingsToggleRow(
                    title: "Show thumbnails",
                    detail: "Turn off to stop capturing windows in the picker. The iPhone Screen page is separate.",
                    symbol: "photo.on.rectangle",
                    family: .violet,
                    isOn: $prefs.showThumbnails
                )
            }

            SettingsGroup(
                title: "Asked when needed",
                footer: "macOS prompts the first time SwitchinTosh uses these. You can change them later in System Settings."
            ) {
                SettingsRow(
                    title: "Automation",
                    detail: "Read and activate tabs in your browsers.",
                    symbol: "gearshape.2",
                    family: .orange
                ) {
                    SettingsChip(label: "On demand", symbol: "clock")
                }
                SettingsDivider()
                SettingsRow(
                    title: "Local Network",
                    detail: "Find this Mac from your iPhone when pairing.",
                    symbol: "network",
                    family: .teal
                ) {
                    SettingsChip(label: "On demand", symbol: "clock")
                }
            }
        }
        .onAppear { model.startPolling() }
        .onDisappear { model.stopPolling() }
    }

    @ViewBuilder
    private func control(granted: Bool, action: @escaping () -> Void) -> some View {
        if granted {
            SettingsChip(label: "Granted", symbol: "checkmark", tint: SettingsStyle.good)
        } else {
            Button("Open Settings", action: action)
                .buttonStyle(SettingsPillButtonStyle(prominent: true, height: 28))
        }
    }
}
