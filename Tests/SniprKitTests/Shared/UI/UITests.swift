import AppKit
import XCTest
@testable import SniprKit

@MainActor
final class IconTests: XCTestCase {
    func testEveryIconParsesAsSVG() {
        for name in IconName.allCases {
            let image = NSImage(data: Data(name.svg.utf8))
            XCTAssertNotNil(image, name.rawValue)
            XCTAssertEqual(image?.size, NSSize(width: 24, height: 24), name.rawValue)
        }
    }
}

@MainActor
final class TooltipTests: XCTestCase {
    func testHintFollowsTheHoveredButtonAndStaysOnScreen() async throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main).frame
        let window = NSWindow(
            contentRect: NSRect(x: screen.minX + 200, y: screen.minY + 200, width: 200, height: 34),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let undo = IconButton(icon: .undo, tooltip: "Undo")
        let redo = IconButton(icon: .redo, tooltip: "Redo")
        for (i, button) in [undo, redo].enumerated() {
            button.frame = NSRect(x: CGFloat(i) * 34, y: 0, width: 34, height: 34)
            window.contentView?.addSubview(button)
        }
        window.orderFront(nil)

        undo.mouseEntered(with: crossing(.mouseEntered))
        XCTAssertNil(Tooltip.text)
        try await Task.sleep(for: Tooltip.delay + .milliseconds(200))
        XCTAssertEqual(Tooltip.text, "Undo")
        XCTAssertLessThan(Tooltip.frame.maxY, window.frame.minY)
        XCTAssertEqual(Tooltip.frame.midX, window.frame.minX + undo.frame.midX, accuracy: 1)

        // Moving to another button shows its hint immediately, above if there is no room below.
        undo.mouseExited(with: crossing(.mouseExited))
        XCTAssertNil(Tooltip.text)
        window.setFrameOrigin(CGPoint(x: window.frame.minX, y: screen.minY + 2))
        redo.mouseEntered(with: crossing(.mouseEntered))
        XCTAssertEqual(Tooltip.text, "Redo")
        XCTAssertGreaterThan(Tooltip.frame.minY, window.frame.maxY)
        redo.removeFromSuperview()
        XCTAssertNil(Tooltip.text)
    }

    private func crossing(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.enterExitEvent(
            with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            eventNumber: 0, trackingNumber: 0, userData: nil)!
    }
}

@MainActor
final class TextEditingShortcutsTests: XCTestCase {
    private func key(_ chars: String, _ flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
            context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: 0)!
    }

    func testSelectAllThenDeleteClearsTheField() {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 50), styleMask: .borderless,
            backing: .buffered, defer: false)
        let field = NSTextField(string: "Hello world")
        field.frame = NSRect(x: 0, y: 0, width: 200, height: 24)
        window.contentView?.addSubview(field)
        window.makeFirstResponder(field)
        let editor = field.currentEditor() as! NSTextView
        editor.selectedRange = NSRange(location: 0, length: 0)

        XCTAssertTrue(TextEditingShortcuts.handle(key("a", .command), in: window))
        XCTAssertEqual(editor.selectedRange, NSRange(location: 0, length: 11))
        editor.deleteBackward(nil)
        XCTAssertEqual(editor.string, "")

        XCTAssertFalse(TextEditingShortcuts.handle(key("s", .command), in: window))  // not an editing shortcut
        window.makeFirstResponder(nil)
        XCTAssertFalse(TextEditingShortcuts.handle(key("a", .command), in: window))  // not editing text
    }

    func testCommandWClosesAWindowUnlessAViewTakesIt() {
        _ = NSApplication.shared
        let window = StandardWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 50), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let recorder = ShortcutRecorderView(frame: NSRect(x: 0, y: 0, width: 150, height: 24))
        window.contentView?.addSubview(recorder)
        window.orderFront(nil)

        // Recording starts on a click: ⌘W is then the shortcut being recorded.
        recorder.mouseDown(
            with: NSEvent.mouseEvent(
                with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: 1)!)
        XCTAssertTrue(window.firstResponder === recorder)
        XCTAssertTrue(window.performKeyEquivalent(with: key("w", .command)))
        XCTAssertTrue(window.isVisible)

        window.makeFirstResponder(nil)
        XCTAssertTrue(window.performKeyEquivalent(with: key("w", .command)))
        XCTAssertFalse(window.isVisible)
    }
}
