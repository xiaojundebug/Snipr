import Carbon.HIToolbox

/// The virtual key codes Snipr handles, typed as `NSEvent.keyCode` (Carbon's `kVK_*` constants are `Int`).
enum KeyCode {
    static let escape = UInt16(kVK_Escape)
    static let delete = UInt16(kVK_Delete)  // ⌫
    static let forwardDelete = UInt16(kVK_ForwardDelete)  // ⌦
    static let `return` = UInt16(kVK_Return)
    static let keypadEnter = UInt16(kVK_ANSI_KeypadEnter)

    static let a = UInt16(kVK_ANSI_A)
    static let c = UInt16(kVK_ANSI_C)
    static let e = UInt16(kVK_ANSI_E)
    static let l = UInt16(kVK_ANSI_L)
    static let m = UInt16(kVK_ANSI_M)
    static let n = UInt16(kVK_ANSI_N)
    static let o = UInt16(kVK_ANSI_O)
    static let p = UInt16(kVK_ANSI_P)
    static let r = UInt16(kVK_ANSI_R)
    static let s = UInt16(kVK_ANSI_S)
    static let t = UInt16(kVK_ANSI_T)
    static let v = UInt16(kVK_ANSI_V)
    static let z = UInt16(kVK_ANSI_Z)

    static let equal = UInt16(kVK_ANSI_Equal)
    static let minus = UInt16(kVK_ANSI_Minus)
    static let zero = UInt16(kVK_ANSI_0)
    static let keypadPlus = UInt16(kVK_ANSI_KeypadPlus)
    static let keypadMinus = UInt16(kVK_ANSI_KeypadMinus)
    static let keypadZero = UInt16(kVK_ANSI_Keypad0)

    static let leftArrow = UInt16(kVK_LeftArrow)
    static let rightArrow = UInt16(kVK_RightArrow)
    static let downArrow = UInt16(kVK_DownArrow)
    static let upArrow = UInt16(kVK_UpArrow)

    static let leftShift = UInt16(kVK_Shift)
    static let rightShift = UInt16(kVK_RightShift)
}
