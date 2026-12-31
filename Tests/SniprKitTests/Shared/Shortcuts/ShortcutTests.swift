import AppKit
import Carbon.HIToolbox
import XCTest
@testable import SniprKit

@MainActor
final class KeyComboTests: XCTestCase {
    func testDisplayStringUsesStandardModifierOrder() {
        let hk = KeyCombo(keyCode: 0 /* A */, modifiers: UInt32(cmdKey | shiftKey | controlKey | optionKey))
        XCTAssertTrue(hk.displayString.hasPrefix("⌃⌥⇧⌘"))
        XCTAssertEqual(KeyCombo(keyCode: 99, modifiers: 0).displayString, "F3")
    }

    func testValidity() {
        XCTAssertFalse(KeyCombo(keyCode: 0, modifiers: 0).isValidGlobalShortcut)
        XCTAssertFalse(KeyCombo(keyCode: 0, modifiers: UInt32(shiftKey)).isValidGlobalShortcut)
        XCTAssertTrue(KeyCombo(keyCode: 0, modifiers: UInt32(controlKey | shiftKey)).isValidGlobalShortcut)
        XCTAssertTrue(KeyCombo(keyCode: 99, modifiers: 0).isValidGlobalShortcut)
    }

    func testCarbonModifierConversion() {
        XCTAssertEqual(KeyCombo.carbonModifiers([.command, .option]), UInt32(cmdKey | optionKey))
    }
}

@MainActor
final class ShortcutSettingsTests: XCTestCase {
    func testCaptureAreaMayHaveNoShortcutAndStaysCleared() {
        let store = MemoryStore()
        let prefs = Preferences(store: store)
        XCTAssertEqual(prefs.shortcut(for: .captureArea), ShortcutAction.captureArea.defaultShortcut)
        let registry = ShortcutRegistry(preferences: prefs, hotKeys: HotKeyCenter())
        XCTAssertEqual(registry.update(.captureArea, to: nil), .ok)
        XCTAssertNil(prefs.shortcut(for: .captureArea))
        XCTAssertNil(Preferences(store: store).shortcut(for: .captureArea), "the cleared shortcut is kept")
    }

    func testTheSameShortcutCannotBeUsedTwice() {
        let prefs = Preferences(store: MemoryStore())
        let registry = ShortcutRegistry(preferences: prefs, hotKeys: HotKeyCenter())
        // ⌃⇧A belongs to Capture Area by default.
        XCTAssertEqual(
            registry.update(.scrollingCapture, to: ShortcutAction.captureArea.defaultShortcut), .usedBy(.captureArea))
        XCTAssertNil(prefs.shortcut(for: .scrollingCapture))
    }

    func testUnavailableSavedShortcutCanBeRetriedAndCleared() throws {
        _ = NSApplication.shared
        let store = MemoryStore()
        let prefs = Preferences(store: store)
        let combo = KeyCombo(keyCode: UInt32(kVK_F15), modifiers: UInt32(cmdKey | shiftKey | optionKey | controlKey))
        prefs.setShortcut(combo, for: .captureArea)
        let writes = store.writeCount
        let keys = HotKeyCenter()
        let registry = ShortcutRegistry(preferences: prefs, hotKeys: keys)
        // Carbon rejects a second registration of the same combination within this process.
        let occupied = try XCTUnwrap(keys.register(combo) {})
        registry.start { _ in }
        XCTAssertEqual(registry.unavailable, [.captureArea])
        XCTAssertEqual(prefs.shortcut(for: .captureArea), combo)
        registry.suspend()
        XCTAssertEqual(registry.update(.captureArea, to: combo), .inUse)
        XCTAssertEqual(registry.unavailable, [.captureArea])
        keys.unregister(occupied)
        XCTAssertEqual(registry.update(.captureArea, to: combo), .ok)
        XCTAssertTrue(registry.unavailable.isEmpty)
        XCTAssertEqual(registry.update(.captureArea, to: combo), .ok, "an already registered key is a no-op")
        XCTAssertEqual(store.writeCount, writes)

        registry.suspend()
        XCTAssertTrue(registry.unavailable.isEmpty, "pausing for recording isn't a registration failure")
        let takenAgain = try XCTUnwrap(keys.register(combo) {})
        defer { keys.unregister(takenAgain) }
        registry.resume()
        XCTAssertEqual(registry.unavailable, [.captureArea])
        XCTAssertEqual(registry.update(.captureArea, to: nil), .ok)
        XCTAssertTrue(registry.unavailable.isEmpty)
        XCTAssertNil(prefs.shortcut(for: .captureArea))
    }
}

@MainActor
final class ShortcutRecorderTests: XCTestCase {
    private var window: NSWindow!
    private var recorder: ShortcutRecorderView!
    private var recorded: [KeyCombo?] = []
    private var recordingStates: [Bool] = []
    private var errorMessage: String?
    private var result: ShortcutRegistry.UpdateResult = .ok
    private let captureArea = KeyCombo(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(controlKey | shiftKey))

    override func setUp() async throws {
        _ = NSApplication.shared
        window = SettingsWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 50), styleMask: .borderless,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        recorder = ShortcutRecorderView(frame: NSRect(x: 0, y: 0, width: 150, height: 24))
        recorder.shortcut = captureArea
        recorder.onChange = { [weak self] in
            self?.recorded.append($0)
            return self?.result ?? .ok
        }
        recorder.onRecording = { [weak self] in self?.recordingStates.append($0) }
        recorder.onError = { [weak self] in self?.errorMessage = $0 }
        window.contentView?.addSubview(recorder)
        window.orderFront(nil)
    }

    /// As a click on the box does.
    private func startRecording() { recorder.mouseDown(with: mouseEvent(.leftMouseDown, .zero)) }

    override func tearDown() async throws {
        window?.close()
    }

    private func key(_ keyCode: Int, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
            isARepeat: false, keyCode: UInt16(keyCode))!
    }

    func testTheClearButtonClearsTheShortcut() {
        XCTAssertFalse(recorder.clearButton.isHidden)
        recorder.clearButton.performClick(nil)
        XCTAssertEqual(recorded.count, 1, "clicking ⓧ clears; it doesn't start recording")
        XCTAssertNil(recorded.first!)
        XCTAssertEqual(recordingStates, [])
    }

    func testDeleteClearsTheShortcutEvenForCaptureArea() {
        startRecording()
        recorder.keyDown(with: key(kVK_Delete))
        XCTAssertEqual(recorded.count, 1)
        XCTAssertNil(recorded.first!, "⌫ clears the shortcut")
        XCTAssertEqual(recordingStates, [true, false])
    }

    func testAValidCombinationIsRecorded() {
        startRecording()
        XCTAssertTrue(recorder.clearButton.isHidden)
        recorder.keyDown(with: key(kVK_ANSI_S, [.control, .shift]))
        XCTAssertEqual(
            recorded.first!, KeyCombo(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(controlKey | shiftKey)))
        XCTAssertEqual(recordingStates, [true, false], "recording ends once the shortcut is set")
        XCTAssertFalse(recorder.clearButton.isHidden)
    }

    func testACombinationWithoutControlOptionOrCommandIsRejected() {
        startRecording()
        recorder.keyDown(with: key(kVK_ANSI_S, .shift))
        XCTAssertNotNil(errorMessage)
        XCTAssertTrue(recorded.isEmpty)
        XCTAssertEqual(recordingStates, [true], "recording continues after a rejected combination")
        recorder.keyDown(with: key(kVK_F3))
        XCTAssertEqual(recorded, [KeyCombo(keyCode: UInt32(kVK_F3), modifiers: 0)])
        XCTAssertEqual(recordingStates, [true, false])
    }

    func testConflictNamesTheActionAndAllowsRetryWithoutReleasingCommand() {
        startRecording()
        result = .usedBy(.scrollingCapture)
        let conflict = key(kVK_ANSI_S, .command)
        XCTAssertTrue(recorder.performKeyEquivalent(with: conflict))
        XCTAssertTrue(errorMessage?.contains(ShortcutAction.scrollingCapture.title) == true)
        XCTAssertEqual(recorder.displayedShortcut, KeyCombo(event: conflict))
        XCTAssertEqual(recorder.shortcut, captureArea)
        XCTAssertEqual(recordingStates, [true])

        result = .ok
        let retry = key(kVK_ANSI_D, .command)
        XCTAssertTrue(recorder.performKeyEquivalent(with: retry))
        XCTAssertEqual(recorded, [KeyCombo(event: conflict), KeyCombo(event: retry)])
        XCTAssertEqual(recordingStates, [true, false])
    }

    func testReleasingModifiersKeepsTheErrorUntilANewAttempt() {
        startRecording()
        result = .inUse
        let conflict = key(kVK_ANSI_S, [.option, .shift])
        recorder.keyDown(with: conflict)
        recorder.flagsChanged(with: key(kVK_Shift, .option))
        recorder.flagsChanged(with: key(kVK_Option))
        XCTAssertNotNil(errorMessage)
        XCTAssertEqual(recorder.displayedShortcut, KeyCombo(event: conflict))
        recorder.flagsChanged(with: key(kVK_Option, .option))
        XCTAssertNil(errorMessage)
        XCTAssertNil(recorder.displayedShortcut)
        XCTAssertEqual(recordingStates, [true])
        recorder.keyDown(with: key(kVK_Escape))
        XCTAssertEqual(recorder.displayedShortcut, captureArea)
        XCTAssertEqual(recordingStates, [true, false])
    }

    func testForwardDeleteClearsAfterConflict() {
        startRecording()
        result = .inUse
        recorder.keyDown(with: key(kVK_ANSI_S, .command))
        result = .ok
        recorder.keyDown(with: key(kVK_ForwardDelete))
        XCTAssertEqual(recorded.count, 2)
        XCTAssertNil(recorded.last!)
        XCTAssertEqual(recordingStates, [true, false])
    }

    func testSwitchingRecordersEndsTheFirstBeforeStartingTheNext() {
        let next = ShortcutRecorderView(frame: NSRect(x: 0, y: 25, width: 150, height: 24))
        next.onRecording = recorder.onRecording
        window.contentView?.addSubview(next)
        startRecording()
        recorder.keyDown(with: key(kVK_ANSI_S))
        next.mouseDown(with: mouseEvent(.leftMouseDown, CGPoint(x: 5, y: 30)))
        XCTAssertEqual(recordingStates, [true, false, true])
        XCTAssertTrue(window.firstResponder === next)
        XCTAssertEqual(recorder.displayedShortcut, captureArea)
        next.mouseDown(with: mouseEvent(.leftMouseDown, CGPoint(x: 5, y: 30)))
        XCTAssertEqual(recordingStates, [true, false, true, false])
    }

    func testClickingOutsideLosingFocusAndClosingCancelRecording() {
        startRecording()
        recorder.keyDown(with: key(kVK_ANSI_S))
        window.sendEvent(mouseEvent(.leftMouseDown, CGPoint(x: 170, y: 30)))
        XCTAssertEqual(recorder.displayedShortcut, captureArea)
        XCTAssertEqual(recordingStates, [true, false])
        startRecording()
        window.resignKey()
        XCTAssertEqual(recordingStates, [true, false, true, false])
        startRecording()
        window.close()
        XCTAssertEqual(recordingStates, [true, false, true, false, true, false])
        XCTAssertTrue(recorded.isEmpty)
    }

    func testEscapeCancelsWithoutChangingTheShortcut() {
        startRecording()
        recorder.keyDown(with: key(kVK_Escape))
        XCTAssertTrue(recorded.isEmpty)
        XCTAssertEqual(recordingStates, [true, false])
    }
}
