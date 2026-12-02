import AppKit
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let audio = AudioController()
    private let hotKeys = HotKeyManager()
    private let hud = HUD()
    private var shortcut = Shortcut.load()
    private var shortcutWindow: ShortcutWindowController?
    private var registrationError: String?

    func applicationDidFinishLaunching(_ n: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        audio.onChange = { [weak self] in self?.updateIcon() }
        hotKeys.onPress = { [weak self] in self?.toggle() }

        let st = hotKeys.register(shortcut)
        if st != noErr {
            registrationError = "단축키 \(shortcut.displayString) 등록 실패(\(st)). 다른 앱이 사용 중일 수 있습니다."
            if shortcut != .default, hotKeys.register(.default) == noErr { shortcut = .default }
        }
        updateIcon()
        appLog("started: device=\(audio.deviceName) muted=\(audio.isMuted) hotkey=\(hotKeys.current?.displayString ?? "none") registerStatus=\(st)")
    }

    // MARK: Actions

    @objc func toggle() {
        guard audio.hasDevice else { hud.show(muted: true, text: "입력 장치 없음"); return }
        let target = !audio.isMuted
        if audio.setMuted(target) {
            hud.show(muted: target)
        } else {
            hud.show(muted: true, text: "이 장치는 음소거를 지원하지 않음")
        }
        updateIcon()
    }

    @objc func openShortcutSettings() {
        if shortcutWindow == nil {
            let wc = ShortcutWindowController()
            wc.currentProvider = { [weak self] in self?.shortcut ?? .default }
            wc.apply = { [weak self] s in self?.applyShortcut(s) }
            wc.onClose = { [weak self] in
                guard let self else { return }
                if self.hotKeys.current == nil { self.hotKeys.register(self.shortcut) }
            }
            shortcutWindow = wc
        }
        // Release the active hotkey while recording so pressing it reaches the recorder.
        hotKeys.unregister()
        shortcutWindow?.present()
    }

    /// Try the new shortcut; keep the old one on failure. Returns error text or nil.
    private func applyShortcut(_ s: Shortcut) -> String? {
        let st = hotKeys.register(s)
        guard st == noErr else {
            if hotKeys.current == nil { hotKeys.register(shortcut) } // ensure old stays active
            hotKeys.unregister() // still recording: keep it released until the window closes
            return "\(s.displayString) 등록 실패(\(st)): 다른 앱/시스템과 충돌할 수 있습니다. 이전 단축키 \(shortcut.displayString)를 유지합니다."
        }
        shortcut = s
        s.save()
        registrationError = nil
        hotKeys.unregister() // re-registered on window close
        return nil
    }

    @objc func toggleLogin(_ sender: NSMenuItem) {
        do { try LoginItem.setEnabled(!LoginItem.isEnabled) } catch {
            let a = NSAlert()
            a.messageText = "로그인 항목 설정 실패"
            a.informativeText = error.localizedDescription
            a.runModal()
        }
    }

    // MARK: UI

    private func updateIcon() {
        guard let button = statusItem?.button else { return }
        let muted = audio.isMuted
        if muted {
            let cfg = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
                .applying(.init(paletteColors: [.systemRed]))
            let img = NSImage(systemSymbolName: "mic.slash.fill", accessibilityDescription: "마이크 음소거됨")?
                .withSymbolConfiguration(cfg)
            img?.isTemplate = false
            button.image = img
            button.attributedTitle = NSAttributedString(string: " OFF", attributes: [
                .foregroundColor: NSColor.systemRed,
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .bold),
            ])
        } else {
            let img = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: "마이크 켜짐")
            img?.isTemplate = true
            button.image = img
            button.title = ""
        }
        button.imagePosition = .imageLeft
        button.toolTip = "MicMute — \(audio.deviceName): \(muted ? "음소거" : "켜짐")"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let muted = audio.isMuted
        let vol = audio.volume.map { String(format: "%.0f%%", $0 * 100) } ?? "-"
        let header = NSMenuItem(title: "\(audio.deviceName) — \(muted ? "음소거됨" : "켜짐") (입력 \(vol))", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        if let err = registrationError {
            let e = NSMenuItem(title: "⚠︎ \(err)", action: nil, keyEquivalent: "")
            e.isEnabled = false
            menu.addItem(e)
        }
        menu.addItem(.separator())

        let keyText = hotKeys.current?.displayString ?? shortcut.displayString
        let t = NSMenuItem(title: "\(muted ? "마이크 음소거 해제" : "마이크 음소거")    \(keyText)",
                           action: #selector(toggle), keyEquivalent: "")
        t.target = self
        menu.addItem(t)

        let s = NSMenuItem(title: "단축키 설정...", action: #selector(openShortcutSettings), keyEquivalent: "")
        s.target = self
        menu.addItem(s)

        let l = NSMenuItem(title: "로그인 시 자동 실행", action: #selector(toggleLogin(_:)), keyEquivalent: "")
        l.target = self
        l.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(l)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }
}

// MARK: - Entry

func appLog(_ msg: String) {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/MicMute.log")
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(msg)\n"
    if let h = try? FileHandle(forWritingTo: url) {
        h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
    } else {
        try? Data(line.utf8).write(to: url)
    }
}

if CommandLine.arguments.contains("--probe") {
    // Read-only CoreAudio + hotkey probe for verification (does not change mute state).
    let a = AudioController()
    print("device=\(a.deviceName) id=\(a.deviceID) hwMute=\(String(describing: a.hardwareMute)) volume=\(String(describing: a.volume)) muted=\(a.isMuted) controllable=\(a.canControl)")
    print("shortcut=\(Shortcut.load().displayString)")
    if CommandLine.arguments.contains("--roundtrip") {
        // Mute then immediately unmute; verifies volume is restored.
        let before = a.volume
        let ok1 = a.setMuted(true)
        let mutedNow = a.isMuted, volMuted = a.volume
        let ok2 = a.setMuted(false)
        print("roundtrip: before=\(String(describing: before)) mute(ok=\(ok1) muted=\(mutedNow) vol=\(String(describing: volMuted))) unmute(ok=\(ok2) muted=\(a.isMuted) vol=\(String(describing: a.volume)))")
    }
    if CommandLine.arguments.contains("--hotkey") {
        let h = HotKeyManager()
        let st = h.register(Shortcut.load())
        print("hotkey register in probe process: status=\(st) (\(st == noErr ? "free" : "already taken, e.g. by running MicMute"))")
    }
    exit(0)
}

let bundleID = Bundle.main.bundleIdentifier ?? "com.taerande.micmute"
if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    .contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
    exit(0) // already running
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
