#if os(macOS)
import CoreAudio
import Foundation

extension SoundDevice {
    public static func list(input: Bool) -> [Self] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var key = HardwareBuffer.property(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &key, 0, nil, &size) == noErr, size > 0, size % 4 == 0 else {
            return []
        }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size / 4))
        let status = ids.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(system, &key, 0, nil, &size, $0.baseAddress!)
        }
        guard status == noErr else { return [] }
        return ids.compactMap { describe($0, input: input) }
    }
    public static func describe(_ object: AudioDeviceID, input: Bool) -> Self? {
        var key = HardwareBuffer.property(kAudioDevicePropertyStreams)
        key.mScope = input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput
        var size: UInt32 = 0
        guard object != 0, AudioObjectGetPropertyDataSize(object, &key, 0, nil, &size) == noErr, size > 0 else {
            return nil
        }
        func read(_ selector: AudioObjectPropertySelector) -> String? {
            var address = HardwareBuffer.property(selector)
            var text: Unmanaged<CFString>?
            var bytes = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(object, &address, 0, nil, &bytes, &text) == noErr else { return nil }
            return text?.takeRetainedValue() as String?
        }
        guard let uid = read(kAudioDevicePropertyDeviceUID), let title = read(kAudioObjectPropertyName) else {
            return nil
        }
        return Self(id: uid, title: title, object: object)
    }
    public static func system(input: Bool) -> AudioDeviceID? {
        HardwareBuffer.value(
            AudioObjectID(kAudioObjectSystemObject),
            input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice)
    }
    public static func object(uid: String, input: Bool) -> UInt32? {
        resolve(uid: uid, available: uid.isEmpty ? [] : list(input: input), system: system(input: input))
    }
}

/// Control-thread observer. No property lookup or UI work on HAL callback queues.
public final class RouteMonitor {
    private var observers: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    public init(onChange: @escaping () -> Void) {
        let system = AudioObjectID(kAudioObjectSystemObject)
        for selector in [
            kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice,
            kAudioHardwarePropertyDefaultOutputDevice,
        ] {
            var address = HardwareBuffer.property(selector)
            let block: AudioObjectPropertyListenerBlock = { _, _ in onChange() }
            if AudioObjectAddPropertyListenerBlock(system, &address, .main, block) == noErr {
                observers.append((system, address, block))
            }
        }
    }
    public init(devices: [AudioDeviceID], onChange: @escaping () -> Void) {
        for object in Set(devices) {
            for selector in [kAudioDevicePropertyDeviceIsAlive, kAudioDevicePropertyNominalSampleRate] {
                var address = HardwareBuffer.property(selector)
                let block: AudioObjectPropertyListenerBlock = { _, _ in onChange() }
                if AudioObjectAddPropertyListenerBlock(object, &address, .main, block) == noErr {
                    observers.append((object, address, block))
                }
            }
        }
    }
    deinit {
        for (object, key, block) in observers {
            var address = key
            AudioObjectRemovePropertyListenerBlock(object, &address, .main, block)
        }
    }
}
#endif
