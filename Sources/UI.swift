import AppKit
import Carbon.HIToolbox

// MARK: - HUD overlay (non-activating, click-through)

final class HUD {
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    func show(muted: Bool, text: String? = nil) {
        let p = panel ?? makePanel()
        panel = p
        let content = p.contentView!
        content.subviews.forEach { $0.removeFromSuperview() }

        let fx = NSVisualEffectView(frame: content.bounds)
        fx.autoresizingMask = [.width, .height]
        fx.material = .hudWindow
        fx.blendingMode = .behindWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 16
        fx.layer?.masksToBounds = true
        content.addSubview(fx)

        let cfg = NSImage.SymbolConfiguration(pointSize: 30, weight: .semibold)
            .applying(.init(paletteColors: [muted ? .systemRed : .systemGreen]))
        let img = NSImage(systemSymbolName: muted ? "mic.slash.fill" : "mic.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg)
        let iv = NSImageView(image: img ?? NSImage())
        iv.frame = NSRect(x: 20, y: 18, width: 40, height: 40)
        fx.addSubview(iv)

        let label = NSTextField(labelWithString: text ?? (muted ? "마이크 음소거됨" : "마이크 켜짐"))
        label.font = .systemFont(ofSize: 18, weight: .semibold)
        label.textColor = .labelColor
        label.sizeToFit()
        let w = max(220, label.frame.width + 96)
        label.frame.origin = NSPoint(x: 72, y: (76 - label.frame.height) / 2)
        fx.addSubview(label)

        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        p.setFrame(NSRect(x: vf.midX - w / 2, y: vf.minY + 110, width: w, height: 76), display: true)
        p.alphaValue = 1
        p.orderFrontRegardless()

        hideWork?.cancel()
        let work = DispatchWorkItem { [weak p] in
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.2
                p?.animator().alphaValue = 0
            }, completionHandler: { p?.orderOut(nil) })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 220, height: 76),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return p
    }
}

// MARK: - Shortcut recorder window

func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
    var m: UInt32 = 0
    if flags.contains(.command) { m |= UInt32(cmdKey) }
    if flags.contains(.option) { m |= UInt32(optionKey) }
    if flags.contains(.control) { m |= UInt32(controlKey) }
    if flags.contains(.shift) { m |= UInt32(shiftKey) }
    return m
}

final class RecorderView: NSView {
    var onKey: ((Shortcut) -> Void)?
    var onCancel: (() -> Void)?
    var text = "원하는 단축키를 누르세요" { didSet { needsDisplay = true } }

    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10)
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        NSColor.controlAccentColor.setStroke()
        path.lineWidth = 2
        path.stroke()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 20, weight: .medium),
                                                    .foregroundColor: NSColor.labelColor]
        let s = NSAttributedString(string: text, attributes: attrs)
        let sz = s.size()
        s.draw(at: NSPoint(x: (bounds.width - sz.width) / 2, y: (bounds.height - sz.height) / 2))
    }

    private func handle(_ e: NSEvent) {
        let mods = carbonModifiers(from: e.modifierFlags)
        if Int(e.keyCode) == kVK_Escape && mods == 0 { onCancel?(); return }
        onKey?(Shortcut(keyCode: UInt32(e.keyCode), modifiers: mods))
    }

    override func keyDown(with e: NSEvent) { handle(e) }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard window?.firstResponder === self, e.type == .keyDown else { return false }
        handle(e)
        return true
    }
}

final class ShortcutWindowController: NSWindowController, NSWindowDelegate {
    /// Returns nil on success or an error message.
    var apply: ((Shortcut) -> String?)?
    var onClose: (() -> Void)?
    var currentProvider: (() -> Shortcut)?

    private let recorder = RecorderView()
    private let currentLabel = NSTextField(labelWithString: "")
    private let status = NSTextField(wrappingLabelWithString: "")

    init() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 250),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "MicMute 단축키 설정"
        w.isReleasedWhenClosed = false
        super.init(window: w)
        w.delegate = self
        build(in: w.contentView!)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func build(in v: NSView) {
        let title = NSTextField(labelWithString: "마이크 음소거 전역 단축키")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.frame = NSRect(x: 24, y: 206, width: 372, height: 22)
        v.addSubview(title)

        currentLabel.frame = NSRect(x: 24, y: 182, width: 372, height: 20)
        currentLabel.textColor = .secondaryLabelColor
        v.addSubview(currentLabel)

        recorder.frame = NSRect(x: 24, y: 112, width: 372, height: 60)
        recorder.onKey = { [weak self] s in self?.recorded(s) }
        recorder.onCancel = { [weak self] in self?.close() }
        v.addSubview(recorder)

        status.frame = NSRect(x: 24, y: 56, width: 372, height: 48)
        status.font = .systemFont(ofSize: 12)
        v.addSubview(status)

        let reset = NSButton(title: "기본값(⌃⌥M)", target: self, action: #selector(resetDefault))
        reset.bezelStyle = .rounded
        reset.frame = NSRect(x: 20, y: 14, width: 140, height: 32)
        v.addSubview(reset)

        let done = NSButton(title: "완료", target: self, action: #selector(closeWindow))
        done.bezelStyle = .rounded
        done.keyEquivalent = ""
        done.frame = NSRect(x: 306, y: 14, width: 96, height: 32)
        v.addSubview(done)
    }

    func present() {
        refresh()
        setStatus("보조키(⌘ ⌥ ⌃ ⇧) + 키, 또는 F1~F20 단독. Esc로 취소.", error: false)
        recorder.text = "원하는 단축키를 누르세요"
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(recorder)
    }

    private func refresh() {
        currentLabel.stringValue = "현재: \(currentProvider?().displayString ?? "-")"
    }

    private func setStatus(_ s: String, error: Bool) {
        status.stringValue = s
        status.textColor = error ? .systemRed : .secondaryLabelColor
    }

    private func recorded(_ s: Shortcut) {
        recorder.text = s.displayString
        guard s.isValid else {
            setStatus("보조키 없이 쓸 수 있는 키는 F1~F20뿐입니다. 보조키와 함께 눌러 주세요.", error: true)
            return
        }
        if let err = apply?(s) {
            setStatus(err, error: true)
        } else {
            setStatus("저장됨: \(s.displayString) — 바로 사용할 수 있습니다.", error: false)
        }
        refresh()
    }

    @objc private func resetDefault() { recorded(.default) }
    @objc private func closeWindow() { close() }
    func windowWillClose(_ notification: Notification) { onClose?() }
}

// MARK: - Login item (LaunchAgent)

enum LoginItem {
    static let label = "com.taerande.micmute"
    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    static func setEnabled(_ on: Bool) throws {
        if on {
            let exe = Bundle.main.executablePath ?? "/Applications/MicMute.app/Contents/MacOS/MicMute"
            let dict: [String: Any] = [
                "Label": label,
                "ProgramArguments": [exe],
                "RunAtLoad": true,
                "LimitLoadToSessionType": "Aqua",
                "ProcessType": "Interactive",
            ]
            try FileManager.default.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
            try data.write(to: plistURL)
        } else if isEnabled {
            try FileManager.default.removeItem(at: plistURL)
        }
    }
}
