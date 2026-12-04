import XCTest
@testable import SwitchinTosh

final class BentoLayoutTests: XCTestCase {
    private let config = BentoConfig(
        containerWidth: 836,
        columns: 4,
        spacing: 14,
        tilePadding: 9,
        baseThumbHeight: 150,
        chromeHeight: 41
    )

    private func input(_ width: CGFloat, _ height: CGFloat, weight: CGFloat = 1) -> BentoInput {
        BentoInput(windowSize: CGSize(width: width, height: height), weight: weight)
    }

    func testEveryTileStaysInsideTheContainerAndNothingOverlaps() {
        let inputs = [
            input(1400, 900, weight: 1.5), input(900, 600), input(700, 700, weight: 0.6), input(1200, 800, weight: 1.4),
            input(500, 300, weight: 0.5), input(900, 640), input(1300, 820, weight: 1.5), input(640, 480),
        ]
        let layout = BentoLayout.make(inputs: inputs, config: config)

        XCTAssertEqual(layout.frames.count, inputs.count)
        for frame in layout.frames {
            XCTAssertGreaterThanOrEqual(frame.minX, -0.001)
            XCTAssertLessThanOrEqual(frame.maxX, config.containerWidth + 0.001)
            XCTAssertGreaterThanOrEqual(frame.minY, -0.001)
        }
        for (a, left) in layout.frames.enumerated() {
            for (b, right) in layout.frames.enumerated() where b > a {
                XCTAssertFalse(left.insetBy(dx: 0.5, dy: 0.5).intersects(right.insetBy(dx: 0.5, dy: 0.5)), "\(a) overlaps \(b)")
            }
        }
        XCTAssertEqual(layout.contentSize.height, layout.frames.map(\.maxY).max() ?? 0, accuracy: 0.001)
    }

    func testImportantWindowsGetAWiderCardAndSmallOnesAShorterThumbnail() {
        let layout = BentoLayout.make(
            inputs: [input(1400, 900, weight: 1.5), input(900, 600), input(900, 600, weight: 0.6)],
            config: config
        )
        XCTAssertEqual(layout.spans, [2, 1, 1])
        XCTAssertGreaterThan(layout.frames[0].width, layout.frames[1].width * 1.9)
        XCTAssertLessThan(layout.thumbHeights[2], layout.thumbHeights[1])
    }

    func testNarrowGridsNeverSpanTwoColumns() {
        var narrow = config
        narrow.columns = 2
        let layout = BentoLayout.make(inputs: [input(1400, 900, weight: 1.6), input(900, 600)], config: narrow)
        XCTAssertEqual(layout.spans, [1, 1])
    }

    func testNeighborsFollowTheGeometry() {
        let layout = BentoLayout.make(
            inputs: [input(900, 600), input(900, 600), input(900, 600), input(900, 600), input(900, 600), input(900, 600)],
            config: config
        )
        XCTAssertEqual(layout.neighbor(of: 0, .right), 1)
        XCTAssertEqual(layout.neighbor(of: 0, .down), 4)
        XCTAssertEqual(layout.neighbor(of: 4, .up), 0)
        XCTAssertNil(layout.neighbor(of: 0, .left))
        XCTAssertNil(layout.neighbor(of: 0, .up))
        XCTAssertNil(layout.neighbor(of: 3, .right))
    }

    func testImportanceRanksWorkAppsAboveDefaultsAboveUtilitiesAndPopups() {
        let screen = CGSize(width: 1728, height: 1117)
        let large = CGSize(width: 1400, height: 900)
        let browser = BentoImportance.weight(bundleID: "com.apple.Safari", appName: "Safari", windowSize: large, screenSize: screen)
        let other = BentoImportance.weight(bundleID: "com.example.app", appName: "Example", windowSize: large, screenSize: screen)
        let finder = BentoImportance.weight(bundleID: "com.apple.finder", appName: "Finder", windowSize: large, screenSize: screen)
        let popup = BentoImportance.weight(bundleID: "com.example.app", appName: "Example", windowSize: CGSize(width: 300, height: 200), screenSize: screen)

        XCTAssertGreaterThanOrEqual(browser, 1.3)
        XCTAssertGreaterThan(browser, other)
        XCTAssertGreaterThan(other, finder)
        XCTAssertLessThan(popup, 1)
    }

    func testABigWindowOfAnAppOutsideTheWorkListStillGetsAWideCard() {
        let screen = CGSize(width: 1800, height: 1169)
        let big = CGSize(width: 1789, height: 1121)
        let dia = BentoImportance.weight(bundleID: "company.thebrowser.dia", appName: "Dia", windowSize: big, screenSize: screen)
        let unlisted = BentoImportance.weight(bundleID: "com.example.unlisted", appName: "Unlisted", windowSize: big, screenSize: screen)
        let unlistedSmall = BentoImportance.weight(bundleID: "com.example.unlisted", appName: "Unlisted", windowSize: CGSize(width: 600, height: 400), screenSize: screen)

        XCTAssertGreaterThanOrEqual(dia, 1.3)
        XCTAssertGreaterThanOrEqual(unlisted, 1.3)
        XCTAssertLessThan(unlistedSmall, 1.3)
        let layout = BentoLayout.make(inputs: [BentoInput(windowSize: big, weight: unlisted), input(900, 600), input(900, 600)], config: config)
        XCTAssertEqual(layout.spans.first, 2)
    }

    func testEmptyInputProducesAnEmptyLayout() {
        XCTAssertEqual(BentoLayout.make(inputs: [], config: config), .empty)
    }

    func testFittedHeightStopsOnATileBoundaryAndNeverSlicesACard() {
        let layout = BentoLayout.make(inputs: (0..<10).map { _ in input(900, 600) }, config: config)
        let firstRowBottom = layout.frames[0].maxY
        let fitted = layout.fittedHeight(limit: firstRowBottom + 20)

        XCTAssertEqual(fitted, firstRowBottom, accuracy: 0.001)
        for frame in layout.frames {
            XCTAssertFalse(frame.minY < fitted - 0.5 && frame.maxY > fitted + 0.5)
        }
        XCTAssertEqual(layout.fittedHeight(limit: layout.contentSize.height + 50), layout.contentSize.height, accuracy: 0.001)
    }

    func testThreeBigWindowsInThreeColumnsStayInOneRowInsteadOfStrandingAColumn() {
        var narrow = config
        narrow.columns = 3
        let layout = BentoLayout.make(
            inputs: [input(1400, 900, weight: 1.5), input(1400, 900, weight: 1.5), input(1400, 900, weight: 1.5)],
            config: narrow
        )
        XCTAssertEqual(layout.spans, [1, 1, 1])
        XCTAssertEqual(Set(layout.frames.map(\.minY)).count, 1)
    }

    func testStaggeredColumnsFallBackToTheLimitInsteadOfCollapsingToOneRow() {
        let screen = CGSize(width: 1728, height: 1117)
        let rows: [(String, String, CGFloat, CGFloat)] = [
            ("com.apple.Safari", "Safari", 1440, 900), ("com.apple.dt.Xcode", "Xcode", 1500, 950),
            ("com.mitchellh.ghostty", "Ghostty", 1100, 700), ("com.apple.finder", "Finder", 800, 500),
            ("com.apple.Notes", "Notes", 700, 620), ("com.tinyspeck.slackmacgap", "Slack", 1200, 800),
            ("com.figma.Desktop", "Figma", 1600, 1000), ("com.google.Chrome", "Chrome", 1280, 800),
            ("com.apple.finder", "Finder", 420, 240), ("com.apple.TextEdit", "TextEdit", 600, 400),
        ]
        let inputs = rows.map { row in
            BentoInput(
                windowSize: CGSize(width: row.2, height: row.3),
                weight: BentoImportance.weight(
                    bundleID: row.0,
                    appName: row.1,
                    windowSize: CGSize(width: row.2, height: row.3),
                    screenSize: screen
                )
            )
        }
        var cfg = config
        cfg.baseThumbHeight = 130
        let layout = BentoLayout.make(inputs: inputs, config: cfg)
        XCTAssertGreaterThan(layout.contentSize.height, 1000)
        XCTAssertGreaterThanOrEqual(layout.fittedHeight(limit: 700), 700 * 0.6)
    }
}
