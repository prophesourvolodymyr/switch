import AppKit
import SwiftUI

enum SettingsStyle {
    static let card = Color.white.opacity(0.055)
    static let sunken = Color.black.opacity(0.30)
    static let hairline = Color.white.opacity(0.07)
    static let secondary = Color.white.opacity(0.56)
    static let tertiary = Color.white.opacity(0.46)
    static let danger = SwitchTheme.Palette.destructive
    static let good = SwitchTheme.Palette.positive
    static let attention = Color(red: 1.0, green: 0.62, blue: 0.04)

    static let cardRadius: CGFloat = 24
    static let heroRadius: CGFloat = 28
    static let rowHeight: CGFloat = 56
    static let rowTile: CGFloat = 34
    static let rowInset: CGFloat = 14
    static let dividerInset: CGFloat = 60
    static let margin: CGFloat = 30
    static let sectionSpacing: CGFloat = 22
    static let titleBarZone: CGFloat = 46
    static let toggleLeading: CGFloat = 84
    static let toggleSize: CGFloat = 30
    static let sidebarInset: CGFloat = 10
    static let sidebarRadius: CGFloat = 24
    static let contentWidth: CGFloat = 720
}

enum SettingsMotion {
    static let down = Animation.spring(response: 0.18, dampingFraction: 0.82)
    static let up = Animation.spring(response: 0.32, dampingFraction: 0.62)
    static let morph = Animation.spring(response: 0.34, dampingFraction: 0.74)
    static let press = SwitchTheme.Motion.press
    static let fade = SwitchTheme.Motion.fade
    static let reducedFade = SwitchTheme.Motion.reducedFade
}

private struct SettingsAccentKey: EnvironmentKey {
    static let defaultValue = Color(red: 0.04, green: 0.52, blue: 1.0)
}

extension EnvironmentValues {
    var settingsAccent: Color {
        get { self[SettingsAccentKey.self] }
        set { self[SettingsAccentKey.self] = newValue }
    }
}

struct SettingsPressStyle: ButtonStyle {
    var scale: CGFloat = 0.95
    @Environment(\.toshSurfaceMode) private var mode

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !mode.reduceMotion ? scale : 1)
            .animation(
                mode.reduceMotion ? SettingsMotion.reducedFade : (configuration.isPressed ? SettingsMotion.down : SettingsMotion.up),
                value: configuration.isPressed
            )
    }
}

struct SettingsPillButtonStyle: ButtonStyle {
    var prominent = false
    var destructive = false
    var height: CGFloat = 30
    @Environment(\.settingsAccent) private var accent
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.toshSurfaceMode) private var mode

    func makeBody(configuration: Configuration) -> some View {
        let tint: Color? = destructive ? SettingsStyle.danger.opacity(0.55) : (prominent ? accent.opacity(0.7) : nil)
        let fallback: Color = destructive ? SettingsStyle.danger.opacity(0.9) : (prominent ? accent : Color.white.opacity(0.12))
        configuration.label
            .font(.system(size: 12.5, weight: .bold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 14)
            .frame(height: height)
            .toshGlass(in: Capsule(), tint: tint, interactive: true, fallback: fallback)
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed && !mode.reduceMotion ? 0.95 : 1)
            .animation(mode.reduceMotion ? SettingsMotion.reducedFade : SettingsMotion.press, value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

struct SettingsCardBackground: View {
    var radius: CGFloat = SettingsStyle.cardRadius
    var glow: Color?
    @Environment(\.toshSurfaceMode) private var mode
    @ObservedObject private var prefs = SwitchPreferences.shared

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            surface(shape)
            if let glow {
                shape.fill(RadialGradient(colors: [glow.opacity(0.26), .clear], center: .topLeading, startRadius: 0, endRadius: 280))
            }
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(mode.increasedContrast ? 0.34 : 0.30),
                        Color.white.opacity(mode.increasedContrast ? 0.34 : 0.06),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: mode.increasedContrast ? 2 : 1
            )
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func surface(_ shape: RoundedRectangle) -> some View {
        if mode.isOpaque {
            shape.fill(Color.white.opacity(0.08))
        } else if !prefs.glassCards {
            shape.fill(SettingsStyle.card)
        } else if #available(macOS 26.0, *) {
            Color.clear.glassEffect(prefs.cardGlass.glass.tint(Color.white.opacity(prefs.cardGlassTint)), in: shape)
        } else {
            shape.fill(SettingsStyle.card)
        }
    }
}

extension View {
    func settingsCard(radius: CGFloat = SettingsStyle.cardRadius, glow: Color? = nil) -> some View {
        background(SettingsCardBackground(radius: radius, glow: glow))
    }
}

struct SettingsInfoButton: View {
    let text: String
    @State private var isShown = false

    var body: some View {
        Button { isShown.toggle() } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isShown ? Color.white : SettingsStyle.secondary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(SettingsPressStyle(scale: 0.88))
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            Text(text)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.88))
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 236, alignment: .leading)
                .padding(14)
        }
        .accessibilityLabel("More info")
        .accessibilityHint(text)
    }
}

struct SettingsSectionTitle<Accessory: View>: View {
    let title: String
    var info: String?
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            if let info { SettingsInfoButton(text: info) }
            Spacer(minLength: 8)
            accessory
        }
        .frame(minHeight: 28)
        .padding(.horizontal, 2)
    }
}

struct SettingsSection<Content: View, Accessory: View>: View {
    var title: String?
    var info: String?
    var footer: String?
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                SettingsSectionTitle(title: title, info: info) { accessory }
            }
            content
            if let footer {
                Text(footer)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(SettingsStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }
}

extension SettingsSection where Accessory == EmptyView {
    init(title: String? = nil, info: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, info: info, footer: footer, accessory: { EmptyView() }, content: content)
    }
}

struct SettingsGroup<Content: View, Accessory: View>: View {
    var title: String?
    var info: String?
    var footer: String?
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        SettingsSection(title: title, info: info, footer: footer, accessory: { accessory }) {
            VStack(spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .settingsCard()
        }
    }
}

extension SettingsGroup where Accessory == EmptyView {
    init(title: String? = nil, info: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, info: info, footer: footer, accessory: { EmptyView() }, content: content)
    }
}

struct SettingsDivider: View {
    var inset: CGFloat = SettingsStyle.dividerInset

    var body: some View {
        Rectangle()
            .fill(SettingsStyle.hairline)
            .frame(height: 1)
            .padding(.leading, inset)
    }
}

struct SettingsRow<Trailing: View>: View {
    let title: String
    var detail: String?
    var symbol: String?
    var family: ToshIconFamily = .blue
    var info: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            if let symbol {
                ToshAppIcon(symbol: symbol, family: family, size: SettingsStyle.rowTile)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let info { SettingsInfoButton(text: info) }
                }
                if let detail {
                    Text(detail)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(SettingsStyle.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, SettingsStyle.rowInset)
        .padding(.vertical, 8)
        .frame(minHeight: SettingsStyle.rowHeight)
        .accessibilityElement(children: .contain)
    }
}

struct SettingsToggleRow: View {
    let title: String
    var detail: String?
    var symbol: String?
    var family: ToshIconFamily = .blue
    var info: String?
    @Binding var isOn: Bool
    @Environment(\.settingsAccent) private var accent

    var body: some View {
        SettingsRow(title: title, detail: detail, symbol: symbol, family: family, info: info) {
            Toggle(title, isOn: Binding(get: { isOn }, set: { newValue in
                SwitchHaptics.tick()
                isOn = newValue
            }))
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(accent)
        }
    }
}

struct SettingsSliderRow: View {
    let title: String
    var symbol: String?
    var family: ToshIconFamily = .blue
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0.05
    let valueText: String
    @Environment(\.settingsAccent) private var accent

    var body: some View {
        SettingsRow(title: title, symbol: symbol, family: family) {
            HStack(spacing: 10) {
                Slider(value: $value, in: range, step: step)
                    .tint(accent)
                    .frame(width: 170)
                Text(valueText)
                    .font(.system(size: 12.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(SettingsStyle.secondary)
                    .frame(width: 56, alignment: .trailing)
            }
        }
    }
}

struct SettingsNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(SettingsStyle.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SettingsStatusCard<Trailing: View, Footer: View>: View {
    let symbol: String
    var family: ToshIconFamily = .blue
    let title: String
    var value: String?
    var info: String?
    var isActive = true
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                ToshAppIcon(symbol: symbol, family: family, size: 64)
                    .saturation(isActive ? 1 : 0.1)
                    .opacity(isActive ? 1 : 0.6)
                    .background {
                        Circle()
                            .fill(family.color.opacity(isActive ? 0.34 : 0))
                            .blur(radius: 18)
                            .frame(width: 64, height: 64)
                    }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Text(title)
                            .font(.system(size: 23, weight: .heavy))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let info { SettingsInfoButton(text: info) }
                    }
                    if let value {
                        Text(value)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(SettingsStyle.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                trailing
            }
            footer
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsCard(radius: SettingsStyle.heroRadius, glow: isActive ? family.color : nil)
        .animation(SettingsMotion.morph, value: isActive)
        .accessibilityElement(children: .contain)
    }
}

extension SettingsStatusCard where Footer == EmptyView {
    init(
        symbol: String,
        family: ToshIconFamily = .blue,
        title: String,
        value: String? = nil,
        info: String? = nil,
        isActive: Bool = true,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.init(symbol: symbol, family: family, title: title, value: value, info: info, isActive: isActive, trailing: trailing, footer: { EmptyView() })
    }
}

struct SettingsChip: View {
    let label: String
    var symbol: String?
    var tint: Color = Color.white

    var body: some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .heavy))
            }
            Text(label)
                .font(.system(size: 12, weight: .bold))
                .lineLimit(1)
        }
        .foregroundStyle(tint == Color.white ? Color.white.opacity(0.82) : tint)
        .padding(.horizontal, 11)
        .frame(height: 28)
        .background(Capsule().fill(tint == Color.white ? Color.white.opacity(0.09) : tint.opacity(0.16)))
        .accessibilityElement(children: .combine)
    }
}

struct SettingsPillPicker<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String
    var symbol: ((Value) -> String)?
    @Namespace private var highlight
    @Environment(\.toshSurfaceMode) private var mode
    @State private var stretch = false

    private var reduceMotion: Bool { mode.reduceMotion }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    guard !isSelected else { return }
                    SwitchHaptics.tick()
                    withAnimation(reduceMotion ? SettingsMotion.reducedFade : SettingsMotion.morph) {
                        selection = option
                    }
                    pulse()
                } label: {
                    HStack(spacing: 7) {
                        if let symbol {
                            Image(systemName: symbol(option))
                                .font(.system(size: 13, weight: .heavy))
                        }
                        Text(title(option))
                            .font(.system(size: 13, weight: .heavy))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.72))
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(LinearGradient(colors: [Color.white, Color.white.opacity(0.9)], startPoint: .top, endPoint: .bottom))
                                .shadow(color: Color.black.opacity(0.28), radius: 6, y: 2)
                                .matchedGeometryEffect(id: "pill", in: highlight)
                                .scaleEffect(x: stretch ? 1.1 : 1, y: stretch ? 0.9 : 1)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(SettingsPressStyle(scale: 0.96))
                .accessibilityLabel(title(option))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(SettingsStyle.sunken))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
    }

    private func pulse() {
        guard !reduceMotion else { return }
        withAnimation(SettingsMotion.down) { stretch = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            withAnimation(SettingsMotion.up) { stretch = false }
        }
    }
}

struct SettingsMenuPicker<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { option in
                Button {
                    SwitchHaptics.tick()
                    selection = option
                } label: {
                    if option == selection {
                        Label(title(option), systemImage: "checkmark")
                    } else {
                        Text(title(option))
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(title(selection))
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9.5, weight: .heavy))
            }
            .foregroundStyle(Color.white.opacity(0.9))
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Capsule().fill(SettingsStyle.sunken))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            .contentShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityValue(title(selection))
    }
}

struct SettingsEmptyState: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(SettingsStyle.tertiary)
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
            Text(detail)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(SettingsStyle.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
        .settingsCard()
        .accessibilityElement(children: .combine)
    }
}
