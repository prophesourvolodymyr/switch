import SwiftUI

struct LauncherStrip: View {
    @EnvironmentObject var model: SwitchModel
    @ObservedObject private var prefs = SwitchPreferences.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let iconSize: CGFloat = 38
    static let spacing: CGFloat = 12
    static let horizontalPadding: CGFloat = 20

    static func contentWidth(count: Int) -> CGFloat {
        CGFloat(count) * iconSize + CGFloat(max(count - 1, 0)) * spacing + horizontalPadding * 2
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: prefs.baseCornerRadius, style: .continuous)
        let apps = model.launcherApps
        HStack(spacing: Self.spacing) {
            ForEach(Array(apps.enumerated()), id: \.element.id) { index, app in
                LauncherIcon(
                    app: app,
                    focused: model.zone == .launcher && model.launcherSelected == index,
                    accent: prefs.accent.color,
                    animated: !reduceMotion && !prefs.disableAnimations
                ) {
                    model.launch(app)
                }
            }
        }
        .padding(.horizontal, Self.horizontalPadding)
        .frame(height: PickerLayout.launcherHeight)
        .fixedSize(horizontal: true, vertical: false)
        .background {
            BlackGlassSurface(
                shape: shape,
                hold: 0,
                featherEnd: 0.30,
                tint: Color.black.opacity(0.10),
                edge: .top,
                readability: 0,
                forceOpaque: prefs.glassBase == .solid,
                strength: 0.85,
                frostedRadius: prefs.glassBase == .frosted ? min(prefs.baseCornerRadius, PickerLayout.launcherHeight / 2) : nil
            )
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("App launcher")
    }
}

private struct LauncherIcon: View {
    let app: LauncherApp
    let focused: Bool
    let accent: Color
    let animated: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(nsImage: app.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: LauncherStrip.iconSize, height: LauncherStrip.iconSize)
                .scaleEffect(focused ? 1.16 : (hovered ? 1.08 : 1))
                .shadow(color: .black.opacity(focused ? 0.45 : 0.28), radius: focused ? 8 : 4, y: focused ? 4 : 2)
                .padding(5)
                .background {
                    if focused {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(accent.opacity(0.30))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(accent, lineWidth: 1.5))
                    } else if hovered {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.white.opacity(0.10))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(animated ? .spring(response: 0.20, dampingFraction: 0.82) : nil, value: focused)
        .animation(animated ? .easeOut(duration: 0.10) : nil, value: hovered)
        .accessibilityLabel(app.name)
        .accessibilityAddTraits(focused ? [.isButton, .isSelected] : .isButton)
    }
}
