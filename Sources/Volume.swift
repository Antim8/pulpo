import AudioToolbox

/// Reports changes of the output volume. Needs no permission.
final class Volume {
    private let changed: (Float, Bool) -> Void
    private var device = AudioDeviceID(0)
    private var last: (Float, Bool)?
    private var listener: AudioObjectPropertyListenerBlock!

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static let watched = [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute]
        .map { address($0, kAudioDevicePropertyScopeOutput) }

    init(changed: @escaping (Float, Bool) -> Void) {
        self.changed = changed
        listener = { [weak self] _, _ in self?.report() }
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in self?.follow() }
        follow()
    }

    /// Watches the current output device. Called again when you switch, for example to headphones.
    private func follow() {
        for var address in Self.watched where device != 0 { AudioObjectRemovePropertyListenerBlock(device, &address, .main, listener) }
        device = Self.read(AudioObjectID(kAudioObjectSystemObject), Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)) ?? 0
        for var address in Self.watched where device != 0 { AudioObjectAddPropertyListenerBlock(device, &address, .main, listener) }
        last = current()
    }

    /// True while any app listens to the microphone, most likely a call. This only asks whether, not what.
    static var isMicrophoneInUse: Bool {
        let input: AudioDeviceID = read(AudioObjectID(kAudioObjectSystemObject), address(kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal)) ?? 0
        return input != 0 && (read(input, address(kAudioDevicePropertyDeviceIsRunningSomewhere, kAudioObjectPropertyScopeGlobal)) ?? UInt32(0)) != 0
    }

    private func current() -> (Float, Bool) {
        (Self.read(device, Self.watched[0]) ?? 0.5, (Self.read(device, Self.watched[1]) ?? UInt32(0)) != 0)
    }

    private func report() {
        let now = current()
        guard last == nil || last! != now else { return }
        last = now
        changed(now.0, now.1)
    }

    private static func read<T: Numeric & BitwiseCopyable>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> T? {
        var address = address, value = T.zero, size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }
}
