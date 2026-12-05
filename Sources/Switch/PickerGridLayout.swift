import CoreGraphics
import Foundation

struct PickerGridLayout: Equatable {
    struct Header: Equatable, Identifiable {
        let section: Int
        let frame: CGRect

        var id: Int { section }
    }

    enum Style: Hashable {
        case bento
        case uniform(thumbHeight: CGFloat)
    }

    let frames: [CGRect]
    let thumbHeights: [CGFloat]
    let spans: [Int]
    let headers: [Header]
    let contentSize: CGSize

    static let empty = PickerGridLayout(frames: [], thumbHeights: [], spans: [], headers: [], contentSize: .zero)
    static let headerHeight: CGFloat = 26
    static let headerGap: CGFloat = 8
    static let sectionGap: CGFloat = 22

    var allFrames: [CGRect] { headers.map(\.frame) + frames }

    static func make(inputs: [BentoInput], sections: [PickerSection], config: BentoConfig, style: Style) -> PickerGridLayout {
        guard !inputs.isEmpty, config.containerWidth > 0 else { return .empty }
        let effective = sections.isEmpty ? [PickerSection(key: .flat, range: 0..<inputs.count)] : sections
        var frames: [CGRect] = []
        var thumbHeights: [CGFloat] = []
        var spans: [Int] = []
        var headers: [Header] = []
        var y: CGFloat = 0
        for (index, section) in effective.enumerated() {
            let range = section.range.clamped(to: 0..<inputs.count)
            if range.isEmpty {
                guard section.hasTitle else { continue }
                headers.append(Header(section: index, frame: CGRect(x: 0, y: y, width: config.containerWidth, height: headerHeight)))
                y += headerHeight + sectionGap
                continue
            }
            if section.hasTitle {
                headers.append(Header(section: index, frame: CGRect(x: 0, y: y, width: config.containerWidth, height: headerHeight)))
                y += headerHeight + headerGap
            }
            let block: BentoLayout
            switch style {
            case .bento:
                block = BentoLayout.make(inputs: Array(inputs[range]), config: config)
            case .uniform(let thumbHeight):
                block = BentoLayout.uniform(count: range.count, config: config, thumbHeight: thumbHeight)
            }
            frames += block.frames.map { $0.offsetBy(dx: 0, dy: y) }
            thumbHeights += block.thumbHeights
            spans += block.spans
            y += block.contentSize.height + sectionGap
        }
        return PickerGridLayout(
            frames: frames,
            thumbHeights: thumbHeights,
            spans: spans,
            headers: headers,
            contentSize: CGSize(width: config.containerWidth, height: max(y - sectionGap, 0))
        )
    }

    func fittedHeight(limit: CGFloat) -> CGFloat {
        guard contentSize.height > limit else { return contentSize.height }
        var best: CGFloat = 0
        for frame in frames {
            let cut = frame.maxY
            guard cut <= limit, cut > best else { continue }
            let crosses = allFrames.contains { $0.minY < cut - 0.5 && $0.maxY > cut + 0.5 }
            if !crosses { best = cut }
        }
        return best >= limit * 0.6 ? best : limit
    }

    func neighbor(of index: Int, _ direction: BentoDirection) -> Int? {
        BentoLayout.neighbor(in: frames, of: index, direction)
    }
}

enum PickerListMetrics {
    static func fittedHeight(
        rowCount: Int,
        sections: [PickerSection],
        rowHeight: CGFloat,
        rowGap: CGFloat,
        maxRows: Int,
        limit: CGFloat
    ) -> CGFloat {
        guard rowCount > 0 else { return 0 }
        var headersAt: [Int: Int] = [:]
        for section in sections where section.hasTitle { headersAt[section.range.lowerBound, default: 0] += 1 }
        var height: CGFloat = 0
        var elements = 0
        var shownRows = 0
        for row in 0..<rowCount {
            var next = height
            var count = elements
            for _ in 0..<(headersAt[row] ?? 0) {
                if count > 0 { next += PickerGridLayout.sectionGap }
                next += PickerGridLayout.headerHeight + PickerGridLayout.headerGap - rowGap
                count += 1
            }
            next += (count > 0 ? rowGap : 0) + rowHeight
            count += 1
            if shownRows >= max(maxRows, 1) || next > limit { break }
            height = next
            elements = count
            shownRows += 1
        }
        return max(height, rowHeight)
    }
}
