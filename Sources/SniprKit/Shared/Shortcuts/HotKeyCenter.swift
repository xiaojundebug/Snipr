import AppKit
import Carbon.HIToolbox

/// System-wide hot keys via Carbon `RegisterEventHotKey`, which needs no Accessibility permission.
final class HotKeyCenter {
    struct Registration: Hashable {
        fileprivate let id: UInt32
    }

    private static let signature: OSType = 0x536E_7072  // 'Snpr'

    private var handlers: [UInt32: () -> Void] = [:]
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var nextID: UInt32 = 1
    private var eventHandler: EventHandlerRef?

    isolated deinit {
        refs.values.forEach { UnregisterEventHotKey($0) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    /// Nil if the combination is unavailable (e.g. taken by another app).
    func register(_ combo: KeyCombo, handler: @escaping () -> Void) -> Registration? {
        guard installEventHandlerIfNeeded() else { return nil }
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combo.keyCode, combo.modifiers, EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return nil }
        refs[id] = ref
        handlers[id] = handler
        return Registration(id: id)
    }

    func unregister(_ registration: Registration) {
        if let ref = refs.removeValue(forKey: registration.id) {
            let status = UnregisterEventHotKey(ref)
            if status != noErr { Log.settings.error("failed to unregister shortcut (status: \(status))") }
        }
        handlers.removeValue(forKey: registration.id)
    }

    private func installEventHandlerIfNeeded() -> Bool {
        if eventHandler != nil { return true }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // The C callback can't capture context; it finds this center through `userData`.
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData else { return noErr }
                let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
                if status == noErr {
                    DispatchQueue.main.async { [weak center] in center?.handlers[hotKeyID.id]?() }
                }
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        if status != noErr { Log.settings.error("failed to install shortcut handler (status: \(status))") }
        return status == noErr
    }
}
