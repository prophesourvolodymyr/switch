import AppKit
import ApplicationServices
import SwitchinToshCore

@MainActor
protocol WorkspaceControlAdapter: AnyObject {
    func currentState() -> WorkspaceState
    func move(previous: Bool) throws -> WorkspaceState
}

@MainActor
final class MacWorkspaceControlAdapter: WorkspaceControlAdapter {
    func currentState() -> WorkspaceState {
        guard AXIsProcessTrusted() else {
            return try! WorkspaceState(
                activeIndex: nil,
                count: nil,
                label: nil,
                canMovePrevious: false,
                canMoveNext: false,
                availability: .permissionRequired
            )
        }
        guard let display = activeDisplay(), let spaces = spaces(in: display), !spaces.isEmpty,
              let currentID = currentSpaceID(in: display),
              let activeIndex = spaces.firstIndex(where: { $0.id == currentID }) else {
            return .unsupported
        }
        return try! WorkspaceState(
            activeIndex: activeIndex,
            count: spaces.count,
            label: spaces[activeIndex].label,
            canMovePrevious: activeIndex > 0,
            canMoveNext: activeIndex + 1 < spaces.count,
            availability: .available
        )
    }

    func move(previous: Bool) throws -> WorkspaceState {
        let current = currentState()
        guard current.availability == .available else {
            throw CoreError(code: current.availability == .permissionRequired ? .deniedPermission : .unavailableCapability)
        }
        guard let activeIndex = current.activeIndex, let count = current.count else {
            throw CoreError(code: .unavailableCapability)
        }
        let destination = previous ? activeIndex - 1 : activeIndex + 1
        guard destination >= 0, destination < count else {
            throw CoreError(code: .boundaryReached)
        }
        guard let display = activeDisplay(), let spaces = spaces(in: display), spaces.indices.contains(destination),
              let displayID = displayIdentifier(display) else {
            throw CoreError(code: .unavailableCapability)
        }
        CGSManagedDisplaySetCurrentSpace(CGSMainConnectionID(), displayID as CFString, spaces[destination].id)
        let updated = currentState()
        guard updated.activeIndex == destination else {
            throw CoreError(code: .internalFailure)
        }
        return updated
    }

    private struct Space {
        let id: CGSSpaceID
        let label: String
    }

    private func activeDisplay() -> [String: Any]? {
        guard let displays = CGSCopyManagedDisplaySpaces(CGSMainConnectionID())?.takeRetainedValue() as? [[String: Any]],
              !displays.isEmpty else {
            return nil
        }
        let activeSpace = CGSGetActiveSpace(CGSMainConnectionID())
        return displays.first(where: { currentSpaceID(in: $0) == activeSpace }) ?? displays.first
    }

    private func displayIdentifier(_ display: [String: Any]) -> String? {
        display["Display Identifier"] as? String
            ?? display["Display UUID"] as? String
    }

    private func currentSpaceID(in display: [String: Any]) -> CGSSpaceID? {
        guard let current = display["Current Space"] as? [String: Any] else { return nil }
        return spaceID(from: current)
    }

    private func spaces(in display: [String: Any]) -> [Space]? {
        guard let values = display["Spaces"] as? [[String: Any]] else { return nil }
        var desktopNumber = 0
        return values.compactMap { value in
            guard let id = spaceID(from: value) else { return nil }
            let type = value["type"] as? Int ?? 0
            if type == 0 { desktopNumber += 1 }
            return Space(id: id, label: type == 0 ? "Desktop \(desktopNumber)" : "Fullscreen")
        }
    }

    private func spaceID(from value: [String: Any]) -> CGSSpaceID? {
        if let id = value["id64"] as? Int { return CGSSpaceID(id) }
        if let id = value["id64"] as? UInt64 { return id }
        return nil
    }
}

@MainActor
final class UnsupportedMediaControlAdapter: MediaControlAdapter {
    func currentState() -> PlayerState { .unsupported }

    func perform(_ action: DefaultControlActionName, adjustment: Double?) throws -> PlayerState {
        throw CoreError(code: .unavailableCapability)
    }
}

@MainActor
protocol MediaControlAdapter: AnyObject {
    func currentState() -> PlayerState
    func perform(_ action: DefaultControlActionName, adjustment: Double?) throws -> PlayerState
}
