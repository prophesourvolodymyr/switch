import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI
import SwitchinToshCore

struct F01ConnectionSettingsView: View {
    @ObservedObject var service: ControlHostService
    @Binding var launchAtLogin: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var permissions = PermissionStatusModel()
    @State private var pairingDisplay: PairingAttemptDisplay?
    @State private var resetConfirmation = false
    @State private var revokeConfirmation = false
    @State private var selectedDevice: DeviceID?
    @State private var advancedActionsExpanded = false
    @State private var message: String?

    init(service: ControlHostService, launchAtLogin: Binding<Bool>) {
        self._service = ObservedObject(wrappedValue: service)
        self._launchAtLogin = launchAtLogin
    }

    private var pairedDevices: [PairedDevice] {
        service.pairedDevices
    }

    private var accent: Color {
        SwitchPreferences.shared.accent.color
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsStyle.sectionSpacing) {
            hostSummary
            startupSection

            if let message {
                resultMessage(message)
            }

            devicesSection
            permissionsSection
            capabilitiesSection
            installedAppsSection
            advancedActionsSection
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: service.state)
        .onAppear { permissions.startPolling() }
        .onDisappear { permissions.stopPolling() }
        .onChange(of: service.state) { _, state in
            if state == .unpaired || state == .securityFailure {
                pairingDisplay = nil
            }
        }
        .confirmationDialog("Reset all SwitchinTosh connection data?", isPresented: $resetConfirmation, titleVisibility: .visible) {
            Button("Reset Connection Data", role: .destructive) {
                do {
                    _ = try service.resetF01Store()
                    pairingDisplay = nil
                    message = "Connection data reset."
                } catch {
                    message = CoreError(code: .internalFailure).userMessage
                }
            }
        } message: {
            Text("This removes ordinary connection settings and secure pairing records.")
        }
        .confirmationDialog("Revoke this paired iPhone?", isPresented: $revokeConfirmation, titleVisibility: .visible) {
            Button("Revoke iPhone", role: .destructive) {
                guard let selectedDevice else { return }
                Task { @MainActor in
                    do {
                        try await service.revoke(deviceID: selectedDevice)
                        message = "iPhone revoked."
                    } catch let error as CoreError {
                        message = error.userMessage
                    } catch {
                        message = CoreError(code: .internalFailure).userMessage
                    }
                }
            }
        } message: {
            Text("The iPhone will need to pair again before it can connect.")
        }
    }

    private var hostSummary: some View {
        surface {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(accent)
                        .frame(width: 44, height: 44)
                        .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(service.hostIdentity.displayName)
                            .font(.system(size: 17, weight: .bold))
                            .lineLimit(2)
                        Text("Mac host for SwitchinTosh remote controls")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 12)
                    stateBadge
                }

                SettingsDivider(inset: 0)

                HStack(alignment: .top, spacing: 24) {
                    metadata(title: "Account", value: service.hostIdentity.accountLabel ?? "Local Mac")
                    metadata(title: "Host ID", value: service.hostIdentity.id.rawValue, monospaced: true)
                }

                Text(stateSummary)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var startupSection: some View {
        surface {
            Toggle("Launch SwitchinTosh at login", isOn: $launchAtLogin)
                .toggleStyle(.switch)
                .tint(accent)
                .font(.system(size: 13, weight: .semibold))
                .help("Run automatically when you sign in to your Mac.")
        }
    }

    private var devicesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 12) {
                sectionHeader(
                    "iPhone devices",
                    detail: pairedDevices.isEmpty
                        ? "Pair an iPhone to make approved controls available."
                        : "Only trusted devices can request a remote session."
                )

                Spacer(minLength: 12)

                if !pairedDevices.isEmpty, pairingDisplay == nil, service.pendingPairing == nil {
                    Button("Add iPhone", action: beginPairing)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            }

            if let pendingPairing = service.pendingPairing {
                pendingPairingCard(pendingPairing)
            } else if let pairingDisplay {
                pairingInvitationCard(pairingDisplay)
            } else if pairedDevices.isEmpty {
                emptyDevicesCard
            } else {
                VStack(spacing: 10) {
                    ForEach(pairedDevices, id: \.identity.id) { device in
                        pairedDeviceRow(device)
                    }
                }
            }
        }
    }

    private var emptyDevicesCard: some View {
        surface {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "iphone.and.arrow.forward")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 42, height: 42)
                        .background(accent.opacity(0.12), in: Circle())

                    VStack(alignment: .leading, spacing: 3) {
                        Text("No iPhone is paired")
                            .font(.system(size: 14, weight: .bold))
                        Text("Create a temporary pairing code, then approve the request when it arrives.")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Button("Add iPhone", action: beginPairing)
                    .buttonStyle(.borderedProminent)

                Label(
                    "Pairing creates trust. It does not start remote control until the request is approved.",
                    systemImage: "lock.shield"
                )
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func pairingInvitationCard(_ display: PairingAttemptDisplay) -> some View {
        surface {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Pairing invitation", systemImage: "iphone.and.arrow.forward")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(accent)
                    Spacer()
                    HStack(spacing: 4) {
                        Text("Expires")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text(date(for: display.attempt.expiresAt), style: .relative)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }

                Text("Open SwitchinTosh Remote on the iPhone and enter this short-lived code.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let payload = try? PairingQRPayload(display: display, endpoints: service.advertisedEndpoints) {
                    HStack(alignment: .top, spacing: 18) {
                        PairingQRCodeView(payload: payload)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Scan to pair")
                                .font(.system(size: 14, weight: .bold))
                            Text("The QR invitation contains this Mac, the one-time attempt, and the short-lived code. It expires with the code.")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Button("Copy Pairing Link") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(payload.url.absoluteString, forType: .string)
                                message = "Pairing link copied."
                            }
                            .buttonStyle(.bordered)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("PAIRING CODE")
                            .font(.system(size: 11.5, weight: .bold))
                            .tracking(1.1)
                            .foregroundStyle(.secondary)
                        Text(display.shortCode)
                            .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                            .tracking(3)
                            .textSelection(.enabled)
                    }

                    Spacer(minLength: 12)

                    Button("Copy Code") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(display.shortCode, forType: .string)
                        message = "Pairing code copied."
                    }
                    .buttonStyle(.bordered)
                }

                HStack(spacing: 12) {
                    Button("Stop Pairing", role: .cancel, action: cancelPairing)
                        .buttonStyle(.bordered)

                    Spacer()

                    Button("New Code", action: beginPairing)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func pendingPairingCard(_ pending: PairingAttempt) -> some View {
        let client = pending.clientIdentity
        let displayName = client?.displayName ?? "Unknown iPhone"

        return surface {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "iphone")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 42, height: 42)
                        .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Pairing request")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.secondary)
                        Text(displayName)
                            .font(.system(size: 17, weight: .bold))
                        if let accountLabel = client?.accountLabel {
                            Text(accountLabel)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer(minLength: 12)
                    statusBadge(title: "Awaiting approval", symbol: "hourglass", tint: .orange)
                }

                Text("Allowing this iPhone creates a trusted device record for approved SwitchinTosh controls. Nothing is connected before you choose Allow.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Button("Not Now", role: .cancel) {
                        reject(pending)
                    }
                    .buttonStyle(.bordered)

                    Button("Allow") {
                        approve(pending)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func pairedDeviceRow(_ device: PairedDevice) -> some View {
        surface {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "iphone")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 40, height: 40)
                    .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(device.identity.displayName)
                        .font(.system(size: 14, weight: .bold))
                        .lineLimit(2)
                    Text(device.identity.accountLabel ?? "iPhone")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 5) {
                        Text("Paired")
                        Text("·")
                        Text(date(for: device.lastSeenAt), style: .relative)
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 12)

                VStack(alignment: .trailing, spacing: 10) {
                    statusBadge(title: "Trusted", symbol: "checkmark.circle.fill", tint: .green)

                    Menu {
                        Button("Revoke iPhone", role: .destructive) {
                            selectedDevice = device.identity.id
                            revokeConfirmation = true
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 17, weight: .semibold))
                    }
                    .menuStyle(.borderlessButton)
                    .accessibilityLabel("Actions for \(device.identity.displayName)")
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(
                "Mac permissions",
                detail: "These permissions belong to SwitchinTosh on this Mac. Pairing an iPhone does not grant them."
            )

            surface {
                VStack(spacing: 0) {
                    permissionRow(
                        title: "Accessibility",
                        detail: "Required for system-wide hotkeys and approved window actions.",
                        granted: permissions.accessibility,
                        action: { permissions.openAccessibility() }
                    )

                    SettingsDivider(inset: 0)

                    permissionRow(
                        title: "Screen Recording",
                        detail: SwitchPreferences.shared.showThumbnails
                            ? "Required to capture live window thumbnails."
                            : "Optional while window thumbnails are disabled.",
                        granted: permissions.screenCapture,
                        action: { permissions.openScreenCapture() }
                    )

                    SettingsDivider(inset: 0)

                    terminalControlRow
                }
            }
        }
    }

    private var terminalControlRow: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: service.terminalControlEnabled ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(service.terminalControlEnabled ? .green : .secondary)
                .font(.system(size: 14, weight: .bold))
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 3) {
                Text("Terminal control")
                    .font(.system(size: 13, weight: .semibold))
                Text("Lets a paired iPhone type a prompt and press Return in the terminal window that is in front. Off by default; it also needs Accessibility.")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            Toggle(
                "Terminal control",
                isOn: Binding(
                    get: { service.terminalControlEnabled },
                    set: { service.setTerminalControl($0) }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .padding(.vertical, 4)
    }

    private var capabilitiesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(
                "Host capabilities",
                detail: "Approved iPhones can see only capabilities published by this Mac."
            )

            surface {
                if let capabilities = service.snapshot?.capabilities, !capabilities.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(capabilities.enumerated()), id: \.element.id) { index, capability in
                            capabilityRow(capability)
                            if index < capabilities.count - 1 {
                                SettingsDivider(inset: 0)
                            }
                        }
                    }
                } else {
                    Label("No host capabilities are published yet.", systemImage: "circle.dashed")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var installedAppsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(
                "Installed control apps",
                detail: "Installed apps remain local to this Mac and publish their own approved actions."
            )

            surface {
                let apps = service.installedControlApps
                if apps.isEmpty {
                    Label("No control apps are installed yet.", systemImage: "square.grid.2x2")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(apps.enumerated()), id: \.element.manifest.id) { index, app in
                            installedAppRow(app)
                            if index < apps.count - 1 {
                                SettingsDivider(inset: 0)
                            }
                        }
                    }
                }
            }
        }
    }

    private var advancedActionsSection: some View {
        surface {
            DisclosureGroup(isExpanded: $advancedActionsExpanded) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Reset removes ordinary connection settings and secure pairing records. It does not remove the SwitchinTosh app.")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button("Reset Connection Data", role: .destructive) {
                        resetConfirmation = true
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.top, 12)
            } label: {
                Label("Advanced connection actions", systemImage: "gearshape")
                    .font(.system(size: 14, weight: .bold))
            }
        }
    }

    private func permissionRow(
        title: String,
        detail: String,
        granted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(granted ? .green : .orange)
                .font(.system(size: 14, weight: .bold))
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            if granted {
                Text("Granted")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            } else {
                Button("Open Settings", action: action)
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 4)
    }

    private func capabilityRow(_ capability: Capability) -> some View {
        HStack(spacing: 10) {
            Image(systemName: capability.availability == .available
                ? "checkmark.circle.fill"
                : "circle.dashed")
                .foregroundStyle(capability.availability == .available ? .green : .secondary)

            Text(capability.title)
                .font(.system(size: 13, weight: .medium))

            Spacer(minLength: 12)

            Text(capability.availability.label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 5)
    }

    private func installedAppRow(_ app: InstalledControlApp) -> some View {
        HStack(spacing: 12) {
            appIcon(app.manifest.icon)
                .frame(width: 32, height: 32)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(app.manifest.displayName)
                    .font(.system(size: 13, weight: .semibold))
                Text("Version \(app.installedVersion.major).\(app.installedVersion.minor).\(app.installedVersion.patch)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            Text(app.state.rawValue.capitalized)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(app.state == .active ? .green : .secondary)
        }
        .padding(.vertical, 5)
    }

    @ViewBuilder
    private func appIcon(_ icon: IconMetadata) -> some View {
        switch icon.kind {
        case .systemSymbol:
            Image(systemName: icon.value)
                .foregroundStyle(accent)
        case .initials:
            Text(String(icon.value.prefix(2)))
                .font(.system(size: 11.5, weight: .heavy))
                .foregroundStyle(accent)
        case .asset:
            Image(icon.value)
                .resizable()
                .scaledToFit()
        }
    }

    private func sectionHeader(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 17, weight: .bold))
            Text(detail)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func metadata(title: String, value: String, monospaced: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(.system(size: 11.5, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
            Text(value)
                .font(monospaced ? .caption.monospaced() : .callout)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statusBadge(title: String, symbol: String, tint: Color) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 11.5, weight: .bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(tint.opacity(0.12), in: Capsule())
    }

    private var stateBadge: some View {
        statusBadge(title: stateLabel, symbol: stateSymbol, tint: stateColor)
    }

    private func resultMessage(_ text: String) -> some View {
        Label(text, systemImage: "info.circle")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
    }

    private func surface<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .settingsCard()
    }

    private func beginPairing() {
        pairingDisplay = service.beginPairing()
        message = nil
    }

    private func cancelPairing() {
        service.cancelPairing()
        pairingDisplay = nil
        message = "Pairing stopped."
    }

    private func approve(_ pending: PairingAttempt) {
        Task { @MainActor in
            do {
                _ = try await service.approve(pending.id)
                pairingDisplay = nil
                message = "iPhone paired and trusted."
            } catch let error as CoreError {
                message = error.userMessage
            } catch {
                message = CoreError(code: .internalFailure).userMessage
            }
        }
    }

    private func reject(_ pending: PairingAttempt) {
        do {
            try service.reject(pending.id)
            pairingDisplay = nil
            message = "Pairing request declined."
        } catch let error as CoreError {
            message = error.userMessage
        } catch {
            message = CoreError(code: .internalFailure).userMessage
        }
    }

    private func date(for timestamp: Timestamp) -> Date {
        Date(timeIntervalSince1970: TimeInterval(timestamp.millisecondsSince1970) / 1_000)
    }

    private var stateLabel: String {
        switch service.state {
        case .unpaired:
            return pairedDevices.isEmpty ? "Not paired" : "Ready"
        case .pairing:
            if service.pendingPairing != nil { return "Awaiting approval" }
            return pairedDevices.isEmpty ? "Pairing available" : "Ready"
        case .connected:
            return "Connected"
        case .reconnecting:
            return "Reconnecting"
        case .permissionRequired:
            return "Permission required"
        case .securityFailure:
            return "Security failure"
        }
    }

    private var stateSummary: String {
        switch service.state {
        case .unpaired:
            return pairedDevices.isEmpty
                ? "No iPhone is trusted by this Mac yet."
                : "Pairing is available for a trusted iPhone."
        case .pairing:
            return service.pendingPairing == nil
                ? "The pairing invitation is active and waiting for an iPhone."
                : "Review the request below before trust is created."
        case .connected:
            return "This Mac can publish approved controls to a trusted iPhone."
        case .reconnecting:
            return "The host is trying to restore its connection without accepting stale actions."
        case .permissionRequired:
            return "A required Mac permission must be granted before the affected control can run."
        case .securityFailure:
            return "The host stopped the connection because the session could not be trusted safely."
        }
    }

    private var stateSymbol: String {
        switch service.state {
        case .connected:
            return "checkmark.circle.fill"
        case .securityFailure:
            return "lock.trianglebadge.exclamationmark"
        case .reconnecting:
            return "arrow.clockwise"
        case .permissionRequired:
            return "exclamationmark.triangle.fill"
        case .pairing:
            return service.pendingPairing == nil ? "iphone.and.arrow.forward" : "person.crop.circle.badge.clock"
        case .unpaired:
            return "circle.dashed"
        }
    }

    private var stateColor: Color {
        switch service.state {
        case .connected:
            return .green
        case .securityFailure:
            return .red
        case .permissionRequired:
            return .orange
        case .pairing:
            return accent
        case .reconnecting, .unpaired:
            return .secondary
        }
    }
}

private extension CapabilityAvailability {
    var label: String {
        switch self {
        case .available: return "Available"
        case .unsupported: return "Not implemented"
        case .permissionRequired: return "Permission required"
        }
    }
}

private struct PairingQRCodeView: View {
    let payload: PairingQRPayload

    var body: some View {
        Group {
            if let image = makeImage() {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(10)
                    .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel("QR code for pairing \(payload.hostIdentity.displayName)")
            } else {
                Image(systemName: "qrcode")
                    .font(.system(size: 72, weight: .light))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 180, minHeight: 180)
                    .accessibilityLabel("QR code unavailable")
            }
        }
        .frame(minWidth: 180, idealWidth: 200, maxWidth: 220, minHeight: 180, idealHeight: 200, maxHeight: 220)
    }

    private func makeImage() -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let cgImage = CIContext().createCGImage(scaled, from: scaled.extent.integral) else {
            return nil
        }
        return NSImage(
            cgImage: cgImage,
            size: NSSize(width: scaled.extent.width, height: scaled.extent.height)
        )
    }
}
