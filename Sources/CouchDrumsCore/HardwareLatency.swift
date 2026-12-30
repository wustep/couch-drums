import AVFoundation

#if os(macOS)
import CoreAudio
#endif

/// Seconds. On macOS device and stream latencies are additive. The safety
/// offset is a scheduling constraint, already reflected in HAL timestamps.
public struct HardwareLatency: Equatable, Sendable {
    public struct Endpoint: Equatable, Sendable {
        public let rate: Double
        public let device, stream, safety: UInt32
        public var hardware: Double { (Double(device) + Double(stream)) / rate }
        public var margin: Double { Double(safety) / rate }
        public init?(rate: Double, device: UInt32, stream: UInt32, safety: UInt32) {
            guard rate.isFinite, rate > 0 else { return nil }
            self.rate = rate
            self.device = device
            self.stream = stream
            self.safety = safety
        }
    }
    public let input, output: Endpoint
    public init(input: Endpoint, output: Endpoint) {
        self.input = input
        self.output = output
    }
    public var hardware: Double { input.hardware + output.hardware }
    public var safety: Double { input.margin + output.margin }
    public func estimatedRoundTrip(scheduling: Double) -> Double { hardware + scheduling }

    #if os(macOS)
    /// Query on the control thread after the route starts. An unavailable
    /// selector is unknown, never a zero-latency device. The AUHAL channel map
    /// uses the first input and first two output channels.
    public static func read(input: AudioDeviceID, output: AudioDeviceID) -> HardwareLatency? {
        guard let mic = endpoint(input, scope: kAudioObjectPropertyScopeInput, channels: 1),
            let speaker = endpoint(output, scope: kAudioObjectPropertyScopeOutput, channels: 2)
        else { return nil }
        return HardwareLatency(input: mic, output: speaker)
    }

    private static func endpoint(_ id: AudioDeviceID, scope: AudioObjectPropertyScope, channels: UInt32)
        -> Endpoint?
    {
        let global = kAudioObjectPropertyScopeGlobal
        func address(_ property: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope)
            -> AudioObjectPropertyAddress
        {
            AudioObjectPropertyAddress(
                mSelector: property, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        }
        func frames(
            _ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope
        ) -> UInt32? {
            var key = address(selector, scope)
            var value: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(object, &key, 0, nil, &size, &value) == noErr, size == 4 else {
                return nil
            }
            return value
        }
        var hz = 0.0
        var bytes = UInt32(MemoryLayout<Double>.size)
        var key = address(kAudioDevicePropertyNominalSampleRate, global)
        guard id != kAudioObjectUnknown, AudioObjectGetPropertyData(id, &key, 0, nil, &bytes, &hz) == noErr,
            let device = frames(id, kAudioDevicePropertyLatency, scope),
            let safety = frames(id, kAudioDevicePropertySafetyOffset, scope)
        else { return nil }
        key = address(kAudioDevicePropertyStreams, scope)
        guard AudioObjectGetPropertyDataSize(id, &key, 0, nil, &bytes) == noErr, bytes > 0,
            Int(bytes) % MemoryLayout<AudioStreamID>.stride == 0
        else { return nil }
        var ids = [AudioStreamID](repeating: 0, count: Int(bytes) / MemoryLayout<AudioStreamID>.stride)
        let status = ids.withUnsafeMutableBytes { raw in
            AudioObjectGetPropertyData(id, &key, 0, nil, &bytes, raw.baseAddress!)
        }
        guard status == noErr else { return nil }
        var delays: [UInt32] = []
        for stream in ids {
            guard let channel = frames(stream, kAudioStreamPropertyStartingChannel, global) else { return nil }
            guard channel <= channels else { continue }
            guard let delay = frames(stream, kAudioStreamPropertyLatency, global) else { return nil }
            delays.append(delay)
        }
        // Parallel streams do not compound. Use the slower routed channel.
        guard let stream = delays.max() else { return nil }
        return Endpoint(rate: hz, device: device, stream: stream, safety: safety)
    }
    #endif
}

/// The click has a known peak of 0.24. Set response sensitivity from the
/// captured level, not the noise in the first buffer after the probe.
public struct ProbeCalibration {
    public let peakDelay: Double
    public let threshold: Float
    public init?(returns: [(delay: Double, gain: Float)]) {
        let valid = returns.filter { $0.delay.isFinite && $0.delay > 0 && $0.gain.isFinite && $0.gain > 0 }
        guard !valid.isEmpty else { return nil }
        peakDelay = valid.map(\.delay).sorted()[valid.count / 2]
        let gain = valid.map(\.gain).sorted()[valid.count / 2]
        threshold = max(0.002, 0.50 * 0.24 * gain)
    }
    public func matches(_ delay: Double) -> Bool {
        delay >= 0 && abs(delay - peakDelay) <= 0.010
    }
}
