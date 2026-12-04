import AppKit

extension SwitchModel {
    func handleSpace() {
        if !filterText.isEmpty {
            appendFilter(" ")
            return
        }
        guard !tabWidgetActive else { return }
        togglePreview()
    }

    func togglePreview() {
        if previewing { stopPreview() } else { startPreview() }
    }

    func startPreview() {
        let prefs = SwitchPreferences.shared
        guard visible, prefs.livePreviewEnabled, prefs.capturesWindows, !prefs.widgetMode, zone == .windows,
              let window = currentWindow, !window.isWindowless, !window.isMinimized, !window.isHidden,
              onShowPreview?(window) == true else { return }
        previewing = true
        onPreviewActiveChanged?(true)
    }

    func stopPreview() {
        previewHoverTask?.cancel()
        previewRefreshTask?.cancel()
        guard previewing else { return }
        previewing = false
        onPreviewActiveChanged?(false)
        onHidePreview?()
    }

    func refreshPreview() {
        previewRefreshTask?.cancel()
        previewRefreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000)
            guard !Task.isCancelled, let self, self.previewing else { return }
            guard let window = self.currentWindow, !window.isWindowless, !window.isMinimized,
                  self.onShowPreview?(window) == true else {
                self.stopPreview()
                return
            }
        }
    }

    func schedulePreviewHover(windowID: CGWindowID) {
        previewHoverTask?.cancel()
        let prefs = SwitchPreferences.shared
        guard !previewing, prefs.livePreviewEnabled, prefs.capturesWindows else { return }
        previewHoverTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, let self, self.visible, self.pointerWindowID == windowID,
                  self.currentWindow?.id == windowID else { return }
            self.startPreview()
        }
    }
}
