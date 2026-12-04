import AppKit
import ScreenCaptureKit

actor WindowSnapshotter {
    static let shared = WindowSnapshotter()

    private static let maxConcurrent = 4
    private static let freshness: TimeInterval = 0.8
    private static let deadline: Duration = .milliseconds(1500)
    private static let failureCooldown: TimeInterval = 2
    private static let shareableContentTTL: TimeInterval = 1
    private static let maxEntries = 64
    private static let maxBytes = 64 << 20

    private struct Key: Hashable {
        let id: CGWindowID
        let bucket: Int
    }

    private struct Entry {
        let image: NSImage
        let bytes: Int
        let capturedAt: Date
        var lastUsed: UInt64
    }

    private final class Job {
        let key: Key
        let maxSide: CGFloat
        var force: Bool
        var epoch: UInt64 = 0
        var cancelled = false
        var task: Task<Void, Never>?
        var watchdog: Task<Void, Never>?

        init(key: Key, maxSide: CGFloat, force: Bool) {
            self.key = key
            self.maxSide = maxSide
            self.force = force
        }
    }

    private struct Waiter {
        let job: Job
        let continuation: CheckedContinuation<NSImage?, Never>
    }

    private var cache: [Key: Entry] = [:]
    private var cacheBytes = 0
    private var clock: UInt64 = 0
    private var jobs: [Key: Job] = [:]
    private var queue: [Job] = []
    private var active: [Job] = []
    private var waiters: [UInt64: Waiter] = [:]
    private var timers: [UInt64: Task<Void, Never>] = [:]
    private var tokenCounter: UInt64 = 0
    private var purgeEpoch: UInt64 = 0
    private var failures: [CGWindowID: Date] = [:]
    private var shareableContent: SCShareableContent?
    private var shareableContentAt: Date = .distantPast
    private var shareableContentTask: Task<SCShareableContent?, Never>?

    func snapshot(for id: CGWindowID, force: Bool = false, maxSide: CGFloat = 640) async -> NSImage? {
        let key = Key(id: id, bucket: Int(maxSide.rounded()))
        if let image = lookup(key), !force || isFresh(key) { return image }
        guard CGPreflightScreenCaptureAccess(), !inCooldown(id) else { return lookup(key) }
        let captured = await awaitCapture(key, maxSide: maxSide, force: force)
        return captured ?? lookup(key)
    }

    func cancelPending() {
        for token in Array(waiters.keys) { resolve(token, nil) }
        for job in queue { jobs.removeValue(forKey: job.key) }
        queue.removeAll()
        for job in active {
            job.cancelled = true
            settle(job, nil)
        }
    }

    func purge(keeping keep: Set<CGWindowID>) {
        purgeEpoch &+= 1
        cache = cache.filter { keep.contains($0.key.id) }
        cacheBytes = cache.values.reduce(0) { $0 + $1.bytes }
        failures = failures.filter { keep.contains($0.key) }
    }

    private func awaitCapture(_ key: Key, maxSide: CGFloat, force: Bool) async -> NSImage? {
        tokenCounter &+= 1
        let token = tokenCounter
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                register(token, key, maxSide: maxSide, force: force, continuation: continuation)
            }
        } onCancel: {
            Task { await self.resolve(token, nil) }
        }
    }

    private func register(_ token: UInt64, _ key: Key, maxSide: CGFloat, force: Bool,
                          continuation: CheckedContinuation<NSImage?, Never>) {
        guard !Task.isCancelled else {
            continuation.resume(returning: nil)
            return
        }
        let job = join(key, maxSide: maxSide, force: force)
        waiters[token] = Waiter(job: job, continuation: continuation)
        arm(token)
    }

    private func arm(_ token: UInt64) {
        timers[token] = Task {
            guard (try? await Task.sleep(for: Self.deadline)) != nil else { return }
            self.resolve(token, nil)
        }
    }

    private func resolve(_ token: UInt64, _ image: NSImage?) {
        timers.removeValue(forKey: token)?.cancel()
        waiters.removeValue(forKey: token)?.continuation.resume(returning: image)
    }

    private func join(_ key: Key, maxSide: CGFloat, force: Bool) -> Job {
        if let job = jobs[key] {
            promote(job, force: force)
            return job
        }
        let job = Job(key: key, maxSide: maxSide, force: force)
        jobs[key] = job
        insert(job)
        pump()
        return job
    }

    private func promote(_ job: Job, force: Bool) {
        guard force, !job.force else { return }
        job.force = true
        guard let index = queue.firstIndex(where: { $0 === job }) else { return }
        queue.remove(at: index)
        insert(job)
    }

    private func insert(_ job: Job) {
        if job.force, let index = queue.firstIndex(where: { !$0.force }) {
            queue.insert(job, at: index)
        } else {
            queue.append(job)
        }
    }

    private func pump() {
        while active.count < Self.maxConcurrent, !queue.isEmpty {
            dispatch(queue.removeFirst())
        }
    }

    private func dispatch(_ job: Job) {
        active.append(job)
        job.epoch = purgeEpoch
        job.task = Task { await self.execute(job) }
        job.watchdog = Task {
            guard (try? await Task.sleep(for: Self.deadline)) != nil else { return }
            self.settle(job, nil)
        }
    }

    private func execute(_ job: Job) async {
        let capture = await perform(job.key.id, maxSide: job.maxSide)
        settle(job, capture)
    }

    private func settle(_ job: Job, _ capture: CGImage?) {
        guard let index = active.firstIndex(where: { $0 === job }) else { return }
        active.remove(at: index)
        job.task?.cancel()
        job.watchdog?.cancel()
        job.task = nil
        job.watchdog = nil
        if jobs[job.key] === job { jobs.removeValue(forKey: job.key) }
        let image = capture.map(Self.wrap)
        if let image, job.epoch == purgeEpoch { remember(job.key, image) }
        if capture == nil, !job.cancelled { recordFailure(job.key.id) }
        for token in waiters.filter({ $0.value.job === job }).keys { resolve(token, image) }
        pump()
    }

    private func perform(_ id: CGWindowID, maxSide: CGFloat) async -> CGImage? {
        let info = await background({ Self.windowInfo(id) })
        guard info.shareable else { return nil }
        if info.onScreen {
            if let image = await captureViaCG(id, maxSide: maxSide) { return image }
            return await captureViaSCK(id, maxSide: maxSide)
        }
        let sck = await captureViaSCK(id, maxSide: maxSide)
        if let sck, !Self.isBlank(sck) { return sck }
        return await captureViaCG(id, maxSide: maxSide) ?? sck
    }

    private func captureViaCG(_ id: CGWindowID, maxSide: CGFloat) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        return await background({ Self.legacyCapture(id, maxSide: maxSide) })
    }

    private func captureViaSCK(_ id: CGWindowID, maxSide: CGFloat) async -> CGImage? {
        guard !Task.isCancelled,
              let content = await currentShareableContent(),
              let window = content.windows.first(where: { $0.windowID == id }),
              let filter = Self.makeFilter(window) else { return nil }
        let scale = CGFloat(filter.pointPixelScale)
        let size = Self.fitted(width: window.frame.width * scale,
                               height: window.frame.height * scale,
                               maxSide: maxSide)
        let config = SCStreamConfiguration()
        config.width = size.width
        config.height = size.height
        config.showsCursor = false
        config.scalesToFit = true
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    private func currentShareableContent() async -> SCShareableContent? {
        if let content = shareableContent, Date().timeIntervalSince(shareableContentAt) < Self.shareableContentTTL {
            return content
        }
        if let task = shareableContentTask { return await task.value }
        let task = Task<SCShareableContent?, Never> {
            try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        }
        shareableContentTask = task
        let content = await task.value
        shareableContentTask = nil
        if let content {
            shareableContent = content
            shareableContentAt = Date()
        }
        return content
    }

    private func lookup(_ key: Key) -> NSImage? {
        guard var entry = cache[key] else { return nil }
        clock &+= 1
        entry.lastUsed = clock
        cache[key] = entry
        return entry.image
    }

    private func remember(_ key: Key, _ image: NSImage) {
        clock &+= 1
        let bytes = Int(image.size.width * image.size.height) * 4
        cacheBytes += bytes - (cache[key]?.bytes ?? 0)
        cache[key] = Entry(image: image, bytes: bytes, capturedAt: Date(), lastUsed: clock)
        evict()
    }

    private func isFresh(_ key: Key) -> Bool {
        guard let entry = cache[key] else { return false }
        return Date().timeIntervalSince(entry.capturedAt) < Self.freshness
    }

    private func evict() {
        while cache.count > Self.maxEntries || cacheBytes > Self.maxBytes {
            guard let victim = cache.min(by: { $0.value.lastUsed < $1.value.lastUsed }) else { return }
            cacheBytes -= victim.value.bytes
            cache.removeValue(forKey: victim.key)
        }
    }

    private func inCooldown(_ id: CGWindowID) -> Bool {
        guard let failedAt = failures[id] else { return false }
        return Date().timeIntervalSince(failedAt) < Self.failureCooldown
    }

    private func recordFailure(_ id: CGWindowID) {
        let now = Date()
        failures = failures.filter { now.timeIntervalSince($0.value) < Self.failureCooldown }
        failures[id] = now
    }

    private nonisolated func background<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: work())
            }
        }
    }

    private static func makeFilter(_ window: SCWindow) -> SCContentFilter? {
        var filter: SCContentFilter?
        var reason: NSString?
        _ = switch_try({ filter = SCContentFilter(desktopIndependentWindow: window) }, &reason)
        return filter
    }

    private static func windowInfo(_ id: CGWindowID) -> (shareable: Bool, onScreen: Bool) {
        guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]],
              let entry = list.first else {
            return (shareable: true, onScreen: false)
        }
        let sharing = (entry[kCGWindowSharingState as String] as? Int) ?? 1
        let onScreen = (entry[kCGWindowIsOnscreen as String] as? Bool) ?? false
        return (shareable: sharing != 0, onScreen: onScreen)
    }

    private static func fitted(width: CGFloat, height: CGFloat, maxSide: CGFloat) -> (width: Int, height: Int) {
        let scale = min(1, maxSide / max(width, height, 1))
        return (max(1, Int((width * scale).rounded())), max(1, Int((height * scale).rounded())))
    }

    private static func legacyCapture(_ id: CGWindowID, maxSide: CGFloat) -> CGImage? {
        let options: CGWindowImageOption = [.boundsIgnoreFraming, .bestResolution]
        guard let image = CGWindowListCreateImage(.null, .optionIncludingWindow, id, options),
              image.width > 0, image.height > 0,
              let scaled = downscale(image, maxSide: maxSide),
              !isBlank(scaled) else { return nil }
        return scaled
    }

    private static func downscale(_ image: CGImage, maxSide: CGFloat) -> CGImage? {
        let target = fitted(width: CGFloat(image.width), height: CGFloat(image.height), maxSide: maxSide)
        guard target.width < image.width || target.height < image.height,
              let context = CGContext(data: nil, width: target.width, height: target.height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) else {
            return image
        }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(target.width), height: CGFloat(target.height)))
        return context.makeImage()
    }

    private static func isBlank(_ image: CGImage) -> Bool {
        let pixels = samplePixels(image)
        let alpha = pixels[3]
        let transparent = stride(from: 3, to: pixels.count, by: 4).allSatisfy { pixels[$0] < 3 }
        let uniformBlack = stride(from: 0, to: pixels.count, by: 4).allSatisfy { isBlackPixel(pixels, at: $0, alpha: alpha) }
        return transparent || uniformBlack
    }

    private static func isBlackPixel(_ pixels: [UInt8], at index: Int, alpha: UInt8) -> Bool {
        pixels[index] == 0 && pixels[index + 1] == 0 && pixels[index + 2] == 0 && pixels[index + 3] == alpha
    }

    private static func samplePixels(_ image: CGImage) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: 64)
        pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: 4, height: 4, bitsPerComponent: 8,
                                          bytesPerRow: 16, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        return pixels
    }

    private static func wrap(_ image: CGImage) -> NSImage {
        NSImage(cgImage: image, size: NSSize(width: CGFloat(image.width), height: CGFloat(image.height)))
    }
}
