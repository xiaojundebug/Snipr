import Carbon.HIToolbox
import Foundation
import Observation

/// Keeps every action's global hot key registered, in step with `Preferences`.
@Observable
final class ShortcutRegistry {
    enum UpdateResult: Equatable { case ok, inUse, usedBy(ShortcutAction) }

    private let preferences: Preferences
    private let hotKeys: HotKeyCenter
    @ObservationIgnored private var perform: (ShortcutAction) -> Void = { _ in }
    @ObservationIgnored private var registrations: [ShortcutAction: HotKeyCenter.Registration] = [:]
    /// Only failed registrations of saved shortcuts count, not the pause while recording.
    private(set) var unavailable: Set<ShortcutAction> = []

    init(preferences: Preferences, hotKeys: HotKeyCenter) {
        self.preferences = preferences
        self.hotKeys = hotKeys
    }

    /// Registers every shortcut; pressing one calls `perform` with its action.
    func start(perform: @escaping (ShortcutAction) -> Void) {
        self.perform = perform
        resume()
    }

    /// Pass nil to clear the shortcut. Failure leaves the saved shortcut and registration state unchanged.
    func update(_ action: ShortcutAction, to combo: KeyCombo?) -> UpdateResult {
        let changed = combo != preferences.shortcut(for: action)
        guard changed || unavailable.contains(action) else { return .ok }
        if let combo,
            let other = ShortcutAction.allCases.first(where: { $0 != action && preferences.shortcut(for: $0) == combo })
        {
            return .usedBy(other)
        }
        guard register(action, combo: combo) else { return .inUse }
        if changed { preferences.setShortcut(combo, for: action) }
        return .ok
    }

    /// Disables every shortcut while the user records a new one, so pressing an existing one records it.
    func suspend() {
        registrations.values.forEach(hotKeys.unregister)
        registrations.removeAll()
    }

    func resume() {
        for action in ShortcutAction.allCases where registrations[action] == nil {
            if !register(action, combo: preferences.shortcut(for: action)) {
                unavailable.insert(action)
                Log.settings.error("failed to register shortcut for \(action.rawValue, privacy: .public)")
            }
        }
    }

    /// Try the new key first. A failed attempt must neither drop an active key nor revive a suspended one.
    private func register(_ action: ShortcutAction, combo: KeyCombo?) -> Bool {
        let registration: HotKeyCenter.Registration?
        if let combo {
            registration = hotKeys.register(combo) { [weak self] in self?.perform(action) }
            guard registration != nil else { return false }
        } else {
            registration = nil
        }
        if let old = registrations[action] { hotKeys.unregister(old) }
        registrations[action] = registration
        unavailable.remove(action)
        return true
    }
}

/// What a global shortcut starts.
enum ShortcutAction: String, CaseIterable {
    case captureArea, scrollingCapture, captureText

    var title: String {
        switch self {
        case .captureArea: String(localized: "Capture Area")
        case .scrollingCapture: String(localized: "Scrolling Capture")
        case .captureText: String(localized: "Extract Text")
        }
    }

    var defaultShortcut: KeyCombo? {
        switch self {
        case .captureArea: KeyCombo(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(controlKey | shiftKey))
        case .scrollingCapture, .captureText: nil
        }
    }
}
