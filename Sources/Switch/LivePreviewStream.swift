import AppKit
import CoreMedia
import CoreVideo
import IOSurface
@preconcurrency import ScreenCaptureKit

enum LivePreviewFailure: Error {
    case windowUnavailable
    case startFailed
    case noFrames
    case windowGone
    case stopped
}

struct LivePreviewStreamHealth {
    var frames = 0
    var status: SCFrameStatus?
    var statusSince: CFAbsoluteTime = 0
}

final class LivePreviewFrameSink: @unchecked Sendable {
    private let layer: CALayer
    private let lock = NSLock()
    private var active = true
    private var health = LivePreviewStreamHealth()
    private var onFirstFrame: (@Sendable () -> Void)?

    init(layer: CALayer, onFirstFrame: @escaping @Sendable () -> Void) {
        self.layer = layer
        self.onFirstFrame = onFirstFrame
    }

    func present(_ surface: IOSurfaceRef) {
        guard lock.withLock({ active }) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = surface
        CATransaction.commit()
        let callback: (@Sendable () -> Void)? = lock.withLock {
            health.frames += 1
            record(.complete)
            defer { onFirstFrame = nil }
            return onFirstFrame
        }
        callback?()
    }

    func note(_ status: SCFrameStatus) {
        lock.withLock {
            guard active else { return }
            record(status)
        }
    }

    func deactivate() {
        lock.withLock {
            active = false
            onFirstFrame = nil
        }
    }

    func snapshot() -> LivePreviewStreamHealth {
        lock.withLock { health }
    }

    private func record(_ status: SCFrameStatus) {
        guard health.status != status else { return }
        health.status = status
        health.statusSince = CFAbsoluteTimeGetCurrent()
    }
}

final class LivePreviewStreamOutput: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private static let unavailableGrace: CFAbsoluteTime = 0.4
    private static let firstFrameTimeout: CFAbsoluteTime = 1.5

    let sink: LivePreviewFrameSink
    private let startedAt = CFAbsoluteTimeGetCurrent()
    private let onEnded: @Sendable (LivePreviewFailure) -> Void
    private let lock = NSLock()
    private var ended = false

    init(sink: LivePreviewFrameSink, onEnded: @escaping @Sendable (LivePreviewFailure) -> Void) {
        self.sink = sink
        self.onEnded = onEnded
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid, let status = Self.status(of: sampleBuffer) else { return }
        guard status == .complete || status == .started else {
            sink.note(status)
            return
        }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let surface = CVPixelBufferGetIOSurface(pixelBuffer)?.takeUnretainedValue() else { return }
        sink.present(surface)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        finish(.stopped)
    }

    @available(macOS 15.2, *)
    func streamDidBecomeInactive(_ stream: SCStream) {
        finish(.windowGone)
    }

    func inspect() {
        let health = sink.snapshot()
        let now = CFAbsoluteTimeGetCurrent()
        if let status = health.status, Self.isUnavailable(status), now - health.statusSince > Self.unavailableGrace {
            finish(.windowGone)
        } else if health.frames == 0, now - startedAt > Self.firstFrameTimeout {
            finish(.noFrames)
        }
    }

    func silence() {
        lock.withLock { ended = true }
    }

    private func finish(_ failure: LivePreviewFailure) {
        let first = lock.withLock {
            defer { ended = true }
            return !ended
        }
        if first { onEnded(failure) }
    }

    private static func status(of sampleBuffer: CMSampleBuffer) -> SCFrameStatus? {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int else { return nil }
        return SCFrameStatus(rawValue: raw)
    }

    private static func isUnavailable(_ status: SCFrameStatus) -> Bool {
        status == .suspended || status == .blank || status == .stopped
    }
}

struct LivePreviewStreamRequest {
    let windowID: CGWindowID
    let generation: Int
    var pixelSize: CGSize
    let sink: LivePreviewFrameSink
    let onEnded: @Sendable (LivePreviewFailure) -> Void
}

final class LivePreviewStream: @unchecked Sendable {
    private static let sampleQueue = DispatchQueue(label: "com.tosh.switchintosh.livepreview.frames", qos: .userInteractive)
    private static let watchdogQueue = DispatchQueue(label: "com.tosh.switchintosh.livepreview.watchdog", qos: .utility)

    let generation: Int
    private let stream: SCStream
    private let output: LivePreviewStreamOutput
    private let watchdog: DispatchSourceTimer

    private init(generation: Int, stream: SCStream, output: LivePreviewStreamOutput) {
        self.generation = generation
        self.stream = stream
        self.output = output
        watchdog = DispatchSource.makeTimerSource(queue: Self.watchdogQueue)
        watchdog.schedule(deadline: .now() + 0.25, repeating: 0.25)
        watchdog.setEventHandler { [weak output] in output?.inspect() }
        watchdog.resume()
    }

    deinit {
        watchdog.cancel()
    }

    static func start(_ request: LivePreviewStreamRequest, resolver: LivePreviewWindowResolver) async throws -> LivePreviewStream {
        guard let window = await resolver.window(for: request.windowID),
              let filter = makeFilter(for: window) else { throw LivePreviewFailure.windowUnavailable }
        let output = LivePreviewStreamOutput(sink: request.sink, onEnded: request.onEnded)
        let stream = SCStream(filter: filter, configuration: configuration(pixelSize: request.pixelSize), delegate: output)
        do {
            try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: sampleQueue)
            try await stream.startCapture()
        } catch {
            output.silence()
            throw LivePreviewFailure.startFailed
        }
        return LivePreviewStream(generation: request.generation, stream: stream, output: output)
    }

    func resize(to pixelSize: CGSize) async {
        try? await stream.updateConfiguration(Self.configuration(pixelSize: pixelSize))
    }

    func stop() async {
        output.silence()
        output.sink.deactivate()
        watchdog.cancel()
        try? await stream.stopCapture()
        try? stream.removeStreamOutput(output, type: .screen)
    }

    private static func makeFilter(for window: SCWindow) -> SCContentFilter? {
        var filter: SCContentFilter?
        var reason: NSString?
        _ = switch_try({ filter = SCContentFilter(desktopIndependentWindow: window) }, &reason)
        return filter
    }

    private static func configuration(pixelSize: CGSize) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.width = Int(pixelSize.width)
        configuration.height = Int(pixelSize.height)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.queueDepth = 3
        configuration.showsCursor = false
        configuration.capturesAudio = false
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.scalesToFit = true
        configuration.ignoreShadowsSingleWindow = true
        configuration.ignoreGlobalClipSingleWindow = true
        return configuration
    }
}

final class LivePreviewStreamCoordinator: @unchecked Sendable {
    private enum Step {
        case start(LivePreviewStreamRequest)
        case resize(LivePreviewStream, CGSize)
        case stop(LivePreviewStream)
    }

    private struct Running {
        let stream: LivePreviewStream
        var pixelSize: CGSize
    }

    private let lock = NSLock()
    private let resolver: LivePreviewWindowResolver
    private var desired: LivePreviewStreamRequest?
    private var running: Running?
    private var working = false

    init(resolver: LivePreviewWindowResolver = .shared) {
        self.resolver = resolver
    }

    func start(_ request: LivePreviewStreamRequest) {
        lock.withLock { desired = request }
        kick()
    }

    func resize(to pixelSize: CGSize, generation: Int) {
        lock.withLock {
            if desired?.generation == generation { desired?.pixelSize = pixelSize }
        }
        kick()
    }

    func stop() {
        lock.withLock { desired = nil }
        kick()
    }

    private func kick() {
        let spawn = lock.withLock {
            defer { working = true }
            return !working
        }
        if spawn { Task.detached(priority: .userInitiated) { [self] in await run() } }
    }

    private func run() async {
        while let step = nextStep() {
            switch step {
            case .start(let request): await begin(request)
            case .resize(let stream, let size): await resize(stream, to: size)
            case .stop(let stream): await stream.stop()
            }
        }
    }

    private func nextStep() -> Step? {
        lock.withLock {
            if let current = running {
                guard let wanted = desired, wanted.generation == current.stream.generation else {
                    running = nil
                    return .stop(current.stream)
                }
                if current.pixelSize != wanted.pixelSize { return .resize(current.stream, wanted.pixelSize) }
            } else if let wanted = desired {
                return .start(wanted)
            }
            working = false
            return nil
        }
    }

    private func begin(_ request: LivePreviewStreamRequest) async {
        do {
            let stream = try await LivePreviewStream.start(request, resolver: resolver)
            lock.withLock { running = Running(stream: stream, pixelSize: request.pixelSize) }
        } catch {
            let wanted = lock.withLock {
                guard desired?.generation == request.generation else { return false }
                desired = nil
                return true
            }
            if wanted { request.onEnded(error as? LivePreviewFailure ?? .startFailed) }
        }
    }

    private func resize(_ stream: LivePreviewStream, to pixelSize: CGSize) async {
        await stream.resize(to: pixelSize)
        lock.withLock { running?.pixelSize = pixelSize }
    }
}
