import AppKit
import SwiftUI

enum LivePreviewLayout {
    static let cornerRadius: CGFloat = 34
    static let inset: CGFloat = 10
    static let titleHeight: CGFloat = 34
    static let minimumLongSide: CGFloat = 360
    static let minimumRegionSide: CGFloat = 120
    static let maximumStreamSide: CGFloat = 2560

    static var videoCornerRadius: CGFloat { cornerRadius - inset }

    static func panelFrame(in region: NSRect, windowSize: CGSize) -> NSRect {
        let chrome = NSSize(width: inset * 2, height: inset + titleHeight)
        let available = NSSize(
            width: max((region.width - chrome.width).rounded(.down), 1),
            height: max((region.height - chrome.height).rounded(.down), 1)
        )
        let source = NSSize(width: max(windowSize.width, 1), height: max(windowSize.height, 1))
        let fit = min(available.width / source.width, available.height / source.height)
        let floorScale = min(fit, minimumLongSide / max(source.width, source.height))
        let scale = max(min(fit, 1), floorScale)
        let video = NSSize(
            width: min(max((source.width * scale).rounded(.down), 1), available.width),
            height: min(max((source.height * scale).rounded(.down), 1), available.height)
        )
        let size = NSSize(width: video.width + chrome.width, height: video.height + chrome.height)
        return NSRect(
            x: region.minX + ((region.width - size.width) / 2).rounded(.down),
            y: region.minY + ((region.height - size.height) / 2).rounded(.down),
            width: size.width,
            height: size.height
        )
    }

    static func videoRect(in bounds: NSRect) -> NSRect {
        NSRect(
            x: bounds.minX + inset,
            y: bounds.minY + titleHeight,
            width: max(bounds.width - inset * 2, 0),
            height: max(bounds.height - titleHeight - inset, 0)
        )
    }

    static func videoSize(forPanel size: CGSize) -> CGSize {
        videoRect(in: NSRect(origin: .zero, size: size)).size
    }

    static func streamSize(video: CGSize, scale: CGFloat) -> CGSize {
        let backing = max(scale, 1)
        var width = video.width * backing
        var height = video.height * backing
        let longSide = max(width, height)
        if longSide > maximumStreamSide {
            let ratio = maximumStreamSide / longSide
            width *= ratio
            height *= ratio
        }
        return CGSize(width: max(width.rounded(), 16), height: max(height.rounded(), 16))
    }
}

@MainActor
final class LivePreviewChromeModel: ObservableObject {
    @Published var appName = ""
    @Published var title = ""
    @Published var animatesChanges = true
}

private struct LivePreviewTitleStrip: View {
    let appName: String
    let title: String

    var body: some View {
        HStack(spacing: 7) {
            Text(appName)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.94))
                .lineLimit(1)
                .layoutPriority(1)
            if !title.isEmpty {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity)
    }
}

struct LivePreviewChromeView: View {
    @ObservedObject var model: LivePreviewChromeModel
    @ObservedObject private var prefs = SwitchPreferences.shared

    var body: some View {
        ZStack(alignment: .bottom) {
            BlackGlassSurface(
                shape: RoundedRectangle(cornerRadius: LivePreviewLayout.cornerRadius, style: .continuous),
                forceOpaque: prefs.glassBase == .solid,
                frostedRadius: prefs.glassBase == .frosted ? LivePreviewLayout.cornerRadius : nil
            )
            LivePreviewTitleStrip(appName: model.appName, title: model.title)
                .frame(height: LivePreviewLayout.titleHeight)
                .contentTransition(.opacity)
                .animation(model.animatesChanges ? .easeOut(duration: 0.12) : nil, value: model.title)
        }
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

final class LivePreviewFrameView: NSView {
    var owner = 0

    var frameLayer: CALayer {
        guard let layer else { preconditionFailure("LivePreviewFrameView is layer-backed") }
        return layer
    }

    override var wantsUpdateLayer: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        alphaValue = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func makeBackingLayer() -> CALayer {
        let layer = CALayer()
        layer.contentsGravity = .resizeAspect
        layer.isOpaque = false
        return layer
    }
}

final class LivePreviewRootView: NSView {
    let model: LivePreviewChromeModel
    let slots: [LivePreviewFrameView]
    private let chrome: NSHostingView<LivePreviewChromeView>
    private let videoHost = NSView()

    override init(frame frameRect: NSRect) {
        let model = LivePreviewChromeModel()
        self.model = model
        slots = [LivePreviewFrameView(), LivePreviewFrameView()]
        chrome = NSHostingView(rootView: LivePreviewChromeView(model: model))
        super.init(frame: frameRect)
        wantsLayer = true
        autoresizesSubviews = false
        chrome.sizingOptions = []
        addSubview(chrome)
        configureVideoHost()
        addSubview(videoHost)
        slots.forEach { videoHost.addSubview($0) }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func layout() {
        super.layout()
        chrome.frame = bounds
        videoHost.frame = LivePreviewLayout.videoRect(in: bounds)
        slots.forEach { $0.frame = videoHost.bounds }
    }

    func setLabel(appName: String, title: String, animated: Bool) {
        model.animatesChanges = animated
        model.appName = appName
        model.title = title
        setAccessibilityLabel(title.isEmpty ? "Live preview of \(appName)" : "Live preview of \(appName), \(title)")
    }

    private func configureVideoHost() {
        videoHost.wantsLayer = true
        videoHost.layer?.cornerRadius = LivePreviewLayout.videoCornerRadius
        videoHost.layer?.cornerCurve = .continuous
        videoHost.layer?.masksToBounds = true
        videoHost.layer?.borderWidth = 0.5
        videoHost.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
    }
}

final class LivePreviewPanel: NSPanel {
    let root: LivePreviewRootView

    init() {
        let root = LivePreviewRootView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        self.root = root
        super.init(
            contentRect: root.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        ignoresMouseEvents = true
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
        alphaValue = 0
        contentView = root
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
