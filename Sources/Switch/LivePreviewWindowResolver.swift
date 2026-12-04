import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit

struct LivePreviewWindowProbe {
    let size: CGSize
    let isShareable: Bool

    init?(windowID: CGWindowID) {
        guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], windowID) as? [[String: Any]],
              let info = list.first(where: { ($0[kCGWindowNumber as String] as? Int) == Int(windowID) }),
              let bounds = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }),
              bounds.width >= 1, bounds.height >= 1 else { return nil }
        size = bounds.size
        isShareable = (info[kCGWindowSharingState as String] as? Int) != 0
    }
}

actor LivePreviewWindowResolver {
    static let shared = LivePreviewWindowResolver()

    enum Scope {
        case onScreen
        case all
    }

    private static let timeToLive: CFAbsoluteTime = 10

    private var entries: [CGWindowID: (window: SCWindow, at: CFAbsoluteTime)] = [:]
    private var inFlight: [Scope: Task<SCShareableContent?, Never>] = [:]

    func window(for id: CGWindowID) async -> SCWindow? {
        if let hit = fresh(id) { return hit }
        for scope in [Scope.onScreen, .all] {
            await refresh(scope)
            if let hit = fresh(id) { return hit }
        }
        return nil
    }

    func invalidate() {
        entries = [:]
    }

    private func fresh(_ id: CGWindowID) -> SCWindow? {
        guard let entry = entries[id], CFAbsoluteTimeGetCurrent() - entry.at < Self.timeToLive else { return nil }
        return entry.window
    }

    private func refresh(_ scope: Scope) async {
        let task = inFlight[scope] ?? Task { await Self.fetch(scope) }
        inFlight[scope] = task
        let content = await task.value
        inFlight[scope] = nil
        guard let content else { return }
        merge(content.windows)
    }

    private func merge(_ windows: [SCWindow]) {
        let now = CFAbsoluteTimeGetCurrent()
        entries = entries.filter { now - $0.value.at < Self.timeToLive }
        for window in windows { entries[window.windowID] = (window, now) }
    }

    private static func fetch(_ scope: Scope) async -> SCShareableContent? {
        switch scope {
        case .onScreen: try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        case .all: try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        }
    }
}
