import AppKit
import Observation

/// The app's settings. Values are loaded once and written back to the store as they change; views bind
/// to the properties directly (it's `@Observable`), so there is no second copy to keep in sync.
/// Per-tool styles live in `ToolPreferences`.
@Observable
final class Preferences {
    private enum Key {
        static let saveDirectory = "saveDirectory"
        static let askWhereToSave = "askWhereToSave"
        static let appearance = "appearance"
        static let closesAfterCopyingColor = "closesAfterCopyingColor"
        static let textLanguage = "textLanguage"
        static let capturedTextAction = "capturedTextAction"
        static let historyLimit = "historyLimit"
        static func shortcut(_ action: ShortcutAction) -> String { "shortcut.\(action.rawValue)" }
    }

    @ObservationIgnored private let store: KeyValueStore

    /// Where Save writes when `askWhereToSave` is off.
    var saveDirectory: URL {
        didSet { store.set(saveDirectory.path, forKey: Key.saveDirectory) }
    }

    /// When true, Save shows a save panel instead of writing to `saveDirectory`.
    var askWhereToSave: Bool {
        didSet { store.set(askWhereToSave, forKey: Key.askWhereToSave) }
    }

    var appearance: AppearanceMode {
        didSet {
            store.set(appearance.rawValue, forKey: Key.appearance)
            appearance.apply()
        }
    }

    /// Copying a color (C) before selecting a region ends the capture: a color picker only.
    var closesAfterCopyingColor: Bool {
        didSet { store.set(closesAfterCopyingColor, forKey: Key.closesAfterCopyingColor) }
    }

    /// The language Extract Text reads, an id from `TextRecognizer.languages`; nil detects it from the text.
    var textLanguage: String? {
        didSet { store.set(textLanguage, forKey: Key.textLanguage) }
    }

    var capturedTextAction: CapturedTextAction {
        didSet { store.set(capturedTextAction.rawValue, forKey: Key.capturedTextAction) }
    }

    /// How many captures History keeps, within `historyLimits` (Settings offers only those); 0 keeps none.
    var historyLimit: Int {
        didSet { store.set(historyLimit, forKey: Key.historyLimit) }
    }
    static let historyLimits = 0...100

    /// Each action's shortcut; actions without one have no entry.
    private(set) var shortcuts: [ShortcutAction: KeyCombo]

    init(store: KeyValueStore) {
        self.store = store
        saveDirectory =
            store.string(forKey: Key.saveDirectory).map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        askWhereToSave = store.bool(forKey: Key.askWhereToSave)
        appearance = store.string(forKey: Key.appearance).flatMap(AppearanceMode.init(rawValue:)) ?? .system
        closesAfterCopyingColor = store.bool(forKey: Key.closesAfterCopyingColor)
        textLanguage = store.string(forKey: Key.textLanguage)
        capturedTextAction =
            store.string(forKey: Key.capturedTextAction).flatMap(CapturedTextAction.init(rawValue:)) ?? .showInWindow
        let historyLimit = store.object(forKey: Key.historyLimit) as? Int ?? 15
        self.historyLimit = min(max(historyLimit, Self.historyLimits.lowerBound), Self.historyLimits.upperBound)
        shortcuts = Dictionary(
            uniqueKeysWithValues: ShortcutAction.allCases.compactMap { action in
                Self.loadShortcut(for: action, from: store).map { (action, $0) }
            })
    }

    func shortcut(for action: ShortcutAction) -> KeyCombo? { shortcuts[action] }

    func setShortcut(_ combo: KeyCombo?, for action: ShortcutAction) {
        shortcuts[action] = combo
        // An empty array records "cleared on purpose", as opposed to "never set" (use the default).
        store.set(combo.map { [Int($0.keyCode), Int($0.modifiers)] } ?? [], forKey: Key.shortcut(action))
    }

    private static func loadShortcut(for action: ShortcutAction, from store: KeyValueStore) -> KeyCombo? {
        guard let stored = store.object(forKey: Key.shortcut(action)) as? [Int] else { return action.defaultShortcut }
        guard stored.count == 2 else { return nil }
        return KeyCombo(keyCode: UInt32(stored[0]), modifiers: UInt32(stored[1]))
    }
}

/// App-wide light / dark mode. `.system` follows the macOS setting.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }

    var title: String {
        switch self {
        case .system: String(localized: "System")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }

    func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// What Extract Text does with the text it reads.
enum CapturedTextAction: String, CaseIterable, Identifiable {
    /// Open it in a window to check, edit or read again, then copy.
    case showInWindow
    case copyToClipboard

    var id: Self { self }

    var title: String {
        switch self {
        case .showInWindow: String(localized: "Show in Window")
        case .copyToClipboard: String(localized: "Copy to Clipboard")
        }
    }
}

/// The persistence the settings stores need. `UserDefaults` in the app; tests use an in-memory store
/// so running them never writes files to ~/Library/Preferences.
protocol KeyValueStore: AnyObject {
    func object(forKey key: String) -> Any?
    func string(forKey key: String) -> String?
    func bool(forKey key: String) -> Bool
    func integer(forKey key: String) -> Int
    func set(_ value: Any?, forKey key: String)
}

extension UserDefaults: KeyValueStore {}
