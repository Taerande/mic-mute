import Foundation
import CoreAudio
import AudioToolbox

/// Controls the system default input device (hardware mute + input volume) and watches for changes.
final class AudioController {
    var onChange: (() -> Void)?

    private let memory: VolumeMemory
    private(set) var deviceID: AudioObjectID = kAudioObjectUnknown
    private var deviceListeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var systemListener: AudioObjectPropertyListenerBlock?

    init(memory: VolumeMemory = VolumeMemory()) {
        self.memory = memory
        deviceID = AudioController.defaultInputDevice()
        installSystemListener()
        installDeviceListeners()
    }

    // MARK: Queries

    static func defaultInputDevice() -> AudioObjectID {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let st = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return st == noErr ? id : kAudioObjectUnknown
    }

    var hasDevice: Bool { deviceID != kAudioObjectUnknown }

    var deviceName: String {
        guard hasDevice else { return "입력 장치 없음" }
        var addr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let st = AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &name)
        guard st == noErr, let n = name?.takeRetainedValue() else { return "알 수 없는 장치" }
        return n as String
    }

    private func addr(_ sel: AudioObjectPropertySelector, _ el: UInt32 = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioDevicePropertyScopeInput, mElement: el)
    }

    private func has(_ a: AudioObjectPropertyAddress) -> Bool {
        var a = a
        return hasDevice && AudioObjectHasProperty(deviceID, &a)
    }

    private func settable(_ a: AudioObjectPropertyAddress) -> Bool {
        var a = a
        var s: DarwinBoolean = false
        guard has(a), AudioObjectIsPropertySettable(deviceID, &a, &s) == noErr else { return false }
        return s.boolValue
    }

    private func getFloat(_ a: AudioObjectPropertyAddress) -> Float? {
        guard has(a) else { return nil }
        var a = a
        var v: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(deviceID, &a, 0, nil, &size, &v) == noErr ? v : nil
    }

    @discardableResult
    private func setFloat(_ a: AudioObjectPropertyAddress, _ v: Float) -> Bool {
        guard settable(a) else { return false }
        var a = a
        var v = Float32(v)
        return AudioObjectSetPropertyData(deviceID, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &v) == noErr
    }

    private var channelCount: UInt32 {
        var a = addr(kAudioDevicePropertyStreamConfiguration)
        var size: UInt32 = 0
        guard has(a), AudioObjectGetPropertyDataSize(deviceID, &a, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &a, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + $1.mNumberChannels }
    }

    private var muteAddr: AudioObjectPropertyAddress { addr(kAudioDevicePropertyMute) }
    private var virtualVolAddr: AudioObjectPropertyAddress { addr(kAudioHardwareServiceDeviceProperty_VirtualMainVolume) }
    private var volumeAddrs: [AudioObjectPropertyAddress] {
        [addr(kAudioDevicePropertyVolumeScalar)] + (0..<channelCount).map { addr(kAudioDevicePropertyVolumeScalar, $0 + 1) }
    }

    var hardwareMute: Bool? {
        guard has(muteAddr) else { return nil }
        var a = muteAddr
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(deviceID, &a, 0, nil, &size, &v) == noErr ? v != 0 : nil
    }

    var volume: Float? {
        if let v = getFloat(virtualVolAddr) { return v }
        let vs = volumeAddrs.compactMap { getFloat($0) }
        return vs.max()
    }

    var canControl: Bool {
        settable(muteAddr) || settable(virtualVolAddr) || volumeAddrs.contains { settable($0) }
    }

    var isMuted: Bool { MuteLogic.isMuted(hardwareMute: hardwareMute, volume: volume) }

    // MARK: Actions

    private func setHardwareMute(_ on: Bool) -> Bool {
        guard settable(muteAddr) else { return false }
        var a = muteAddr
        var v: UInt32 = on ? 1 : 0
        return AudioObjectSetPropertyData(deviceID, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v) == noErr
    }

    private func setVolume(_ v: Float) -> Bool {
        if setFloat(virtualVolAddr, v) { return true }
        var ok = false
        for a in volumeAddrs where setFloat(a, v) { ok = true }
        return ok
    }

    /// Returns false if the device exposes neither mute nor volume control.
    @discardableResult
    func setMuted(_ mute: Bool) -> Bool {
        guard hasDevice else { return false }
        if mute {
            memory.remember(current: volume)
            let m = setHardwareMute(true)
            let v = setVolume(0)
            return m || v
        } else {
            let m = setHardwareMute(false)
            let v = setVolume(MuteLogic.restoreVolume(saved: memory.saved))
            return m || v
        }
    }

    @discardableResult
    func toggle() -> Bool { setMuted(!isMuted) }

    // MARK: Listeners

    private func installSystemListener() {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                           mScope: kAudioObjectPropertyScopeGlobal,
                                           mElement: kAudioObjectPropertyElementMain)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            self.removeDeviceListeners()
            self.deviceID = AudioController.defaultInputDevice()
            self.installDeviceListeners()
            self.onChange?()
        }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, DispatchQueue.main, block) == noErr {
            systemListener = block
        }
    }

    private func installDeviceListeners() {
        guard hasDevice else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.onChange?() }
        for a in [muteAddr, virtualVolAddr] + volumeAddrs where has(a) {
            var a = a
            if AudioObjectAddPropertyListenerBlock(deviceID, &a, DispatchQueue.main, block) == noErr {
                deviceListeners.append((a, block))
            }
        }
    }

    private func removeDeviceListeners() {
        for (a, b) in deviceListeners {
            var a = a
            AudioObjectRemovePropertyListenerBlock(deviceID, &a, DispatchQueue.main, b)
        }
        deviceListeners.removeAll()
    }
}
