import AppKit
import Carbon.HIToolbox

/// A key plus modifiers, in Carbon key codes and modifier masks (what global hot keys are registered with).
struct KeyCombo: Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init(event: NSEvent) {
        self.init(keyCode: UInt32(event.keyCode), modifiers: Self.carbonModifiers(event.modifierFlags))
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        Self.modifierMap.reduce(0) { mask, entry in flags.contains(entry.flag) ? mask | entry.carbon : mask }
    }

    var modifierFlags: NSEvent.ModifierFlags {
        Self.modifierMap.reduce(into: []) { flags, entry in
            if modifiers & entry.carbon != 0 { flags.insert(entry.flag) }
        }
    }

    var isFunctionKey: Bool { Self.functionKeyNames[Int(keyCode)] != nil }

    /// A global shortcut needs ⌃, ⌥ or ⌘ (⇧ alone would swallow normal typing), unless it's an F-key.
    var isValidGlobalShortcut: Bool {
        isFunctionKey || modifiers & UInt32(controlKey | optionKey | cmdKey) != 0
    }

    var modifierSymbols: String {
        Self.modifierMap.filter { modifiers & $0.carbon != 0 }.map(\.symbol).joined()
    }

    /// The symbols ⌃⌥⇧⌘ for `flags`, in display order.
    static func modifierSymbols(for flags: NSEvent.ModifierFlags) -> String {
        Self.modifierMap.filter { flags.contains($0.flag) }.map(\.symbol).joined()
    }

    var displayString: String { modifierSymbols + Self.keyName(keyCode) }

    /// The key's label: a symbol for special keys, otherwise the character on the current keyboard layout.
    static func keyName(_ keyCode: UInt32) -> String {
        let code = Int(keyCode)
        if let name = functionKeyNames[code] ?? specialKeyNames[code] { return name }
        return character(for: keyCode)?.uppercased() ?? "#\(keyCode)"
    }

    /// In the standard display order: ⌃⌥⇧⌘.
    private static let modifierMap: [(flag: NSEvent.ModifierFlags, carbon: UInt32, symbol: String)] = [
        (.control, UInt32(controlKey), "⌃"),
        (.option, UInt32(optionKey), "⌥"),
        (.shift, UInt32(shiftKey), "⇧"),
        (.command, UInt32(cmdKey), "⌘"),
    ]

    private static let functionKeyNames: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15",
    ]

    private static let specialKeyNames: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: String(localized: "Space"), kVK_Delete: "⌫", kVK_Escape: "⎋",
        kVK_ForwardDelete: "⌦", kVK_ANSI_KeypadEnter: "⌤", kVK_LeftArrow: "←", kVK_RightArrow: "→",
        kVK_DownArrow: "↓", kVK_UpArrow: "↑", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]

    private static func character(for keyCode: UInt32) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
            let layoutData = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(layoutData).takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = data.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
            return UCKeyTranslate(
                layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, chars.count,
                &length, &chars)
        }
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: chars, count: length)
    }
}
