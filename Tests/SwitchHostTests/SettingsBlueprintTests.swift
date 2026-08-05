import XCTest
@testable import SwitchinTosh

@MainActor
final class SettingsBlueprintTests: XCTestCase {
    func testBlueprintUsesStableEcosystemShapeAndOwnsHostSettings() throws {
        let blueprint = SwitchinToshSettingsBlueprint.make(
            launchAtLogin: true,
            autoUpdateCheck: false,
            prefs: SwitchPreferences.shared,
            accessibilityGranted: true,
            screenCaptureGranted: false
        )
        let items = blueprint.sections.flatMap(\.items)
        let ids = items.map(\.id)

        XCTAssertEqual(blueprint.id, "switchintosh.settings")
        XCTAssertEqual(blueprint.version, "1.0")
        XCTAssertEqual(ids.count, Set(ids).count)

        let host = try XCTUnwrap(blueprint.sections.first(where: { $0.id == "switchintosh.host" }))
        XCTAssertEqual(host.title, "Host")
        XCTAssertEqual(
            host.items.first(where: { $0.id == "switchintosh.host.launch-at-login" })?.control,
            .toggle
        )
        XCTAssertEqual(
            host.items.first(where: { $0.id == "switchintosh.host.accessibility" })?.control,
            .navigation(destination: "Connect iPhone")
        )

        let picker = blueprint.sections.first(where: { $0.id == "switchintosh.picker.sizing" })
        XCTAssertEqual(
            picker?.items.first(where: { $0.id == "switchintosh.picker.columns" })?.control,
            .slider(minimum: 3, maximum: 6, step: 1)
        )
    }
}
