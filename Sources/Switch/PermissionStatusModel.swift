import AppKit
import ApplicationServices
import CoreGraphics
import SwiftUI

@MainActor
final class PermissionStatusModel: ObservableObject {
    @Published var accessibility = false
    @Published var screenCapture = false

    private var timer: Timer?

    var requiresScreenCapture: Bool { SwitchPreferences.shared.capturesWindows }
    var allGranted: Bool { accessibility && (!requiresScreenCapture || screenCapture) }

    /// Live check of the same rule, for callers outside the onboarding UI.
    nonisolated static var requiredGranted: Bool {
        AXIsProcessTrusted() && (!SwitchPreferences.storedShowThumbnails || CGPreflightScreenCaptureAccess())
    }

    func startPolling() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        accessibility = AXIsProcessTrusted()
        screenCapture = CGPreflightScreenCaptureAccess()
    }

    func openAccessibility() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    func openScreenCapture() {
        _ = CGRequestScreenCaptureAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }
}
