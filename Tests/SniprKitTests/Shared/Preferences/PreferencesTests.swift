import AppKit
import Carbon.HIToolbox
import XCTest
@testable import SniprKit

@MainActor
final class PreferencesTests: XCTestCase {
    func testValuesPersistAcrossLaunches() {
        let suite = MemoryStore()
        let prefs = Preferences(store: suite)
        prefs.askWhereToSave = true
        prefs.saveDirectory = URL(fileURLWithPath: "/tmp/shots", isDirectory: true)
        let hk = KeyCombo(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(controlKey | shiftKey))
        prefs.setShortcut(hk, for: .scrollingCapture)
        prefs.textLanguage = "ja-JP"
        prefs.capturedTextAction = .copyToClipboard
        prefs.closesAfterCopyingColor = true
        prefs.historyLimit = 12

        let reloaded = Preferences(store: suite)
        XCTAssertTrue(reloaded.askWhereToSave)
        XCTAssertEqual(reloaded.saveDirectory.path, "/tmp/shots")
        XCTAssertEqual(reloaded.shortcut(for: .scrollingCapture), hk)
        XCTAssertEqual(reloaded.shortcut(for: .captureArea), ShortcutAction.captureArea.defaultShortcut)
        XCTAssertEqual(reloaded.textLanguage, "ja-JP")
        XCTAssertEqual(reloaded.capturedTextAction, .copyToClipboard)
        XCTAssertTrue(reloaded.closesAfterCopyingColor)
        XCTAssertEqual(reloaded.historyLimit, 12)

        reloaded.setShortcut(nil, for: .scrollingCapture)
        let cleared = Preferences(store: suite)
        XCTAssertNil(cleared.shortcut(for: .scrollingCapture))
        XCTAssertEqual(cleared.shortcut(for: .captureArea), ShortcutAction.captureArea.defaultShortcut)
    }
}
