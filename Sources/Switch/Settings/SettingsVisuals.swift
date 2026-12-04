import SwiftUI

struct SettingsChoiceCard<Illustration: View>: View {
    let title: String
    let detail: String
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let illustration: Illustration
    @Environment(\.settingsAccent) private var accent
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                illustration
                    .frame(height: 104)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                        Spacer(minLength: 0)
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(selected ? accent : Color.white.opacity(0.28))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    Text(detail)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(SettingsStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background { SettingsCardBackground(radius: 22) }
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(selected ? accent : Color.clear, lineWidth: 2)
            }
            .scaleEffect(hovering && !selected ? 1.012 : 1)
        }
        .buttonStyle(SettingsPressStyle(scale: 0.97))
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.26, dampingFraction: 0.8), value: selected)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

struct MiniStage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.14, green: 0.26, blue: 0.78),
                    Color(red: 0.62, green: 0.20, blue: 0.62),
                    Color(red: 0.96, green: 0.50, blue: 0.26),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            content
        }
    }
}

private struct MiniBase<Content: View>: View {
    var radius: CGFloat = 14
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background { BlackGlassSurface(shape: shape, look: SwitchPreferences.BackgroundBlur.medium.look) }
            .clipShape(shape)
    }
}

private struct MiniTile: View {
    let hue: Double
    var selected = false

    var body: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(LinearGradient(
                colors: [Color(hue: hue, saturation: 0.55, brightness: 0.9), Color(hue: hue + 0.08, saturation: 0.65, brightness: 0.55)],
                startPoint: .top,
                endPoint: .bottom
            ))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(selected ? Color.white : Color.clear, lineWidth: 1.5))
    }
}

struct CaptureIllustration: View {
    var body: some View {
        MiniStage {
            MiniBase {
                HStack(spacing: 5) {
                    MiniTile(hue: 0.58, selected: true).frame(width: 42, height: 30)
                    MiniTile(hue: 0.08).frame(width: 42, height: 30)
                    MiniTile(hue: 0.38).frame(width: 42, height: 30)
                }
                .padding(10)
            }
        }
    }
}

struct HeadlessIllustration: View {
    var body: some View {
        MiniStage {
            MiniBase {
                VStack(spacing: 6) {
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(LinearGradient(colors: [Color(white: 0.98), Color(white: 0.74)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 44, height: 44)
                        HStack(spacing: 2) {
                            ToshTrafficLightOrb(kind: .close, diameter: 7)
                            ToshTrafficLightOrb(kind: .minimize, diameter: 7)
                            ToshTrafficLightOrb(kind: .zoom, diameter: 7)
                        }
                        .padding(3)
                    }
                    Capsule().fill(Color.white.opacity(0.25)).frame(width: 52, height: 7)
                }
                .padding(10)
            }
        }
    }
}

struct BentoIllustration: View {
    var body: some View {
        MiniStage {
            MiniBase {
                VStack(spacing: 4) {
                    HStack(spacing: 4) {
                        MiniTile(hue: 0.58, selected: true).frame(width: 64, height: 36)
                        MiniTile(hue: 0.08).frame(width: 40, height: 36)
                    }
                    HStack(spacing: 4) {
                        MiniTile(hue: 0.38).frame(width: 30, height: 20)
                        MiniTile(hue: 0.8).frame(width: 30, height: 20)
                        MiniTile(hue: 0.15).frame(width: 30, height: 20)
                        MiniTile(hue: 0.5).frame(width: 14, height: 20)
                    }
                }
                .padding(9)
            }
        }
    }
}

struct GridIllustration: View {
    var body: some View {
        MiniStage {
            MiniBase {
                VStack(spacing: 4) {
                    ForEach(0..<2, id: \.self) { row in
                        HStack(spacing: 4) {
                            ForEach(0..<3, id: \.self) { column in
                                MiniTile(hue: Double(row * 3 + column) * 0.14, selected: row == 0 && column == 0)
                                    .frame(width: 34, height: 26)
                            }
                        }
                    }
                }
                .padding(9)
            }
        }
    }
}

struct SettingsPickerStyleCards: View {
    @ObservedObject var prefs: SwitchPreferences

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            SettingsChoiceCard(
                title: PickerStyle.capture.label,
                detail: PickerStyle.capture.detail,
                selected: prefs.pickerStyle == .capture,
                action: { SwitchHaptics.tick(); prefs.pickerStyle = .capture }
            ) { CaptureIllustration() }
            SettingsChoiceCard(
                title: PickerStyle.headless.label,
                detail: PickerStyle.headless.detail,
                selected: prefs.pickerStyle == .headless,
                action: { SwitchHaptics.tick(); prefs.pickerStyle = .headless }
            ) { HeadlessIllustration() }
        }
    }
}

struct SettingsLayoutStyleCards: View {
    @ObservedObject var prefs: SwitchPreferences

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            SettingsChoiceCard(
                title: LayoutStyle.bento.label,
                detail: LayoutStyle.bento.detail,
                selected: prefs.layoutStyle == .bento,
                action: { SwitchHaptics.tick(); prefs.layoutStyle = .bento }
            ) { BentoIllustration() }
            SettingsChoiceCard(
                title: LayoutStyle.grid.label,
                detail: LayoutStyle.grid.detail,
                selected: prefs.layoutStyle == .grid,
                action: { SwitchHaptics.tick(); prefs.layoutStyle = .grid }
            ) { GridIllustration() }
        }
    }
}

struct SettingsResolutionPicker: View {
    @ObservedObject var prefs: SwitchPreferences
    @Environment(\.settingsAccent) private var accent

    private func density(_ resolution: CaptureResolution) -> (columns: Int, rows: Int) {
        switch resolution {
        case .low: (3, 2)
        case .standard: (5, 3)
        case .high: (8, 5)
        case .sharp: (12, 7)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ForEach(CaptureResolution.allCases) { resolution in
                    option(resolution)
                }
            }
            Text(prefs.captureResolution.detail)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(SettingsStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func option(_ resolution: CaptureResolution) -> some View {
        let selected = prefs.captureResolution == resolution
        let grid = density(resolution)
        return Button {
            SwitchHaptics.tick()
            prefs.captureResolution = resolution
        } label: {
            VStack(spacing: 8) {
                VStack(spacing: 3) {
                    ForEach(0..<grid.rows, id: \.self) { _ in
                        HStack(spacing: 3) {
                            ForEach(0..<grid.columns, id: \.self) { _ in
                                Circle()
                                    .fill(selected ? accent : Color.white.opacity(0.38))
                                    .frame(width: 140 / CGFloat(grid.columns) / 2.4, height: 140 / CGFloat(grid.columns) / 2.4)
                            }
                        }
                    }
                }
                .frame(height: 56)
                VStack(spacing: 1) {
                    Text(resolution.label)
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(.white)
                    Text("\(Int(resolution.maxSide)) px")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(SettingsStyle.secondary)
                }
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background { SettingsCardBackground(radius: 18) }
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(selected ? accent : Color.clear, lineWidth: 2)
            }
        }
        .buttonStyle(SettingsPressStyle(scale: 0.96))
        .animation(.spring(response: 0.26, dampingFraction: 0.8), value: selected)
        .accessibilityLabel("\(resolution.label), \(Int(resolution.maxSide)) pixels")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

struct SettingsCornerRow: View {
    @ObservedObject var prefs: SwitchPreferences
    @Environment(\.settingsAccent) private var accent

    var body: some View {
        HStack(spacing: 18) {
            MiniStage {
                MiniBase(radius: CGFloat(prefs.baseCornerRadius) * 0.5) {
                    HStack(spacing: 5) {
                        MiniTile(hue: 0.58, selected: true).frame(width: 34, height: 24)
                        MiniTile(hue: 0.08).frame(width: 34, height: 24)
                    }
                    .padding(12)
                }
            }
            .frame(width: 148, height: 84)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Corner roundness")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("\(Int(prefs.baseCornerRadius)) pt")
                        .font(.system(size: 12.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(SettingsStyle.secondary)
                }
                Slider(value: $prefs.baseCornerRadius, in: 12...48, step: 1)
                    .tint(accent)
                Text("How round the picker's base and launcher strip are.")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(SettingsStyle.secondary)
            }
        }
        .padding(14)
    }
}

struct SettingsWidgetCornerPicker: View {
    @ObservedObject var prefs: SwitchPreferences
    @Environment(\.settingsAccent) private var accent

    private func alignment(for corner: WidgetCorner) -> Alignment {
        switch corner {
        case .topLeft: .topLeading
        case .topRight: .topTrailing
        case .bottomLeft: .bottomLeading
        case .bottomRight: .bottomTrailing
        }
    }

    var body: some View {
        HStack(spacing: 18) {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.14, green: 0.26, blue: 0.78),
                        Color(red: 0.62, green: 0.20, blue: 0.62),
                        Color(red: 0.96, green: 0.50, blue: 0.26),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                ForEach(WidgetCorner.allCases) { corner in
                    spot(corner)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment(for: corner))
                        .padding(8)
                }
            }
            .frame(width: 168, height: 104)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            VStack(alignment: .leading, spacing: 6) {
                Text("Dock corner")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                Text("Where the widget docks. Drag or resize it afterwards and it remembers; Reset position puts it back.")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(SettingsStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Reset position") {
                    prefs.widgetFrameString = ""
                }
                .buttonStyle(SettingsPillButtonStyle(height: 28))
            }
            Spacer(minLength: 0)
        }
        .padding(14)
    }

    private func spot(_ corner: WidgetCorner) -> some View {
        let selected = prefs.widgetCorner == corner
        return Button {
            SwitchHaptics.tick()
            prefs.widgetFrameString = ""
            prefs.widgetCorner = corner
        } label: {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(selected ? accent : Color.white.opacity(0.22))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(selected ? 0.9 : 0.35), lineWidth: 1))
                .frame(width: 30, height: 42)
                .shadow(color: .black.opacity(selected ? 0.3 : 0), radius: 4, y: 2)
        }
        .buttonStyle(SettingsPressStyle(scale: 0.9))
        .animation(.spring(response: 0.26, dampingFraction: 0.8), value: selected)
        .accessibilityLabel(corner.label)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
