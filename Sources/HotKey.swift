import Foundation
import Carbon.HIToolbox

/// Global hotkey via Carbon RegisterEventHotKey (no Accessibility permission needed).
final class HotKeyManager {
    var onPress: (() -> Void)?
    private(set) var current: Shortcut?
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private static let signature: OSType = 0x4D_4D_55_54 // 'MMUT'

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, ctx in
            guard let event, let ctx else { return OSStatus(eventNotHandledErr) }
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard hk.signature == HotKeyManager.signature else { return OSStatus(eventNotHandledErr) }
            let mgr = Unmanaged<HotKeyManager>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async { mgr.onPress?() }
            return noErr
        }, 1, &spec, me, &handler)
    }

    /// Registers the shortcut. On failure the previous one stays registered and the OSStatus is returned.
    @discardableResult
    func register(_ s: Shortcut) -> OSStatus {
        let previous = current
        unregister()
        var newRef: EventHotKeyRef?
        let st = RegisterEventHotKey(s.keyCode, s.modifiers, EventHotKeyID(signature: HotKeyManager.signature, id: 1),
                                     GetApplicationEventTarget(), 0, &newRef)
        if st == noErr, newRef != nil {
            ref = newRef
            current = s
            return noErr
        }
        if let p = previous { _ = register(p) }
        return st == noErr ? OSStatus(eventHotKeyExistsErr) : st
    }

    func unregister() {
        if let r = ref { UnregisterEventHotKey(r) }
        ref = nil
        current = nil
    }
}
