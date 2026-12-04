import AppKit

struct PreviewSplit: Equatable {
    enum Side { case left, right }

    var baseFrame: NSRect
    var previewRegion: NSRect
    var baseSide: Side

    static func make(visibleFrame: NSRect, baseSize: CGSize, windowAspect: CGFloat, margin: CGFloat, gap: CGFloat) -> PreviewSplit {
        let screen = finiteRect(visibleFrame)
        let inset = min(max(finite(margin), 0), min(screen.width, screen.height) / 2)
        let inner = screen.insetBy(dx: inset, dy: inset)
        let spacing = max(finite(gap), 0)
        let base = NSSize(
            width: min(max(finite(baseSize.width), 0), inner.width),
            height: min(max(finite(baseSize.height), 0), inner.height)
        )
        let aspect = windowAspect.isFinite && windowAspect > 0 ? windowAspect : 1.6
        let left = split(.left, screen: screen, inner: inner, base: base, gap: spacing)
        let right = split(.right, screen: screen, inner: inner, base: base, gap: spacing)
        let tolerance = 1e-6 * max(1, left.fittedArea(aspect))
        return right.fittedArea(aspect) > left.fittedArea(aspect) + tolerance ? right : left
    }

    private static func split(_ side: Side, screen: NSRect, inner: NSRect, base: NSSize, gap: CGFloat) -> PreviewSplit {
        let baseX = side == .left ? inner.minX : inner.maxX - base.width
        let baseFrame = NSRect(x: baseX, y: screen.midY - base.height / 2, width: base.width, height: base.height)
        let regionX = side == .left ? min(baseFrame.maxX + gap, inner.maxX) : inner.minX
        let regionMaxX = side == .left ? inner.maxX : max(baseFrame.minX - gap, inner.minX)
        let region = NSRect(x: regionX, y: inner.minY, width: regionMaxX - regionX, height: inner.height)
        return PreviewSplit(baseFrame: baseFrame, previewRegion: region, baseSide: side)
    }

    private func fittedArea(_ aspect: CGFloat) -> CGFloat {
        let width = min(previewRegion.width, previewRegion.height * aspect)
        return width * width / aspect
    }

    private static func finite(_ value: CGFloat) -> CGFloat {
        value.isFinite ? value : 0
    }

    private static func finiteRect(_ rect: NSRect) -> NSRect {
        let standard = rect.standardized
        let values = [standard.origin.x, standard.origin.y, standard.width, standard.height]
        return values.allSatisfy(\.isFinite) ? standard : .zero
    }
}

private struct LivePreviewSession {
    let windowID: CGWindowID
    let generation: Int
    let windowSize: CGSize
    let scale: CGFloat
    let slot: Int
    let sink: LivePreviewFrameSink
    var region: NSRect
    var appName: String
    var title: String
    var pixelSize: CGSize
    var presented = false

    var panelFrame: NSRect {
        LivePreviewLayout.panelFrame(in: region, windowSize: windowSize)
    }

    var targetPixelSize: CGSize {
        LivePreviewLayout.streamSize(video: LivePreviewLayout.videoSize(forPanel: panelFrame.size), scale: scale)
    }
}

@MainActor
final class LivePreviewController {
    static let shared = LivePreviewController()

    var isShowing: Bool { session != nil }
    var onFailure: ((CGWindowID) -> Void)?
    var reducesMotion = false

    private let coordinator = LivePreviewStreamCoordinator()
    private var panel: LivePreviewPanel?
    private var session: LivePreviewSession?
    private var generation = 0
    private var isPresented = false
    private var frontSlot: Int?
    private var targetFrame = NSRect.zero
    private var resizeTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    private var motionReduced: Bool {
        reducesMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private init() {
        observeSystemEvents()
    }

    func show(windowID: CGWindowID, title: String, appName: String, region: NSRect, on screen: NSScreen) {
        if session?.windowID == windowID {
            retarget(title: title, appName: appName, region: region)
            return
        }
        guard Self.isUsable(region), CGPreflightScreenCaptureAccess(),
              let probe = LivePreviewWindowProbe(windowID: windowID), probe.isShareable else {
            refuse(windowID)
            return
        }
        begin(windowID: windowID, title: title, appName: appName, region: region, scale: screen.backingScaleFactor, windowSize: probe.size)
    }

    func update(region: NSRect) {
        guard var current = session, Self.isUsable(region) else { return }
        current.region = region
        session = current
        relayout(current)
    }

    func hide(animated: Bool = true) {
        teardownSession()
        dismiss(animated: animated)
    }

    private static func isUsable(_ region: NSRect) -> Bool {
        region.width >= LivePreviewLayout.minimumRegionSide && region.height >= LivePreviewLayout.minimumRegionSide
    }

    private func retarget(title: String, appName: String, region: NSRect) {
        guard var current = session, Self.isUsable(region) else { return }
        current.title = title
        current.appName = appName
        current.region = region
        session = current
        if current.presented || frontSlot == nil { applyChrome(current) }
        relayout(current)
    }

    private func begin(windowID: CGWindowID, title: String, appName: String, region: NSRect, scale: CGFloat, windowSize: CGSize) {
        teardownSession()
        let panel = readyPanel()
        let slot = frontSlot.map { 1 - $0 } ?? 0
        let token = generation
        let sink = LivePreviewFrameSink(layer: panel.root.slots[slot].frameLayer) { [weak self] in
            Task { @MainActor in self?.firstFrame(generation: token) }
        }
        var current = LivePreviewSession(
            windowID: windowID, generation: token, windowSize: windowSize, scale: scale, slot: slot, sink: sink,
            region: region, appName: appName, title: title, pixelSize: .zero
        )
        current.pixelSize = current.targetPixelSize
        session = current
        panel.root.slots[slot].owner = token
        if frontSlot == nil {
            applyChrome(current)
            present(frame: current.panelFrame)
        }
        coordinator.start(LivePreviewStreamRequest(
            windowID: windowID, generation: token, pixelSize: current.pixelSize, sink: sink,
            onEnded: { [weak self] failure in
                Task { @MainActor in self?.streamEnded(failure, generation: token) }
            }
        ))
    }

    private func firstFrame(generation token: Int) {
        guard var current = session, current.generation == token, !current.presented else { return }
        current.presented = true
        session = current
        applyChrome(current)
        move(to: current.panelFrame)
        crossfade(to: current.slot)
    }

    private func streamEnded(_ failure: LivePreviewFailure, generation token: Int) {
        guard let windowID = session?.windowID, session?.generation == token else { return }
        NSLog("Switch: live preview ended (\(failure))")
        hide()
        notifyFailure(windowID)
    }

    private func refuse(_ windowID: CGWindowID) {
        hide()
        notifyFailure(windowID)
    }

    private func interrupt() {
        guard let windowID = session?.windowID else { return }
        hide(animated: false)
        notifyFailure(windowID)
    }

    private func notifyFailure(_ windowID: CGWindowID) {
        let token = generation
        Task { @MainActor [weak self] in
            guard let self, self.generation == token else { return }
            self.onFailure?(windowID)
        }
    }

    private func teardownSession() {
        generation += 1
        resizeTask?.cancel()
        resizeTask = nil
        session?.sink.deactivate()
        session = nil
        coordinator.stop()
    }

    private func relayout(_ current: LivePreviewSession) {
        if current.presented || frontSlot == nil { move(to: current.panelFrame) }
        scheduleStreamResize(current)
    }

    private func scheduleStreamResize(_ current: LivePreviewSession) {
        let target = current.targetPixelSize
        guard abs(target.width - current.pixelSize.width) >= 2 || abs(target.height - current.pixelSize.height) >= 2 else { return }
        session?.pixelSize = target
        let token = current.generation
        resizeTask?.cancel()
        resizeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled, let self, self.session?.generation == token else { return }
            self.coordinator.resize(to: target, generation: token)
        }
    }

    private func applyChrome(_ current: LivePreviewSession) {
        panel?.root.setLabel(appName: current.appName, title: current.title, animated: !motionReduced)
    }

    private func readyPanel() -> LivePreviewPanel {
        if let panel { return panel }
        let created = LivePreviewPanel()
        panel = created
        return created
    }

    private func present(frame: NSRect) {
        let panel = readyPanel()
        targetFrame = frame
        guard !isPresented else {
            animate(panel, frame: frame, alpha: 1, duration: 0.18, timing: .easeInEaseOut)
            return
        }
        isPresented = true
        guard !motionReduced else {
            panel.setFrame(frame, display: true)
            panel.alphaValue = 1
            panel.orderFrontRegardless()
            return
        }
        panel.setFrame(frame.insetBy(dx: frame.width * 0.022, dy: frame.height * 0.022), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        animate(panel, frame: frame, alpha: 1, duration: 0.18, timing: .easeOut)
    }

    private func move(to frame: NSRect) {
        guard let panel, isPresented, frame != targetFrame else { return }
        targetFrame = frame
        animate(panel, frame: frame, alpha: nil, duration: 0.2, timing: .easeInEaseOut)
    }

    private func animate(_ panel: LivePreviewPanel, frame: NSRect?, alpha: CGFloat?, duration: TimeInterval, timing: CAMediaTimingFunctionName, completion: (@Sendable () -> Void)? = nil) {
        guard !motionReduced else {
            if let frame { panel.setFrame(frame, display: true) }
            if let alpha { panel.alphaValue = alpha }
            completion?()
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: timing)
            if let frame { panel.animator().setFrame(frame, display: true) }
            if let alpha { panel.animator().alphaValue = alpha }
        }, completionHandler: completion)
    }

    private func crossfade(to index: Int) {
        guard let root = panel?.root else { return }
        let incoming = root.slots[index]
        let outgoingIndex = frontSlot
        frontSlot = index
        guard let outgoingIndex, outgoingIndex != index else {
            fadeIn(incoming)
            return
        }
        let outgoing = root.slots[outgoingIndex]
        let owner = outgoing.owner
        guard !motionReduced else {
            incoming.alphaValue = 1
            retire(outgoing, owner: owner)
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            incoming.animator().alphaValue = 1
        }, completionHandler: { [weak self] in
            Task { @MainActor in self?.retire(outgoing, owner: owner) }
        })
    }

    private func fadeIn(_ view: LivePreviewFrameView) {
        guard !motionReduced else {
            view.alphaValue = 1
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            view.animator().alphaValue = 1
        }
    }

    private func retire(_ view: LivePreviewFrameView, owner: Int) {
        guard view.owner == owner else { return }
        view.alphaValue = 0
        view.frameLayer.contents = nil
    }

    private func dismiss(animated: Bool) {
        guard let panel, isPresented else { return }
        let token = generation
        guard animated, !motionReduced else {
            finishDismiss(token: token)
            return
        }
        animate(panel, frame: nil, alpha: 0, duration: 0.12, timing: .easeIn) { [weak self] in
            Task { @MainActor in self?.finishDismiss(token: token) }
        }
    }

    private func finishDismiss(token: Int) {
        guard generation == token, let panel else { return }
        panel.orderOut(nil)
        panel.alphaValue = 0
        isPresented = false
        targetFrame = .zero
        releaseFrames()
    }

    private func releaseFrames() {
        frontSlot = nil
        guard let root = panel?.root else { return }
        for slot in root.slots {
            slot.owner = 0
            slot.alphaValue = 0
            slot.frameLayer.contents = nil
        }
        root.setLabel(appName: "", title: "", animated: false)
    }

    private func observeSystemEvents() {
        let workspace = NSWorkspace.shared.notificationCenter
        let names = [
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.willSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ]
        observers = names.map { name in
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.interrupt() }
            }
        }
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.interrupt() }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.interrupt() }
        })
    }
}
