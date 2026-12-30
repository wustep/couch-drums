import AVFoundation
import CoreAudio
import CouchDrumsCore

/// No writes to system defaults, sample rates, mic mode or VAD. Both arms
/// use identical HALOutput units and differ only in the device graph.
final class RouteCheck {
    private var aggregateID: AudioDeviceID = 0
    private let original: [UInt32]
    private(set) var uid = ""
    static func property(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> UInt32? {
        var key = AudioObjectPropertyAddress(
            mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var n: UInt32 = 4
        var value: UInt32 = 0
        guard AudioObjectHasProperty(object, &key),
            AudioObjectGetPropertyData(object, &key, 0, nil, &n, &value) == noErr, n == 4
        else { return nil }
        return value
    }
    private static func snapshot() -> [UInt32] {
        [true, false].flatMap { input -> [UInt32] in
            let id = SoundDevice.system(input: input) ?? 0
            return [id, property(id, kAudioDevicePropertyBufferFrameSize) ?? 0]
        }
    }
    init(aggregate: Bool) throws {
        original = Self.snapshot()
        guard let mic = SoundDevice.describe(original[0], input: true),
            let speaker = SoundDevice.describe(original[2], input: false)
        else { throw AudioFailure.unavailable }
        print("System input", mic.title, "output", speaker.title, "frames before", original[1], original[3])
        if aggregate {
            guard mic.id != speaker.id else { throw BenchError.invalid }
            uid = "CouchDrums.Trial." + UUID().uuidString
            let description: [String: Any] = [
                kAudioAggregateDeviceUIDKey: uid,
                kAudioAggregateDeviceNameKey: "Couch Drums private test",
                kAudioAggregateDeviceIsPrivateKey: 1,
                kAudioAggregateDeviceIsStackedKey: 0,
                kAudioAggregateDeviceMainSubDeviceKey: speaker.id,
                kAudioAggregateDeviceSubDeviceListKey: [
                    [kAudioSubDeviceUIDKey: mic.id], [kAudioSubDeviceUIDKey: speaker.id],
                ],
            ]
            let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &aggregateID)
            guard status == noErr, aggregateID != 0 else {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
            }
            Thread.sleep(forTimeInterval: 0.3)
        }
    }
    func inspect(_ engine: DrumAudio) {
        print(
            aggregateID == 0 ? "Separate devices" : "Private aggregate", "·", engine.backend,
            "· no VoiceProcessingIO unit")
        func mode(_ value: AVCaptureDevice.MicrophoneMode) -> String {
            switch value {
            case .standard: return "standard"
            case .voiceIsolation: return "voice isolation"
            case .wideSpectrum: return "wide spectrum"
            @unknown default: return "other"
            }
        }
        print(
            "AVCapture microphone mode (context only) active", mode(AVCaptureDevice.activeMicrophoneMode),
            "preferred", mode(AVCaptureDevice.preferredMicrophoneMode))
        let mic = original[0]
        let vad =
            Self.property(mic, kAudioDevicePropertyVoiceActivityDetectionEnable, kAudioObjectPropertyScopeInput)
            ?? Self.property(mic, kAudioDevicePropertyVoiceActivityDetectionEnable)
        print(
            "HAL voice activity detection (independent of voice processing)",
            vad.map(String.init) ?? "unavailable")
        for id in engine.activeDevices {
            let type = Self.property(id, kAudioDevicePropertyTransportType)
            let label = type.map {
                String(decoding: withUnsafeBytes(of: $0.bigEndian, Array.init), as: UTF8.self)
            }
            print("AUHAL device", id, "transport", label ?? "unknown")
        }
    }
    func finish() {
        if aggregateID != 0 {
            let status = AudioHardwareDestroyAggregateDevice(aggregateID)
            print("Destroy private aggregate OSStatus", status)
            aggregateID = 0
        }
        Thread.sleep(forTimeInterval: 0.2)
        let after = Self.snapshot()
        print("Default routes and buffers restored", after == original, "frames after", after[1], after[3])
    }
}
