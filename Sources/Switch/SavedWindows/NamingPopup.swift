import SwiftUI

struct SelectedCardFrameKey: PreferenceKey {
    static var defaultValue: CGRect? { nil }

    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        value = value ?? nextValue()
    }
}

enum NamingLayout {
    static let headerHeight: CGFloat = 20
    static let fieldHeight: CGFloat = 46
    static let footerHeight: CGFloat = 16
    static let gap: CGFloat = 14
    static let padding: CGFloat = 18

    static func width(panel: CGSize) -> CGFloat {
        max(280, min(460, panel.width - 40))
    }

    static func cardHeight(panel: CGSize) -> CGFloat {
        let chrome = padding * 2 + headerHeight + fieldHeight + footerHeight + gap * 3
        return max(80, min(150, panel.height - chrome - 24))
    }

    static func size(panel: CGSize) -> CGSize {
        let chrome = padding * 2 + headerHeight + fieldHeight + footerHeight + gap * 3
        return CGSize(width: width(panel: panel), height: chrome + cardHeight(panel: panel))
    }

    static func popupFrame(panel: CGSize) -> CGRect {
        let size = size(panel: panel)
        return CGRect(x: (panel.width - size.width) / 2, y: (panel.height - size.height) / 2, width: size.width, height: size.height)
    }

    static func slotFrame(panel: CGSize) -> CGRect {
        let popup = popupFrame(panel: panel)
        return CGRect(
            x: popup.minX + padding,
            y: popup.minY + padding + headerHeight + gap,
            width: popup.width - padding * 2,
            height: cardHeight(panel: panel)
        )
    }
}

struct NamingPopup: View {
    @EnvironmentObject var model: SwitchModel
    @ObservedObject private var prefs = SwitchPreferences.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landed = false

    let session: NamingSession

    private var animated: Bool { !prefs.effectiveDisableAnimations && !reduceMotion }

    private var panel: CGSize { model.panelSize }

    private var kindWord: String {
        switch session.draft.kind {
        case .app: "app"
        case .website: "website"
        case .project: "project"
        }
    }

    var body: some View {
        let popup = NamingLayout.popupFrame(panel: panel)
        let slot = NamingLayout.slotFrame(panel: panel)
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        ZStack(alignment: .topLeading) {
            Color.black.opacity(landed ? 0.38 : 0)
                .contentShape(Rectangle())
                .onTapGesture { model.cancelNaming() }
            container(popup: popup, shape: shape)
            flyingCard(slot: slot)
        }
        .frame(width: panel.width, height: panel.height, alignment: .topLeading)
        .onAppear {
            if animated {
                withAnimation(.spring(response: 0.46, dampingFraction: 0.82)) { landed = true }
            } else {
                landed = true
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Name this \(kindWord)")
    }

    private func container(popup: CGRect, shape: RoundedRectangle) -> some View {
        VStack(alignment: .leading, spacing: NamingLayout.gap) {
            header
            Color.clear.frame(height: NamingLayout.cardHeight(panel: panel))
            field
            footer
        }
        .padding(NamingLayout.padding)
        .frame(width: popup.width, height: popup.height, alignment: .topLeading)
        .background {
            BlackGlassSurface(
                shape: shape,
                hold: 0,
                featherEnd: 1.0,
                tint: Color.black.opacity(0.22),
                edge: .bottom,
                readability: 0,
                forceOpaque: prefs.effectiveGlassBase == .solid,
                frosted: prefs.effectiveGlassBase == .frosted,
                strength: 0.8
            )
        }
        .clipShape(shape)
        .opacity(landed ? 1 : 0)
        .scaleEffect(landed ? 1 : 0.94)
        .offset(x: popup.minX, y: popup.minY)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: session.draft.kind.symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(prefs.accent.color)
            Text(session.existingID == nil ? "Name this \(kindWord)" : "Rename this \(kindWord)")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            Text(summary)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(height: NamingLayout.headerHeight)
    }

    private var summary: String {
        switch session.draft.kind {
        case .app: session.draft.appName
        case .website: SiteURL.parts(session.draft.url ?? "")?.host ?? session.draft.title
        case .project: session.draft.path.map { PathText.abbreviated($0) } ?? session.draft.appName
        }
    }

    private func nameChip(_ name: String) -> some View {
        let accent = prefs.accent.color
        return Text(name)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Color.white)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(accent.opacity(0.42)))
            .overlay(Capsule().strokeBorder(accent.opacity(0.7), lineWidth: 1))
    }

    private var typingArea: some View {
        HStack(spacing: 1.5) {
            Text(session.text)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .fixedSize()
            SearchCaret(
                color: prefs.accent.color,
                blinks: !prefs.effectiveDisableAnimations,
                text: session.text + String(session.names.count),
                height: 22
            )
            if session.names.isEmpty && session.text.isEmpty {
                Text("a short name, like gh")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.4))
                    .lineLimit(1)
                    .padding(.leading, 4)
            }
        }
    }

    private var chipsRow: some View {
        HStack(spacing: 6) {
            ForEach(Array(session.names.enumerated()), id: \.offset) { entry in
                nameChip(entry.element)
            }
            typingArea
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
    }

    private var field: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let spoken = (session.names + [session.text]).filter { !$0.isEmpty }.joined(separator: ", ")
        return HStack(spacing: 6) {
            Image(systemName: "tag")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.6))
            chipsRow
        }
        .padding(.horizontal, 14)
        .frame(height: NamingLayout.fieldHeight)
        .background(shape.fill(Color.white.opacity(0.1)))
        .overlay(shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Names")
        .accessibilityValue(spoken)
    }

    private var footer: some View {
        Group {
            if let note = session.note {
                Text(note)
                    .foregroundStyle(Color.orange.opacity(0.95))
            } else {
                Text("Return adds a name  ·  Return again saves  ·  Esc cancels")
                    .foregroundStyle(Color.white.opacity(0.5))
            }
        }
        .font(.system(size: 11.5, weight: .medium))
        .lineLimit(1)
        .frame(height: NamingLayout.footerHeight, alignment: .leading)
    }

    private func flyingCard(slot: CGRect) -> some View {
        let start = session.origin ?? slot.insetBy(dx: slot.width * 0.08, dy: slot.height * 0.08)
        let frame = landed ? slot : start
        return NamingCard(session: session)
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
            .opacity(session.origin == nil && !landed ? 0 : 1)
            .allowsHitTesting(false)
    }
}

struct NamingCard: View {
    @ObservedObject private var prefs = SwitchPreferences.shared
    let session: NamingSession

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let icon = AppIcons.icon(bundleID: session.draft.bundleID, pid: 0)
        ZStack(alignment: .bottomLeading) {
            Color.black.opacity(0.3)
            if session.imageIsCapture, let image = session.image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 68, height: 68)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack(spacing: 8) {
                if let icon {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 26, height: 26)
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                }
                Text(session.draft.title.isEmpty ? session.draft.appName : session.draft.title)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.black.opacity(0.55)))
            .padding(10)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(prefs.accent.color, lineWidth: 1.5))
        .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
    }
}

struct SavedToast: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.green)
            Text(text)
                .lineLimit(1)
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Capsule().fill(Color.black.opacity(0.78)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
    }
}

struct SuggestionList: View {
    @EnvironmentObject var model: SwitchModel
    @ObservedObject private var prefs = SwitchPreferences.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: String?

    private var animated: Bool { !prefs.effectiveDisableAnimations && !reduceMotion }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 12, weight: .semibold))
                Text("Closed projects matching “\(model.filterText)”")
                    .font(.system(size: 12.5, weight: .bold))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 6) {
                    ForEach(Array(model.suggestions.enumerated()), id: \.element.id) { index, record in
                        row(record, index: index)
                    }
                }
                .padding(.vertical, 1)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func row(_ record: ProjectRecord, index: Int) -> some View {
        let selected = index == model.suggestionSelected
        let isHovered = hovered == record.id
        let radius = min(CGFloat(prefs.cardCornerRadius), 20)
        let icon = AppIcons.icon(bundleID: record.bundleID, pid: 0)
        return HStack(spacing: 12) {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 34, height: 34)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(record.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text("\(record.abbreviatedPath)  ·  \(record.appName)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text("Reopen  ⏎")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(selected ? Color.white : Color.white.opacity(0.6))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(selected ? prefs.accent.color.opacity(0.6) : Color.white.opacity(0.1)))
        }
        .padding(.horizontal, 12)
        .frame(height: 54)
        .frame(maxWidth: .infinity)
        .background { ToshCardGlass(shape: RoundedRectangle(cornerRadius: radius, style: .continuous)) }
        .modifier(SelectionChrome(selected: selected, hovered: isHovered, cornerRadius: radius, accent: prefs.accent.color, animated: animated))
        .contentShape(Rectangle())
        .onHover { inside in
            hovered = inside ? record.id : (hovered == record.id ? nil : hovered)
            if inside, !prefs.disableMouse, model.suggestionSelected != index { model.suggestionSelected = index }
        }
        .onTapGesture {
            guard !prefs.disableMouse else { return }
            model.openSuggestion(index)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Reopen \(record.name) in \(record.appName)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
