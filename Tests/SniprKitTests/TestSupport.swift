import AppKit
@testable import SniprKit

/// A synthetic left-button mouse event at `p` (window coordinates).
func mouseEvent(
    _ type: NSEvent.EventType, _ p: CGPoint, clickCount: Int = 1,
    flags: NSEvent.ModifierFlags = []
) -> NSEvent {
    NSEvent.mouseEvent(
        with: type, location: p, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
        eventNumber: 0, clickCount: clickCount, pressure: 1)!
}

/// Settings storage kept in memory, so tests never touch ~/Library/Preferences.
final class MemoryStore: KeyValueStore {
    private var values: [String: Any] = [:]
    private(set) var writeCount = 0

    func object(forKey key: String) -> Any? { values[key] }
    func string(forKey key: String) -> String? { values[key] as? String }
    func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    func integer(forKey key: String) -> Int { values[key] as? Int ?? 0 }
    func set(_ value: Any?, forKey key: String) {
        writeCount += 1
        values[key] = value
    }
}
