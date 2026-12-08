import SwiftUI

/// First-run window: explains the one permission SwitchinTosh needs, on the same dark glass as Settings.
struct OnboardingView: View {
    @EnvironmentObject var model: PermissionStatusModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            ToshBlackGlassBase(accent: model.allGranted ? ToshIconFamily.green.color : ToshIconFamily.blue.color, cutout: nil)
            VStack(alignment: .leading, spacing: 20) {
                header
                SettingsGroup {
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
                        detail: "Optional. Live window thumbnails, and the Screen page on your iPhone.",
                        symbol: "rectangle.dashed.badge.record",
                        family: .rose
                    ) {
                        control(granted: model.screenCapture, action: model.openScreenCapture)
                    }
                }
                footer
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 28)
            .padding(.top, SettingsStyle.titleBarZone)
            .padding(.bottom, 24)
            ToshWindowControls(kinds: [.close])
        }
        .frame(width: 520, height: 470)
        .environment(\.settingsAccent, ToshIconFamily.blue.color)
        .toshSurfaceMode(reduceTransparency: false, reducedMotion: false)
        .preferredColorScheme(.dark)
        .onAppear { model.startPolling() }
        .onDisappear { model.stopPolling() }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text("Welcome to SwitchinTosh")
                    .font(.system(size: 24, weight: .heavy))
                    .foregroundStyle(.white)
                Text(model.requiresScreenCapture
                     ? "Accessibility is required. Screen Recording adds thumbnails."
                     : "One permission before you can switch windows.")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(SettingsStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if model.allGranted {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(SettingsStyle.good)
                Text("Ready. Hold ⌘Tab to switch windows.")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("Open Settings, then turn SwitchinTosh on. This window updates by itself.")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(SettingsStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if model.accessibility && model.requiresScreenCapture && !model.screenCapture {
                    Button("Continue without thumbnails") {
                        SwitchPreferences.shared.showThumbnails = false
                        model.refresh()
                    }
                    .buttonStyle(SettingsPillButtonStyle(height: 28))
                }
            }
        }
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
