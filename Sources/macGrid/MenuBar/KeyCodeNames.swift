import AppKit
import Carbon.HIToolbox

/// Human-readable names for virtual key codes, plus modifier glyphs.
///
/// Printable keys are resolved against the user's **current keyboard layout**
/// (so a Spanish keyboard shows `Ñ` or `Ç` where a US one shows `;` or `\`);
/// only keys with no printable character (arrows, F-keys, ⏎…) come from a table.
enum KeyCodeNames {

    /// Keys that produce no useful character, or whose character is invisible.
    private static let special: [UInt16: String] = [
        36: "↩", 48: "⇥", 51: "⌫", 53: "⎋", 76: "⌤", 71: "⌧",
        114: "?⃝", 115: "↖", 116: "⇞", 117: "⌦", 119: "↘", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18",
        80: "F19", 90: "F20",
        // Numeric keypad
        82: "0⃣", 83: "1⃣", 84: "2⃣", 85: "3⃣", 86: "4⃣", 87: "5⃣", 88: "6⃣",
        89: "7⃣", 91: "8⃣", 92: "9⃣", 65: ".⃝", 67: "*⃝", 69: "+⃝", 75: "/⃝",
        78: "-⃝", 81: "=⃝"
    ]

    /// True for keys that are meaningful on their own (no modifier required).
    static func isFunctionKey(_ keyCode: UInt16) -> Bool {
        switch keyCode {
        case 122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111,
             105, 107, 113, 106, 64, 79, 80, 90:
            return true
        default:
            return false
        }
    }

    /// The character this key produces on the active layout, uppercased.
    private static func layoutCharacter(for keyCode: UInt16) -> String? {
        // Some input sources (e.g. CJK) have no layout data; fall back to the
        // ASCII-capable one so we still get sensible names.
        let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue()
            ?? TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue()
        guard let source,
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }

        let layoutData = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(layoutData) else { return nil }

        var deadKeyState: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) { layout in
            UCKeyTranslate(layout,
                           keyCode,
                           UInt16(kUCKeyActionDisplay),
                           0,                                   // no modifiers: the base key
                           UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysBit),
                           &deadKeyState,
                           chars.count,
                           &length,
                           &chars)
        }
        guard status == noErr, length > 0 else { return nil }

        let s = String(utf16CodeUnits: chars, count: length)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s.uppercased()
    }

    static func name(for keyCode: UInt16) -> String {
        if keyCode == 49 { return L("key.space") }
        if let s = special[keyCode] { return s }
        if let c = layoutCharacter(for: keyCode) { return c }
        return Lf("key.unknown", Int(keyCode))
    }

    static func modifierGlyphs(_ flags: NSEvent.ModifierFlags) -> String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        return s
    }

    static func describe(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> String {
        modifierGlyphs(modifiers) + name(for: keyCode)
    }
}
