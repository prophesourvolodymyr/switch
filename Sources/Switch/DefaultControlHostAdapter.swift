import AppKit
import ApplicationServices
import SwitchinToshCore

@MainActor
final class DefaultControlHostAdapter {
    private let workspace: WorkspaceControlAdapter
    private let media: MediaControlAdapter
    private let clock: CoreClock
    private var windowsByTarget: [DefaultControlTargetID: WindowInfo] = [:]
    private var tabsByTarget: [DefaultControlTargetID: BrowserTab] = [:]
    private(set) var state: DefaultControlState

    init(
        workspace: WorkspaceControlAdapter? = nil,
        media: MediaControlAdapter? = nil,
        clock: CoreClock
    ) {
        self.workspace = workspace ?? MacWorkspaceControlAdapter()
        self.media = media ?? UnsupportedMediaControlAdapter()
        self.clock = clock
        self.state = DefaultControlState.unavailable(at: clock.now())
    }

    func refresh(completion: (() -> Void)? = nil) {
        if let snapshot = WindowStore.shared.current, snapshot.age < 1 {
            apply(snapshot: snapshot)
            completion?()
            return
        }
        WindowStore.shared.refresh { [weak self] snapshot in
            self?.apply(snapshot: snapshot)
            completion?()
        }
    }

    func perform(_ action: DefaultControlAction) throws -> DefaultControlActionResult {
        var selectedTargetID: DefaultControlTargetID?
        var workspaceState = state.workspace
        var playerState = state.player

        switch action.name {
        case .focusWindow:
            let target = try target(from: action.payload)
            guard let window = windowsByTarget[target] else { throw CoreError(code: .staleRequest) }
            guard WindowFocuser.focus(window) else { throw CoreError(code: .internalFailure) }
            selectedTargetID = target
        case .activateApp:
            let target = try target(from: action.payload)
            guard let window = windowsByTarget[target] else { throw CoreError(code: .staleRequest) }
            guard WindowFocuser.focus(window) else { throw CoreError(code: .internalFailure) }
            selectedTargetID = target
        case .activateBrowserTab:
            let target = try target(from: action.payload)
            guard let tab = tabsByTarget[target], BrowserTabs.activate(tab) else {
                throw CoreError(code: .staleRequest)
            }
            selectedTargetID = target
        case .previousWorkspace:
            workspaceState = try workspace.move(previous: true)
        case .nextWorkspace:
            workspaceState = try workspace.move(previous: false)
        case .playPause, .previousTrack, .nextTrack:
            playerState = try media.perform(action.name, adjustment: nil)
        case .adjustPlayer:
            guard case .adjustment(let value) = action.payload else {
                throw CoreError(code: .invalidInput)
            }
            playerState = try media.perform(action.name, adjustment: value)
        }

        let now = clock.now()
        state = try DefaultControlState(
            windows: state.windows,
            browserTabs: state.browserTabs,
            selectedTargetID: selectedTargetID ?? state.selectedTargetID,
            workspace: workspaceState,
            player: playerState,
            freshness: .current,
            observedAt: now
        )
        if action.name == .previousWorkspace || action.name == .nextWorkspace {
            WindowStore.shared.refresh { [weak self] snapshot in
                self?.apply(snapshot: snapshot)
            }
        }
        return try DefaultControlActionResult(
            action: action.name,
            targetID: selectedTargetID,
            state: state,
            confirmedAt: now
        )
    }

    private func apply(snapshot: WindowStore.Snapshot) {
        let ordered = orderedWindows(snapshot.windows)
        let browserSnapshot = BrowserTabs.snapshot(running: BrowserTabs.runningBundleIDs())
        let browserTabCounts = Dictionary(grouping: browserSnapshot, by: \.bundleID)
            .mapValues(\.count)
        var windowValues: [DefaultControlWindow] = []
        var targetMap: [DefaultControlTargetID: WindowInfo] = [:]
        for window in ordered {
            let target = targetID(seed: "window:\(window.id)")
            targetMap[target] = window
            let value = try? DefaultControlWindow(
                id: target,
                appName: window.appName,
                bundleIdentifier: window.bundleID,
                title: window.title,
                kind: window.isWindowless ? .windowlessApp : .window,
                isMinimized: window.isMinimized,
                isHidden: window.isHidden,
                isCrossWorkspace: window.isCrossSpace,
                workspaceLabel: window.spaceLabel,
                thumbnailAvailable: SwitchPreferences.shared.showThumbnails && CGPreflightScreenCaptureAccess(),
                browserTabCount: window.bundleID.flatMap { browserTabCounts[$0] } ?? 0
            )
            if let value { windowValues.append(value) }
        }
        windowsByTarget = targetMap

        let browserValues = browserSnapshot.compactMap { tab -> (DefaultControlBrowserTab, BrowserTab)? in
            let target = targetID(seed: "browser:\(tab.id)")
            let windowTarget = browserWindowTarget(for: tab, ordered: ordered, targetMap: targetMap)
            guard let value = try? DefaultControlBrowserTab(
                id: target,
                browserName: tab.browserName,
                title: tab.title,
                windowID: windowTarget
            ) else { return nil }
            return (value, tab)
        }
        tabsByTarget = Dictionary(uniqueKeysWithValues: browserValues.map { ($0.0.id, $0.1) })
        let tabs = browserValues.map(\.0)
        let selected = selectedWindowTarget(in: ordered, targetMap: targetMap)
        state = (try? DefaultControlState(
            windows: windowValues,
            browserTabs: tabs,
            selectedTargetID: selected,
            workspace: workspace.currentState(),
            player: media.currentState(),
            freshness: .current,
            observedAt: clock.now()
        )) ?? .unavailable(at: clock.now())
    }

    private func browserWindowTarget(
        for tab: BrowserTab,
        ordered: [WindowInfo],
        targetMap: [DefaultControlTargetID: WindowInfo]
    ) -> DefaultControlTargetID {
        let candidates = ordered.filter {
            !$0.isWindowless && $0.bundleID == tab.bundleID
        }
        let ordinal = max(tab.windowIndex - 1, 0)
        let window = candidates.indices.contains(ordinal) ? candidates[ordinal] : candidates.first
        if let window, let target = targetMap.first(where: { $0.value.id == window.id })?.key {
            return target
        }
        return targetID(seed: "window:\(tab.bundleID):\(tab.windowIndex)")
    }

    private func orderedWindows(_ snapshot: WindowEnumerator.FullSnapshot) -> [WindowInfo] {
        var active = snapshot.activeSpace
        var cross = snapshot.crossSpace
        if SwitchPreferences.shared.hideMinimizedWindows {
            active.removeAll { $0.isMinimized || $0.isHidden }
            cross.removeAll { $0.isMinimized || $0.isHidden }
        }
        if !SwitchPreferences.shared.showCrossSpace {
            cross.removeAll()
        }
        let activeFront = WindowMRU.mostRecent(in: active) ?? active.first
        var result: [WindowInfo]
        if SwitchPreferences.shared.staticOrder {
            let order = SwitchPreferences.shared.appOrder
            let rank: (String) -> Int = { order.firstIndex(of: $0) ?? Int.max }
            let stable: (WindowInfo, WindowInfo) -> Bool = {
                let left = rank($0.appName)
                let right = rank($1.appName)
                if left != right { return left < right }
                if $0.appName.localizedCaseInsensitiveCompare($1.appName) != .orderedSame {
                    return $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending
                }
                return $0.id < $1.id
            }
            result = active.sorted(by: stable) + cross.sorted(by: stable)
        } else if SwitchPreferences.shared.mruMixSpaces {
            result = WindowMRU.sorted(active + cross, frontmost: activeFront)
        } else {
            result = WindowMRU.sorted(active, frontmost: activeFront) + WindowMRU.sorted(cross, frontmost: nil)
        }
        if SwitchPreferences.shared.includeWindowlessApps {
            let switchablePIDs = Set(snapshot.allWindows.map(\.pid))
            let ownBundle = Bundle.main.bundleIdentifier
            let extras = NSWorkspace.shared.runningApplications
                .filter {
                    $0.activationPolicy == .regular &&
                    !switchablePIDs.contains($0.processIdentifier) &&
                    $0.bundleIdentifier != ownBundle
                }
                .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
                .map { app in
                    WindowInfo(
                        id: CGWindowID(0xF0000000) | CGWindowID(UInt32(bitPattern: Int32(app.processIdentifier))),
                        pid: app.processIdentifier,
                        appName: app.localizedName ?? "",
                        bounds: .zero,
                        title: "",
                        isWindowless: true,
                        bundleID: app.bundleIdentifier
                    )
                }
            result += extras
        }

        let pinned = SwitchPreferences.shared.pinnedBundleIDs
        if !pinned.isEmpty {
            result.sort { left, right in
                let leftPinned = left.bundleID.map(pinned.contains) ?? false
                let rightPinned = right.bundleID.map(pinned.contains) ?? false
                return leftPinned && !rightPinned
            }
        }
        return result
    }

    private func selectedWindowTarget(
        in windows: [WindowInfo],
        targetMap: [DefaultControlTargetID: WindowInfo]
    ) -> DefaultControlTargetID? {
        let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let window = windows.first(where: { $0.pid == frontmostPID }),
              let target = targetMap.first(where: { $0.value.id == window.id })?.key else { return nil }
        return target
    }

    private func target(from payload: DefaultControlActionPayload) throws -> DefaultControlTargetID {
        guard case .target(let target) = payload else { throw CoreError(code: .invalidInput) }
        return target
    }

    private func targetID(seed: String) -> DefaultControlTargetID {
        let digest = sha256Digest(Data(seed.utf8)).prefix(32)
        return try! DefaultControlTargetID("target-\(digest)")
    }
}
