import AppKit
import SwiftUI

struct AboutSettingsContent: View {
    var body: some View {
        VStack(alignment: .leading, spacing: SettingsStyle.sectionSpacing) {
            SettingsStatusCard(
                symbol: "rectangle.on.rectangle",
                family: .blue,
                title: "SwitchinTosh",
                value: "Version \(BuildInfo.versionLine)",
                trailing: { EmptyView() },
                footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("The Mac host for the Tosh iPhone remote: a keyboard-driven window switcher with installable control apps.")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.82))
                            .fixedSize(horizontal: false, vertical: true)
                        if let stamp = BuildInfo.stamp {
                            Text(stamp)
                                .font(SwitchTheme.Typography.code(11))
                                .foregroundStyle(SettingsStyle.tertiary)
                                .textSelection(.enabled)
                        }
                    }
                }
            )

            SettingsGroup(title: "Links") {
                linkRow(
                    title: "Source",
                    detail: "github.com/prophesourvolodymyr/switch",
                    symbol: "chevron.left.forwardslash.chevron.right",
                    family: .indigo,
                    url: "https://github.com/prophesourvolodymyr/switch"
                )
                SettingsDivider()
                linkRow(
                    title: "Upstream Switch",
                    detail: "github.com/Sanyam-G/switch",
                    symbol: "arrow.triangle.branch",
                    family: .graphite,
                    url: "https://github.com/Sanyam-G/switch"
                )
                SettingsDivider()
                linkRow(
                    title: "License",
                    detail: "Functional Source License 1.1, MIT future license",
                    symbol: "doc.text",
                    family: .amber,
                    url: "https://fsl.software"
                )
            }

            SettingsNote(text: "Built on Switch by Sanyam Garg, © 2026, under the Functional Source License (FSL-1.1-MIT).")
        }
    }

    private func linkRow(title: String, detail: String, symbol: String, family: ToshIconFamily, url: String) -> some View {
        SettingsRow(title: title, detail: detail, symbol: symbol, family: family) {
            Button("Open") {
                if let target = URL(string: url) { NSWorkspace.shared.open(target) }
            }
            .buttonStyle(SettingsPillButtonStyle(height: 28))
        }
    }
}
