import XCTest
@testable import SwitchinTosh

final class PickerSectionsTests: XCTestCase {
    private func window(_ id: UInt32, _ app: String, space: Int?, windowless: Bool = false) -> WindowInfo {
        WindowInfo(
            id: CGWindowID(id),
            pid: pid_t(id),
            appName: app,
            bounds: CGRect(x: 0, y: 0, width: 800, height: 600),
            title: "\(app) \(id)",
            spaceID: space,
            isWindowless: windowless,
            bundleID: "com.test.\(app)"
        )
    }

    private var spaces: PickerGrouping.Spaces {
        PickerGrouping.Spaces(
            currentIDs: [2],
            order: [1, 2, 3],
            labels: [1: ("Desktop 1", false), 2: ("Desktop 2", false), 3: ("Desktop 3", false)]
        )
    }

    func testRecentWindowsLeadThenWorkspacesWithTheCurrentOneFirstAndSameAppSideBySide() {
        let ordered = [
            window(1, "A", space: 1), window(2, "B", space: 1),
            window(3, "A", space: 2), window(4, "C", space: 2), window(5, "A", space: 2),
            window(6, "D", space: 3), window(7, "A", space: 1),
        ]
        let result = PickerGrouping.arrange(ordered, recentCount: 2, spaces: spaces)

        XCTAssertEqual(result.windows.map(\.id), [1, 2, 3, 5, 4, 7, 6])
        let sections = PickerSections.runs(result.windows) { result.keys[$0.id] }
        XCTAssertEqual(sections.map(\.key.title), [nil, "Workspace 2", "Workspace 1", "Workspace 3"])
        XCTAssertEqual(sections.map(\.range), [0..<2, 2..<5, 5..<6, 6..<7])
        XCTAssertEqual(sections[1].key.icon, .workspace(isCurrent: true))
        XCTAssertEqual(sections[2].key.icon, .workspace(isCurrent: false))
    }

    func testOneWorkspaceShowsNoTitlesButStillKeepsAppsTogether() {
        let ordered = [
            window(1, "A", space: 1), window(2, "B", space: 1), window(3, "A", space: 1),
            window(4, "C", space: 1), window(5, "B", space: 1), window(6, "A", space: 1),
        ]
        let result = PickerGrouping.arrange(ordered, recentCount: 2, spaces: spaces)

        XCTAssertEqual(result.windows.map(\.id), [1, 2, 3, 6, 4, 5])
        XCTAssertTrue(result.keys.isEmpty)
        XCTAssertTrue(PickerSections.runs(result.windows) { result.keys[$0.id] }.isEmpty)
    }

    func testShortListsAreLeftAlone() {
        let ordered = [window(1, "A", space: 1), window(2, "B", space: 2)]
        let result = PickerGrouping.arrange(ordered, recentCount: 6, spaces: spaces)

        XCTAssertEqual(result.windows, ordered)
        XCTAssertTrue(result.keys.isEmpty)
    }

    func testAppsWithoutWindowsComeLastUnderTheirOwnTitle() {
        let ordered = [
            window(1, "A", space: 1), window(2, "B", space: 2), window(3, "C", space: 3),
            window(4, "Idle", space: nil, windowless: true),
        ]
        let result = PickerGrouping.arrange(ordered, recentCount: 1, spaces: spaces)
        let sections = PickerSections.runs(result.windows) { result.keys[$0.id] }

        XCTAssertEqual(result.windows.last?.id, 4)
        XCTAssertEqual(sections.last?.key.title, "No windows")
        XCTAssertEqual(sections.last?.range, 3..<4)
    }

    func testClosingAWindowKeepsTheRemainingSectionsContiguous() {
        let ordered = (1...8).map { window(UInt32($0), $0 % 2 == 0 ? "A" : "B", space: $0 <= 4 ? 2 : 1) }
        let result = PickerGrouping.arrange(ordered, recentCount: 2, spaces: spaces)
        let remaining = result.windows.filter { $0.id != 5 }
        let sections = PickerSections.runs(remaining) { result.keys[$0.id] }

        XCTAssertEqual(sections.map(\.range.count).reduce(0, +), remaining.count)
        XCTAssertEqual(sections.first?.range.lowerBound, 0)
        XCTAssertEqual(sections.last?.range.upperBound, remaining.count)
    }

    func testAWorkspaceWhoseWindowsAreAllRecentStillKeepsItsPlaceInTheOrder() {
        let ordered = [
            window(1, "A", space: 2), window(2, "B", space: 2),
            window(3, "C", space: 1), window(4, "D", space: 3), window(5, "E", space: 1),
        ]
        let result = PickerGrouping.arrange(ordered, recentCount: 2, spaces: spaces)
        let sections = PickerSections.grouped(result.windows, keys: result.keys, order: result.order)

        XCTAssertEqual(result.windows.map(\.id), [1, 2, 3, 5, 4])
        XCTAssertEqual(sections.map(\.key.title), [nil, "Workspace 2", "Workspace 1", "Workspace 3"])
        XCTAssertEqual(sections.map(\.range), [0..<2, 2..<2, 2..<4, 4..<5])
        XCTAssertEqual(sections[1].key.detail, "In Recent")
        XCTAssertEqual(sections[1].key.icon, .workspace(isCurrent: true))
    }

    func testClosingTheLastWindowOfAWorkspaceDropsItsHeaderInsteadOfLeavingAnEmptyOne() {
        let ordered = [
            window(1, "A", space: 2), window(2, "B", space: 2),
            window(3, "C", space: 1), window(4, "D", space: 3), window(5, "E", space: 1),
        ]
        let result = PickerGrouping.arrange(ordered, recentCount: 2, spaces: spaces)
        let remaining = result.windows.filter { $0.id != 4 }
        let sections = PickerSections.grouped(remaining, keys: result.keys, order: result.order)

        XCTAssertEqual(sections.map(\.key.title), [nil, "Workspace 2", "Workspace 1"])
    }
}

final class PickerGridLayoutTests: XCTestCase {
    private let config = BentoConfig(
        containerWidth: 836,
        columns: 4,
        spacing: 14,
        tilePadding: 9,
        baseThumbHeight: 130,
        chromeHeight: 47
    )

    private func key(_ id: String, title: String?) -> PickerSectionKey {
        PickerSectionKey(id: id, title: title, detail: nil, icon: .workspace(isCurrent: false))
    }

    private var sections: [PickerSection] {
        [
            PickerSection(key: .recent, range: 0..<3),
            PickerSection(key: key("one", title: "Workspace 1"), range: 3..<9),
            PickerSection(key: key("two", title: "Workspace 2"), range: 9..<14),
        ]
    }

    private var inputs: [BentoInput] {
        (0..<14).map { index in
            BentoInput(windowSize: CGSize(width: index.isMultiple(of: 3) ? 1400 : 900, height: 700), weight: index.isMultiple(of: 5) ? 1.5 : 1)
        }
    }

    func testTitlesSitAboveTheirCardsAndNothingOverlaps() {
        let layout = PickerGridLayout.make(inputs: inputs, sections: sections, config: config, style: .bento)

        XCTAssertEqual(layout.frames.count, 14)
        XCTAssertEqual(layout.headers.map(\.section), [1, 2])
        for header in layout.headers {
            let cards = sections[header.section].range.map { layout.frames[$0] }
            XCTAssertEqual(cards.map(\.minY).min() ?? 0, header.frame.maxY + PickerGridLayout.headerGap, accuracy: 0.001)
        }
        let all = layout.allFrames
        for (a, left) in all.enumerated() {
            for (b, right) in all.enumerated() where b > a {
                XCTAssertFalse(left.insetBy(dx: 0.5, dy: 0.5).intersects(right.insetBy(dx: 0.5, dy: 0.5)), "\(a) overlaps \(b)")
            }
        }
        XCTAssertEqual(layout.contentSize.height, all.map(\.maxY).max() ?? 0, accuracy: 0.001)
    }

    func testAnUntitledListHasNoHeadersAndMatchesAPlainBento() {
        let flat = PickerGridLayout.make(inputs: inputs, sections: [], config: config, style: .bento)
        let plain = BentoLayout.make(inputs: inputs, config: config)

        XCTAssertTrue(flat.headers.isEmpty)
        XCTAssertEqual(flat.frames, plain.frames)
        XCTAssertEqual(flat.contentSize, plain.contentSize)
    }

    func testAScreenCapNeverCutsACardOrATitle() {
        let layout = PickerGridLayout.make(inputs: inputs, sections: sections, config: config, style: .bento)

        for limit in stride(from: CGFloat(200), through: layout.contentSize.height, by: 7) {
            let height = layout.fittedHeight(limit: limit)
            guard height != limit else { continue }
            XCTAssertLessThanOrEqual(height, limit)
            for frame in layout.allFrames {
                XCTAssertFalse(frame.minY < height - 0.5 && frame.maxY > height + 0.5, "limit \(limit) cuts \(frame)")
            }
        }
    }

    func testArrowKeysCrossFromOneWorkspaceToTheNext() {
        let layout = PickerGridLayout.make(
            inputs: Array(repeating: BentoInput(windowSize: CGSize(width: 900, height: 600), weight: 1), count: 8),
            sections: [
                PickerSection(key: .recent, range: 0..<4),
                PickerSection(key: key("one", title: "Workspace 1"), range: 4..<8),
            ],
            config: config,
            style: .bento
        )

        XCTAssertEqual(layout.neighbor(of: 1, .down), 5)
        XCTAssertEqual(layout.neighbor(of: 5, .up), 1)
    }

    func testListHeightsFollowTheRenderedSpacing() {
        let sections = [
            PickerSection(key: .recent, range: 0..<1),
            PickerSection(key: key("one", title: "Workspace 1"), range: 1..<3),
        ]
        XCTAssertEqual(
            PickerListMetrics.fittedHeight(rowCount: 3, sections: sections, rowHeight: 44, rowGap: 4, maxRows: 10, limit: 1000),
            192,
            accuracy: 0.001
        )
        XCTAssertEqual(
            PickerListMetrics.fittedHeight(rowCount: 3, sections: sections, rowHeight: 44, rowGap: 4, maxRows: 2, limit: 1000),
            144,
            accuracy: 0.001
        )
        XCTAssertEqual(
            PickerListMetrics.fittedHeight(rowCount: 3, sections: sections, rowHeight: 44, rowGap: 4, maxRows: 10, limit: 150),
            144,
            accuracy: 0.001
        )
    }

    func testAHeaderOnlySectionStillGetsItsHeaderBetweenItsNeighbours() {
        let placeholder = PickerSectionKey(id: "in-recent:2", title: "Workspace 2", detail: "In Recent", icon: .workspace(isCurrent: true), placeholder: true)
        let sections = [
            PickerSection(key: .recent, range: 0..<2),
            PickerSection(key: placeholder, range: 2..<2),
            PickerSection(key: key("one", title: "Workspace 1"), range: 2..<4),
        ]
        let inputs = (0..<4).map { _ in BentoInput(windowSize: CGSize(width: 900, height: 700), weight: 1) }
        let layout = PickerGridLayout.make(inputs: inputs, sections: sections, config: config, style: .bento)

        XCTAssertEqual(layout.frames.count, 4)
        XCTAssertEqual(layout.headers.map(\.section), [1, 2])
        let recentBottom = layout.frames[0..<2].map(\.maxY).max() ?? 0
        XCTAssertEqual(layout.headers[0].frame.minY, recentBottom + PickerGridLayout.sectionGap, accuracy: 0.001)
        XCTAssertEqual(layout.headers[1].frame.minY, layout.headers[0].frame.maxY + PickerGridLayout.sectionGap, accuracy: 0.001)
        XCTAssertEqual(layout.frames[2].minY, layout.headers[1].frame.maxY + PickerGridLayout.headerGap, accuracy: 0.001)
    }

    func testListHeightCountsAHeaderOnlySection() {
        let placeholder = PickerSectionKey(id: "in-recent:2", title: "Workspace 2", detail: "In Recent", icon: .workspace(isCurrent: true), placeholder: true)
        let sections = [
            PickerSection(key: .recent, range: 0..<1),
            PickerSection(key: placeholder, range: 1..<1),
            PickerSection(key: key("one", title: "Workspace 1"), range: 1..<3),
        ]
        XCTAssertEqual(
            PickerListMetrics.fittedHeight(rowCount: 3, sections: sections, rowHeight: 44, rowGap: 4, maxRows: 10, limit: 1000),
            244,
            accuracy: 0.001
        )
    }
}
