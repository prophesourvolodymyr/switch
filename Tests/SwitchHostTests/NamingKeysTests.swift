import AppKit
import XCTest
@testable import SwitchinTosh

@MainActor
final class NamingKeysTests: XCTestCase {
    private final class Recorder {
        var named = 0
        var inputs: [HotkeyManager.NamingKey] = []
        var appended: [Character] = []
        var committed = 0
        var advanced = 0
    }

    private func pinInputModes() {
        let defaults = UserDefaults.standard
        let keys = [SwitchPreferences.typeToFilterKey, SwitchPreferences.vimNavigationKey, SwitchPreferences.homeRowSelectionKey]
        let saved = keys.map { ($0, defaults.object(forKey: $0)) }
        defaults.set(true, forKey: SwitchPreferences.typeToFilterKey)
        defaults.set(false, forKey: SwitchPreferences.vimNavigationKey)
        defaults.set(false, forKey: SwitchPreferences.homeRowSelectionKey)
        addTeardownBlock {
            for (key, value) in saved {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
    }

    private func manager(sticky: Bool) -> (HotkeyManager, Recorder) {
        pinInputModes()
        let recorder = Recorder()
        let hotkey = HotkeyManager()
        hotkey.onNameSelected = { recorder.named += 1 }
        hotkey.onNamingInput = { recorder.inputs.append($0) }
        hotkey.onFilterAppend = { recorder.appended.append($0) }
        hotkey.onCommit = { _ in recorder.committed += 1 }
        hotkey.onAdvance = { _, _ in recorder.advanced += 1 }
        hotkey.armForTesting(sticky: sticky)
        return (hotkey, recorder)
    }

    private func key(_ code: Int, _ text: String, flags: CGEventFlags = []) -> CGEvent {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true)!
        var chars = Array(text.utf16)
        event.keyboardSetUnicodeString(stringLength: chars.count, unicodeString: &chars)
        event.flags = flags
        return event
    }

    private func modifierRelease() -> CGEvent {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: 55, keyDown: false)!
        event.flags = []
        return event
    }

    private func settle() {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    }

    func testControlCommandANamesTheSelectionWhileTheActivationKeyIsHeld() {
        let (hotkey, recorder) = manager(sticky: false)

        XCTAssertTrue(hotkey.handleForTesting(type: .keyDown, event: key(0, "a", flags: [.maskCommand, .maskControl])))
        settle()

        XCTAssertEqual(recorder.named, 1)
        XCTAssertTrue(recorder.appended.isEmpty)
        XCTAssertEqual(recorder.committed, 0)
    }

    func testControlAAloneNamesTheSelectionOnceThePickerIsSticky() {
        let (hotkey, recorder) = manager(sticky: true)

        XCTAssertTrue(hotkey.handleForTesting(type: .keyDown, event: key(0, "a", flags: [.maskControl])))
        settle()

        XCTAssertEqual(recorder.named, 1)
        XCTAssertTrue(recorder.appended.isEmpty)
    }

    func testPlainCommandAStillTypesALetterWhileTheActivationKeyIsHeld() {
        let (hotkey, recorder) = manager(sticky: false)

        XCTAssertTrue(hotkey.handleForTesting(type: .keyDown, event: key(0, "a", flags: [.maskCommand])))
        settle()

        XCTAssertEqual(recorder.named, 0)
        XCTAssertEqual(recorder.appended, ["a"])
    }

    func testControlAIsNotTheNamingKeyWhenAnotherModifierIsAlsoDown() {
        let (hotkey, recorder) = manager(sticky: false)

        _ = hotkey.handleForTesting(type: .keyDown, event: key(0, "a", flags: [.maskCommand, .maskControl, .maskAlternate]))
        settle()

        XCTAssertEqual(recorder.named, 0)
    }

    func testControlAWinsOverHomeRowSelection() {
        let (hotkey, recorder) = manager(sticky: true)
        UserDefaults.standard.set(true, forKey: SwitchPreferences.homeRowSelectionKey)
        var picked = 0
        hotkey.onPickIndex = { _ in picked += 1 }

        XCTAssertTrue(hotkey.handleForTesting(type: .keyDown, event: key(0, "a", flags: [.maskControl])))
        settle()

        XCTAssertEqual(recorder.named, 1)
        XCTAssertEqual(picked, 0)
    }

    func testControlChordsAreNotTypedIntoAName() {
        let (hotkey, recorder) = manager(sticky: false)
        XCTAssertTrue(hotkey.beginTextCapture())

        XCTAssertTrue(hotkey.handleForTesting(type: .keyDown, event: key(5, "g", flags: [.maskCommand, .maskControl])))
        XCTAssertTrue(hotkey.handleForTesting(type: .keyDown, event: key(5, "g", flags: [.maskCommand])))
        settle()

        XCTAssertEqual(recorder.inputs, [.character("g")])
    }

    func testNamingReadsLettersDigitsAndEditingKeysAndSwallowsEverythingElse() {
        let (hotkey, recorder) = manager(sticky: false)
        XCTAssertTrue(hotkey.beginTextCapture())
        XCTAssertTrue(hotkey.isStickyForTesting)

        let held: CGEventFlags = [.maskCommand]
        for event in [
            key(5, "g", flags: held),
            key(18, "1", flags: held),
            key(49, " ", flags: held),
            key(36, "\r", flags: held),
            key(53, "", flags: held),
            key(51, "", flags: held),
        ] {
            XCTAssertTrue(hotkey.handleForTesting(type: .keyDown, event: event))
        }
        XCTAssertTrue(hotkey.handleForTesting(type: .keyDown, event: key(48, "\t", flags: held)))
        settle()

        XCTAssertEqual(recorder.inputs, [.character("g"), .character("1"), .character(" "), .commit, .escape, .backspace])
        XCTAssertTrue(recorder.appended.isEmpty)
        XCTAssertEqual(recorder.advanced, 0)
        XCTAssertEqual(recorder.committed, 0)
    }

    func testReleasingTheActivationKeyCommitsOnlyWhenNothingIsBeingNamed() {
        let (plain, plainRecorder) = manager(sticky: false)
        _ = plain.handleForTesting(type: .flagsChanged, event: modifierRelease())
        settle()
        XCTAssertEqual(plainRecorder.committed, 1)

        let (naming, namingRecorder) = manager(sticky: false)
        XCTAssertTrue(naming.beginTextCapture())
        _ = naming.handleForTesting(type: .flagsChanged, event: modifierRelease())
        settle()
        XCTAssertEqual(namingRecorder.committed, 0)
        XCTAssertTrue(naming.isArmedForTesting)
    }

    func testTypingGoesBackToTheSearchBarWhenNamingEnds() {
        let (hotkey, recorder) = manager(sticky: false)
        XCTAssertTrue(hotkey.beginTextCapture())
        hotkey.endTextCapture()

        XCTAssertTrue(hotkey.handleForTesting(type: .keyDown, event: key(5, "g")))
        settle()

        XCTAssertEqual(recorder.appended, ["g"])
        XCTAssertTrue(recorder.inputs.isEmpty)
    }

    func testNamingRefusesToCaptureKeysWhenThePickerIsNotArmed() {
        pinInputModes()
        XCTAssertFalse(HotkeyManager().beginTextCapture())
    }
}
