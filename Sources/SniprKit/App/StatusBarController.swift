import AppKit

/// The menu bar item and its menu.
final class StatusBarController: NSObject, NSMenuDelegate {
    private let captures: CaptureCoordinator
    private let pins: PinManager
    private let preferences: Preferences
    private let settings: SettingsWindowController
    private let about: AboutWindowController
    private let history: HistoryWindowController
    private static let delays = [3, 5, 10]

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let captureItem = NSMenuItem(
        title: String(localized: "Capture Area"), action: #selector(captureArea), keyEquivalent: "")
    private lazy var delayedItem = makeDelayedItem()
    private lazy var scrollItem = makeItem(String(localized: "Scrolling Capture"), #selector(scrollingCapture))
    private lazy var textItem = makeItem(String(localized: "Extract Text"), #selector(captureText))
    private lazy var closePinsItem = makeItem(String(localized: "Close All Pins"), #selector(closePins))

    init(
        captures: CaptureCoordinator, pins: PinManager, preferences: Preferences, settings: SettingsWindowController,
        about: AboutWindowController, history: HistoryWindowController
    ) {
        self.captures = captures
        self.pins = pins
        self.preferences = preferences
        self.settings = settings
        self.about = about
        self.history = history
        super.init()
        item.button?.image = Icon.image(.app, size: 18)
        let menu = NSMenu()
        menu.delegate = self
        captureItem.target = self
        menu.autoenablesItems = false  // "Close All Pins" is enabled only when something is pinned
        menu.addItem(captureItem)
        menu.addItem(delayedItem)
        menu.addItem(scrollItem)
        menu.addItem(textItem)
        menu.addItem(.separator())
        menu.addItem(makeItem(String(localized: "History…"), #selector(openHistory)))
        menu.addItem(.separator())
        menu.addItem(closePinsItem)
        menu.addItem(.separator())
        menu.addItem(makeItem(String(localized: "Settings…"), #selector(openSettings), key: ","))
        menu.addItem(makeItem(String(localized: "About Snipr"), #selector(openAbout)))
        menu.addItem(makeItem(String(localized: "Quit Snipr"), #selector(quit), key: "q"))
        hideAutomaticIcons(in: menu)
        item.menu = menu
    }

    /// macOS 27+ adds icons to some standard items (e.g. a gear for "Settings…"); keep the menu text-only.
    private func hideAutomaticIcons(in menu: NSMenu) {
        guard #available(macOS 27.0, *) else { return }
        for item in menu.items { item.preferredImageVisibility = .hidden }
    }

    private func makeDelayedItem() -> NSMenuItem {
        let item = makeItem(String(localized: "Delayed Capture"), #selector(delayedCapture(_:)))
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        for seconds in Self.delays {
            let choice = makeItem(String(localized: "\(seconds) Seconds"), #selector(delayedCapture(_:)))
            choice.tag = seconds
            submenu.addItem(choice)
        }
        item.submenu = submenu
        return item
    }

    private func makeItem(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: action, keyEquivalent: key)
        mi.target = self
        return mi
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        closePinsItem.isEnabled = pins.hasPins
        show(.captureArea, on: captureItem)
        show(.scrollingCapture, on: scrollItem)
        show(.captureText, on: textItem)
        for item in [captureItem, delayedItem, scrollItem, textItem] { item.isEnabled = captures.canBeginCapture }
    }

    /// Shows the action's current shortcut next to its menu item (display only).
    private func show(_ action: ShortcutAction, on item: NSMenuItem) {
        item.title = action.title
        item.keyEquivalent = ""
        item.keyEquivalentModifierMask = []
        guard let shortcut = preferences.shortcut(for: action) else { return }
        let key = KeyCombo.keyName(shortcut.keyCode)
        if key.count == 1 {
            item.keyEquivalent = key.lowercased()
            item.keyEquivalentModifierMask = shortcut.modifierFlags
        } else {
            item.title = "\(action.title)  \(shortcut.displayString)"
        }
    }

    /// Let the menu disappear before freezing the screen or starting the countdown.
    private func beginAreaCapture(_ mode: AreaCaptureSession.Mode, after delay: TimeInterval = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [captures] in
            captures.beginAreaCapture(mode, after: delay)
        }
    }

    @objc private func captureArea() { beginAreaCapture(.image) }
    @objc private func scrollingCapture() {
        DispatchQueue.main.async { [captures] in captures.beginScrollingSelection() }
    }
    @objc private func captureText() { beginAreaCapture(.text) }

    @objc private func delayedCapture(_ sender: NSMenuItem) {
        guard sender.tag > 0 else { return }  // the parent item only opens the submenu
        beginAreaCapture(.image, after: TimeInterval(sender.tag))
    }

    @objc private func closePins() { pins.closeAll() }
    @objc private func openHistory() { history.show() }
    @objc private func openSettings() { settings.show() }
    @objc private func openAbout() { about.show() }
    @objc private func quit() { NSApp.terminate(nil) }
}
