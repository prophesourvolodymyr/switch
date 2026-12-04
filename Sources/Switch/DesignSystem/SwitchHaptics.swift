import AppKit

@MainActor
enum SwitchHaptics {
    static var isEnabled = true

    static func press() {
        perform(.alignment)
    }

    static func tick() {
        perform(.alignment)
    }

    static func soft() {
        perform(.generic)
    }

    static func rigid() {
        perform(.levelChange)
    }

    static func success() {
        perform(.levelChange)
    }

    static func warning() {
        perform(.generic)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(90))
            perform(.levelChange)
        }
    }

    private static func perform(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        guard isEnabled else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
