import CoreAudio
import Foundation

/// Reports when apps start and stop recording, for example for dictation or a call.
/// This only learns that an app records, never what, and needs no permission.
/// The device alone does not tell: some apps keep it running without listening.
/// Needs macOS 14.2; before that it never reports anything.
final class Microphone {
    private(set) var isInUse = false
    private let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))

    init(changed: @escaping (Bool) -> Void) {
        // macOS offers to report changes, but then stays silent about apps that keep the device running. So ask.
        timer.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            let now = Self.isAnyoneRecording
            DispatchQueue.main.async {
                guard let self, self.isInUse != now else { return }
                self.isInUse = now
                changed(now)
            }
        }
        timer.resume()
    }

    deinit { timer.cancel() }

    private static var isAnyoneRecording: Bool {
        // Asking every process takes about 9 ms, so first see whether any device runs at all.
        objects(kAudioHardwarePropertyDevices).contains { isOn($0, kAudioDevicePropertyDeviceIsRunningSomewhere) }
            && objects(kAudioHardwarePropertyProcessObjectList).contains { isOn($0, kAudioProcessPropertyIsRunningInput) }
    }

    private static func objects(_ list: AudioObjectPropertySelector) -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(list), size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var found = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &found) == noErr else { return [] }
        return Array(found.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func isOn(_ object: AudioObjectID, _ property: AudioObjectPropertySelector) -> Bool {
        var address = address(property), value = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
}
