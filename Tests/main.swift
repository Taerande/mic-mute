import Foundation
import Carbon.HIToolbox

// Smoke tests for pure logic (compiled together with Sources/Core.swift).
var failures = 0
func check(_ cond: Bool, _ name: String) {
    print((cond ? "PASS " : "FAIL ") + name)
    if !cond { failures += 1 }
}

// MuteLogic
check(MuteLogic.isMuted(hardwareMute: true, volume: 0.7), "hw mute => muted")
check(MuteLogic.isMuted(hardwareMute: false, volume: 0), "vol 0 => muted")
check(MuteLogic.isMuted(hardwareMute: nil, volume: 0.0005), "vol ~0 => muted")
check(!MuteLogic.isMuted(hardwareMute: false, volume: 0.5), "vol 0.5 => not muted")
check(!MuteLogic.isMuted(hardwareMute: nil, volume: nil), "no controls => not muted")
check(MuteLogic.volumeToRemember(current: 0.6, previouslySaved: 0.3) == 0.6, "remember current non-zero")
check(MuteLogic.volumeToRemember(current: 0, previouslySaved: 0.3) == 0.3, "keep previous when current 0")
check(MuteLogic.volumeToRemember(current: nil, previouslySaved: nil) == nil, "nothing to remember")
check(MuteLogic.restoreVolume(saved: nil) == 0.8, "restore default 0.8")
check(MuteLogic.restoreVolume(saved: 0) == 0.8, "restore default when saved 0")
check(MuteLogic.restoreVolume(saved: 0.42) == 0.42, "restore saved")

// VolumeMemory persistence
let suite = "micmute.tests.\(UUID().uuidString)"
let d = UserDefaults(suiteName: suite)!
let m1 = VolumeMemory(defaults: d)
check(m1.saved == nil, "memory empty initially")
m1.remember(current: 0.55)
m1.remember(current: 0)            // muting twice must not overwrite with 0
check(m1.saved == 0.55, "memory keeps last non-zero")
check(VolumeMemory(defaults: d).saved == 0.55, "memory persisted in UserDefaults")
d.removePersistentDomain(forName: suite)

// Shortcut
check(Shortcut.default.displayString == "⌃⌥M", "default ⌃⌥M")
let cmdShiftM = Shortcut(keyCode: UInt32(kVK_ANSI_M), modifiers: UInt32(cmdKey | shiftKey))
check(cmdShiftM.displayString == "⇧⌘M", "⌘⇧M display")
check(Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey)).displayString == "⌥Space", "⌥Space display")
let f5 = Shortcut(keyCode: UInt32(kVK_F5), modifiers: 0)
check(f5.isValid && f5.displayString == "F5", "F5 alone valid")
check(!Shortcut(keyCode: UInt32(kVK_ANSI_M), modifiers: 0).isValid, "plain M invalid")
check(Shortcut.deserialize(cmdShiftM.serialized()) == cmdShiftM, "round-trip serialization")
check(Shortcut.deserialize(Data("garbage".utf8)) == nil, "garbage => nil")
let d2 = UserDefaults(suiteName: suite + ".s")!
check(Shortcut.load(from: d2) == .default, "load falls back to default")
f5.save(to: d2)
check(Shortcut.load(from: d2) == f5, "save/load F5")
d2.removePersistentDomain(forName: suite + ".s")

print(failures == 0 ? "ALL PASS" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
