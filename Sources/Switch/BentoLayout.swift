import CoreGraphics
import Foundation

enum BentoDirection {
    case left
    case right
    case up
    case down
}

struct BentoInput: Equatable {
    var windowSize: CGSize
    var weight: CGFloat
}

struct BentoConfig: Equatable {
    var containerWidth: CGFloat
    var columns: Int
    var spacing: CGFloat
    var tilePadding: CGFloat
    var baseThumbHeight: CGFloat
    var chromeHeight: CGFloat
    var spanThreshold: CGFloat = 1.3
}

struct BentoLayout: Equatable {
    let frames: [CGRect]
    let thumbHeights: [CGFloat]
    let spans: [Int]
    let contentSize: CGSize

    static let empty = BentoLayout(frames: [], thumbHeights: [], spans: [], contentSize: .zero)

    static func make(inputs: [BentoInput], config: BentoConfig) -> BentoLayout {
        let spanned = pack(inputs: inputs, config: config, allowSpans: true)
        guard spanned.spans.contains(where: { $0 > 1 }) else { return spanned }
        let uniform = pack(inputs: inputs, config: config, allowSpans: false)
        return spanned.holeRatio <= uniform.holeRatio + 0.12 ? spanned : uniform
    }

    static func uniform(count: Int, config: BentoConfig, thumbHeight: CGFloat) -> BentoLayout {
        guard count > 0, config.containerWidth > 0 else { return .empty }
        let columns = max(1, config.columns)
        let gap = config.spacing
        let unit = (config.containerWidth - gap * CGFloat(columns - 1)) / CGFloat(columns)
        let height = thumbHeight + config.chromeHeight
        let frames = (0..<count).map { index in
            CGRect(
                x: CGFloat(index % columns) * (unit + gap),
                y: CGFloat(index / columns) * (height + gap),
                width: unit,
                height: height
            )
        }
        let rows = (count + columns - 1) / columns
        return BentoLayout(
            frames: frames,
            thumbHeights: Array(repeating: thumbHeight, count: count),
            spans: Array(repeating: 1, count: count),
            contentSize: CGSize(width: config.containerWidth, height: CGFloat(rows) * height + CGFloat(rows - 1) * gap)
        )
    }

    var holeRatio: CGFloat {
        let area = contentSize.width * contentSize.height
        guard area > 0 else { return 0 }
        return 1 - frames.reduce(0) { $0 + $1.width * $1.height } / area
    }

    private static func pack(inputs: [BentoInput], config: BentoConfig, allowSpans: Bool) -> BentoLayout {
        guard !inputs.isEmpty, config.containerWidth > 0 else { return .empty }
        let columns = max(1, config.columns)
        let gap = config.spacing
        let unit = (config.containerWidth - gap * CGFloat(columns - 1)) / CGFloat(columns)
        var bottoms = [CGFloat](repeating: 0, count: columns)
        var frames: [CGRect] = []
        var thumbHeights: [CGFloat] = []
        var spans: [Int] = []
        frames.reserveCapacity(inputs.count)
        thumbHeights.reserveCapacity(inputs.count)
        spans.reserveCapacity(inputs.count)

        for input in inputs {
            let span = allowSpans ? spanFor(weight: input.weight, columns: columns, threshold: config.spanThreshold) : 1
            let width = unit * CGFloat(span) + gap * CGFloat(span - 1)
            let aspect = min(max(input.windowSize.width / max(input.windowSize.height, 1), 0.6), 2.4)
            let natural = max(width - 2 * config.tilePadding, 1) / aspect
            let shrink = input.weight < 1 ? max(input.weight, 0.5) : 1
            let ceiling = config.baseThumbHeight * (span == 1 ? 1.5 : 2.6)
            let thumb = min(max(natural * shrink, config.baseThumbHeight * 0.5), ceiling)
            let height = thumb + config.chromeHeight

            var bestColumn = 0
            var bestY = CGFloat.greatestFiniteMagnitude
            var bestWaste = CGFloat.greatestFiniteMagnitude
            for column in 0...(columns - span) {
                var top: CGFloat = 0
                for covered in column..<(column + span) { top = max(top, bottoms[covered]) }
                var waste: CGFloat = 0
                for covered in column..<(column + span) { waste += top - bottoms[covered] }
                if waste < bestWaste - 0.5 || (abs(waste - bestWaste) <= 0.5 && top < bestY - 0.5) {
                    bestColumn = column
                    bestY = top
                    bestWaste = waste
                }
            }

            frames.append(CGRect(x: CGFloat(bestColumn) * (unit + gap), y: bestY, width: width, height: height))
            thumbHeights.append(thumb)
            spans.append(span)
            for covered in bestColumn..<(bestColumn + span) { bottoms[covered] = bestY + height + gap }
        }

        let contentHeight = max((bottoms.max() ?? 0) - gap, 0)
        return BentoLayout(
            frames: frames,
            thumbHeights: thumbHeights,
            spans: spans,
            contentSize: CGSize(width: config.containerWidth, height: contentHeight)
        )
    }

    private static func spanFor(weight: CGFloat, columns: Int, threshold: CGFloat) -> Int {
        columns >= 3 && weight >= threshold ? 2 : 1
    }

    func fittedHeight(limit: CGFloat) -> CGFloat {
        guard contentSize.height > limit else { return contentSize.height }
        var best: CGFloat = 0
        for frame in frames {
            let cut = frame.maxY
            guard cut <= limit, cut > best else { continue }
            let crosses = frames.contains { $0.minY < cut - 0.5 && $0.maxY > cut + 0.5 }
            if !crosses { best = cut }
        }
        return best >= limit * 0.6 ? best : limit
    }

    func neighbor(of index: Int, _ direction: BentoDirection) -> Int? {
        Self.neighbor(in: frames, of: index, direction)
    }

    static func neighbor(in frames: [CGRect], of index: Int, _ direction: BentoDirection) -> Int? {
        guard frames.indices.contains(index) else { return nil }
        let origin = frames[index]
        var best: (index: Int, cost: CGFloat)?
        for (candidate, frame) in frames.enumerated() where candidate != index {
            let dx = frame.midX - origin.midX
            let dy = frame.midY - origin.midY
            let forward: CGFloat
            let lateral: CGFloat
            let overlaps: Bool
            switch direction {
            case .right:
                forward = dx
                lateral = abs(dy)
                overlaps = frame.minY < origin.maxY && frame.maxY > origin.minY
            case .left:
                forward = -dx
                lateral = abs(dy)
                overlaps = frame.minY < origin.maxY && frame.maxY > origin.minY
            case .down:
                forward = dy
                lateral = abs(dx)
                overlaps = frame.minX < origin.maxX && frame.maxX > origin.minX
            case .up:
                forward = -dy
                lateral = abs(dx)
                overlaps = frame.minX < origin.maxX && frame.maxX > origin.minX
            }
            guard forward > 1 else { continue }
            let cost = forward + lateral * (overlaps ? 0.35 : 2.5)
            if best == nil || cost < best!.cost - 0.001 { best = (candidate, cost) }
        }
        return best?.index
    }
}

enum BentoImportance {
    private static let work: Set<String> = [
        "com.apple.Safari", "com.google.Chrome", "com.google.Chrome.canary", "company.thebrowser.Browser",
        "org.mozilla.firefox", "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi",
        "company.thebrowser.dia", "ai.perplexity.comet", "app.zen-browser.zen", "com.kagi.kagimacOS",
        "com.operasoftware.Opera", "com.duckduckgo.macos.browser", "org.chromium.Chromium",
        "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed",
        "com.sublimetext.4", "com.panic.Nova", "com.apple.Terminal", "com.googlecode.iterm2",
        "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty", "com.github.wez.wezterm",
        "com.figma.Desktop", "com.bohemiancoding.sketch3", "com.adobe.Photoshop", "com.adobe.Illustrator",
        "com.apple.FinalCut", "com.apple.logic10", "org.blenderfoundation.blender",
        "com.apple.iWork.Pages", "com.apple.iWork.Numbers", "com.apple.iWork.Keynote",
        "com.microsoft.Word", "com.microsoft.Excel", "com.microsoft.Powerpoint",
        "notion.id", "md.obsidian", "com.linear",
    ]

    private static let utility: Set<String> = [
        "com.apple.finder", "com.apple.Notes", "com.apple.calculator", "com.apple.systempreferences",
        "com.apple.ActivityMonitor", "com.apple.reminders", "com.apple.Passwords", "com.apple.keychainaccess",
        "com.apple.Console", "com.apple.archiveutility", "com.apple.Stickies", "com.apple.clock",
        "com.apple.weather", "com.apple.PhotoBooth", "com.apple.DiskUtility", "com.apple.VoiceMemos",
    ]

    private static let workPrefixes = ["com.jetbrains.", "com.microsoft.VSCode", "com.adobe."]

    static func importance(bundleID: String?, appName: String) -> CGFloat {
        if let bundleID {
            if work.contains(bundleID) { return 1.3 }
            if utility.contains(bundleID) { return 0.72 }
            if workPrefixes.contains(where: { bundleID.hasPrefix($0) }) { return 1.3 }
        }
        switch appName.lowercased() {
        case "finder", "notes", "calculator", "system settings", "activity monitor": return 0.72
        default: return 1.0
        }
    }

    static func weight(bundleID: String?, appName: String, windowSize: CGSize, screenSize: CGSize) -> CGFloat {
        let screenArea = max(screenSize.width * screenSize.height, 1)
        let ratio = (windowSize.width * windowSize.height) / screenArea
        let t = min(max((ratio - 0.06) / 0.44, 0), 1)
        let sizeFactor = 0.7 + 0.75 * t * t * (3 - 2 * t)
        return min(max(importance(bundleID: bundleID, appName: appName) * sizeFactor, 0.5), 1.7)
    }
}
