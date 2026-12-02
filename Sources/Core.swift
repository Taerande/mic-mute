import Foundation
import Carbon.HIToolbox

// MARK: - Mute/restore state logic (pure, unit-testable)

enum MuteLogic {
    static let defaultRestoreVolume: Float = 0.8
    static let silentThreshold: Float = 0.001

    /// A device counts as muted when hardware mute is on, or the input volume is (practically) zero.
    static func isMuted(hardwareMute: Bool?, volume: Float?) -> Bool {
        if hardwareMute == true { return true }
        if let v = volume, v <= silentThreshold { return true }
        return false
    }

    /// Volume to remember right before muting. Keeps the previous remembered value when current is ~0.
    static func volumeToRemember(current: Float?, previouslySaved: Float?) -> Float? {
        if let c = current, c > silentThreshold { return min(max(c, 0), 1) }
        return previouslySaved
    }

    /// Volume to apply when unmuting.
    static func restoreVolume(saved: Float?) -> Float {
        guard let s = saved, s > silentThreshold else { return defaultRestoreVolume }
        return min(max(s, 0), 1)
    }
}

final class VolumeMemory {
    private let defaults: UserDefaults
    private let key = "savedInputVolume"
    private var cached: Float?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if defaults.object(forKey: key) != nil { cached = defaults.float(forKey: key) }
    }

    var saved: Float? { cached }

    func remember(current: Float?) {
        guard let v = MuteLogic.volumeToRemember(current: current, previouslySaved: cached) else { return }
        cached = v
        defaults.set(v, forKey: key)
    }
}

// MARK: - Shortcut model + serialization

struct Shortcut: Equatable, Codable {
    var keyCode: UInt32
    var modifiers: UInt32   // Carbon modifier flags (cmdKey, optionKey, controlKey, shiftKey)

    static let `default` = Shortcut(keyCode: UInt32(kVK_ANSI_M), modifiers: UInt32(controlKey | optionKey))
    static let defaultsKey = "hotKeyShortcut"

    static let functionKeyNames: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17",
        kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]

    static let specialKeyNames: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]

    static let ansiKeyNames: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E",
        kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J",
        kVK_ANSI_K: "K", kVK_ANSI_L: "L", kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O",
        kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X", kVK_ANSI_Y: "Y",
        kVK_ANSI_Z: "Z", kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
        kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8",
        kVK_ANSI_9: "9", kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[",
        kVK_ANSI_RightBracket: "]", kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",",
        kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/", kVK_ANSI_Backslash: "\\", kVK_ANSI_Grave: "`",
    ]

    var isFunctionKey: Bool { Shortcut.functionKeyNames[Int(keyCode)] != nil }

    /// Plain keys without modifiers would hijack typing; only F-keys may stand alone.
    var isValid: Bool { modifiers != 0 || isFunctionKey }

    var keyName: String {
        let k = Int(keyCode)
        return Shortcut.functionKeyNames[k] ?? Shortcut.specialKeyNames[k]
            ?? Shortcut.ansiKeyNames[k] ?? "Key\(keyCode)"
    }

    var modifierSymbols: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s
    }

    var displayString: String { modifierSymbols + keyName }

    func serialized() -> Data? { try? JSONEncoder().encode(self) }
    static func deserialize(_ data: Data?) -> Shortcut? {
        guard let d = data, let s = try? JSONDecoder().decode(Shortcut.self, from: d), s.isValid else { return nil }
        return s
    }

    static func load(from defaults: UserDefaults = .standard) -> Shortcut {
        deserialize(defaults.data(forKey: defaultsKey)) ?? .default
    }
    func save(to defaults: UserDefaults = .standard) {
        defaults.set(serialized(), forKey: Shortcut.defaultsKey)
    }
}
