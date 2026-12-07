import SwiftUI

struct PickerFlow: Layout {
    let frames: [CGRect]
    let size: CGSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, subview) in subviews.enumerated() where frames.indices.contains(index) {
            let frame = frames[index]
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: frame.width, height: frame.height)
            )
        }
    }
}

struct MarqueeText<Content: View>: View {
    let active: Bool
    @ViewBuilder let content: () -> Content
    @State private var contentWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var offset: CGFloat = 0

    private struct Drive: Hashable {
        let scrolls: Bool
        let travel: Int
    }

    private var travel: CGFloat { max(contentWidth - boxWidth, 0) }
    private var scrolls: Bool { active && travel > 1 }

    var body: some View {
        content()
            .hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) {
                if scrolls {
                    content()
                        .fixedSize()
                        .offset(x: -offset)
                } else {
                    content()
                }
            }
            .clipped()
        .mask { edgeMask }
        .background(alignment: .leading) {
            content()
                .fixedSize()
                .hidden()
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { contentWidth = $0 }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { boxWidth = $0 }
        .task(id: Drive(scrolls: scrolls, travel: Int(travel.rounded()))) { await run() }
    }

    @ViewBuilder
    private var edgeMask: some View {
        if scrolls {
            LinearGradient(
                stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: max(1 - 14 / max(boxWidth, 1), 0.5)),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        } else {
            Color.black
        }
    }

    private func run() async {
        offset = 0
        guard scrolls else { return }
        let distance = travel
        let seconds = Double(distance) / 34
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            withAnimation(.linear(duration: seconds)) { offset = distance }
            try? await Task.sleep(for: .seconds(seconds + 0.8))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.45)) { offset = 0 }
            try? await Task.sleep(for: .milliseconds(600))
        }
    }
}

struct TitlePill: View {
    let primary: String
    var secondary: String?
    var active = false
    var selected = false
    @ObservedObject private var prefs = SwitchPreferences.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let animates = active && !reduceMotion && !prefs.effectiveDisableAnimations
        titleLabel(animates: animates)
            .padding(.horizontal, prefs.titlePills ? 12 : 2)
            .frame(height: PickerLayout.tileTitleHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if prefs.titlePills { Capsule().fill(Color.black.opacity(0.58)) }
            }
            .overlay {
                if prefs.titlePills {
                    Capsule().strokeBorder(selected ? prefs.accent.color.opacity(0.8) : Color.white.opacity(0.16), lineWidth: 0.9)
                }
            }
    }

    @ViewBuilder
    private func titleLabel(animates: Bool) -> some View {
        if animates {
            MarqueeText(active: true) { label }
        } else {
            label
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipped()
        }
    }

    private var label: some View {
        let tail = (secondary?.isEmpty == false) ? "  ·  \(secondary ?? "")" : ""
        return (
            Text(primary)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.98))
                + Text(tail)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.62))
        )
        .lineLimit(1)
        .shadow(color: .black.opacity(prefs.titlePills ? 0 : 0.55), radius: 2, y: 1)
    }
}

struct PickerSectionHeader: View {
    let key: PickerSectionKey
    @ObservedObject private var prefs = SwitchPreferences.shared

    var body: some View {
        HStack(spacing: 8) {
            icon
            if let title = key.title {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .lineLimit(1)
            }
            if let detail = key.detail {
                Text(detail)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.56))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(height: PickerGridLayout.headerHeight)
        .shadow(color: .black.opacity(0.5), radius: 2.5, y: 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var icon: some View {
        switch key.icon {
        case .none:
            EmptyView()
        case .workspace(let isCurrent):
            Image(systemName: "macwindow.on.rectangle")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isCurrent ? prefs.accent.color : Color.white.opacity(0.66))
        case .fullscreen:
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.66))
        case .windowless:
            Image(systemName: "app.dashed")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.66))
        case .app(let bundleID, let pid):
            if let image = AppIcons.icon(bundleID: bundleID, pid: pid) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 17, height: 17)
            } else {
                Image(systemName: "macwindow")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.66))
            }
        }
    }
}
