import Foundation

/// Device-specific choices stay on this machine, separate from portable kits.
public struct StudioPreferences: Codable, Equatable, Sendable {
    public var cameraID = "", inputUID = "", outputUID = ""
    public var mirrored = false, overlays = true
    public var buffer: UInt32
    public var master: Float = 0.85
    public var bpm = 110
    public var clickVolume: Float = 0.35
    public var countIn = false
    private var padDynamics: PadDynamics?
    private var timingGrid: BeatGrid?
    private var hideTiming: Bool?
    public var beatGrid: BeatGrid {
        get { timingGrid ?? .quarter }
        set { timingGrid = newValue == .quarter ? nil : newValue }
    }
    public var showBeatGuide: Bool {
        get { hideTiming != true }
        set { hideTiming = newValue ? nil : true }
    }
    public var padResponse: PadDynamics {
        get { padDynamics ?? .fixed }
        set { padDynamics = newValue == .fixed ? nil : newValue }
    }
    public static let buffers: [UInt32] = [32, 64, 128, 256]
    public init() { buffer = DrumAudio.preferredQuantum }
    public static func restore(_ data: Data?) -> Self {
        guard let data, let value = try? JSONDecoder().decode(Self.self, from: data),
            buffers.contains(value.buffer), (30...300).contains(value.bpm),
            (0...1).contains(value.master), (0...1).contains(value.clickVolume)
        else { return Self() }
        return value
    }
    public func routeDiffers(from old: Self) -> Bool {
        inputUID != old.inputUID || outputUID != old.outputUID || buffer != old.buffer
    }
}

public enum CapturePlan: Equatable {
    case pads, camera, fused
    public static func resolve(video: Bool, mic: Bool, requested: Trigger) -> Self {
        guard video else { return .pads }
        return requested == .fused && mic ? .fused : .camera
    }
}

/// One device-default binding or a persisted UID. A vanished device must
/// never silently route microphone input to another source.
public struct SoundDevice: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let object: UInt32
    public init(id: String, title: String, object: UInt32) {
        self.id = id
        self.title = title
        self.object = object
    }
    public static func resolve(uid: String, available: [Self], system: UInt32?) -> UInt32? {
        let chosen = uid.isEmpty ? system : available.first { $0.id == uid }?.object
        guard let chosen, chosen != 0 else { return nil }
        return chosen
    }
}

public struct PadCalibration {
    public private(set) var peaks: [Float] = []
    public init() {}
    public mutating func observe(_ peak: Float) -> Calibration? {
        guard peak > 0, peak.isFinite, peaks.count < 4 else { return nil }
        peaks.append(min(1, peak))
        guard peaks.count == 4 else { return nil }
        let sorted = peaks.sorted()
        let low = min(0.15, sorted[0] * 0.55)
        let high = min(1, max(low + 0.01, sorted[3] * 1.08))
        return Calibration(soft: low, hard: high)
    }
}

extension Setup {
    public var bleedRejection: Bool {
        get { rejectSpeaker ?? true }
        set { rejectSpeaker = newValue }
    }
    public var guardSeconds: Double {
        get { retrigger ?? 0.016 }
        set { retrigger = min(0.18, max(0.012, newValue)) }
    }
    /// Global input gate. The quietest pad sets it even if the current
    /// camera prediction is wrong. Keep partial kits within 6 dB of the
    /// user's threshold so an unlearned, quieter pad remains playable.
    public var strikeFloor: Float {
        let pads = zones.filter { !$0.cameraOnly }
        let levels = pads.compactMap(\.guideRMS)
        guard let quietest = levels.min() else { return 0 }
        let gain = min(1, threshold / 0.018)
        let floor = (2 / Float(3)) * quietest * gain
        return levels.count == pads.count ? floor : min(floor, 2 * threshold)
    }
    public var sensitivity: Double {
        get { max(0, min(1, log(0.2 / Double(threshold)) / log(200))) }
        set { threshold = Float(0.2 / pow(200, max(0, min(1, newValue)))) }
    }
    /// The speaker check describes the device, not the layout. Use the last result
    /// for a layout that has none, and leave one that was measured or tuned alone.
    public mutating func adoptSpeaker(from other: Setup) {
        let base = Setup.desk
        guard bleedDelay == base.bleedDelay, bleedGain == base.bleedGain else { return }
        bleedDelay = other.bleedDelay
        bleedGain = other.bleedGain
    }
    public mutating func resetControls() {
        let base = Setup.desk
        trigger = base.trigger
        threshold = base.threshold
        lookAhead = 0
        lag = 0
        retrigger = nil
        rejectSpeaker = nil
        useSurfaceAudio = nil
        ensemble = nil
        chordResponse = nil
        bleedDelay = base.bleedDelay
        bleedGain = base.bleedGain
        anchor = true
        for i in zones.indices {
            zones[i].calibration = Calibration()
            zones[i].cameraOnly = false
            zones[i].forgetGuide()
        }
    }
}

/// The capture clock measures callback scheduling. Device and stream delay
/// are separate. Never silently substitute zero for unknown route properties.
public struct RoundTrip: Equatable, Sendable {
    public var input, output, scheduling: Double
    public var total: Double { input + output + scheduling }
    public init?(input: Double?, output: Double?, scheduling: Double?) {
        guard let input, let output, let scheduling,
            [input, output, scheduling].allSatisfy({ $0.isFinite && $0 >= 0 })
        else { return nil }
        self.input = input
        self.output = output
        self.scheduling = scheduling
    }
}

/// Camera coordinates remain canonical in every saved setup. The same
/// reflection converts edited points and touch-downs back from the preview.
extension Point {
    public func reflected(_ mirror: Bool) -> Point { mirror ? Point(1 - x, y) : self }
}

/// Aspect fit preserves the player as well as the pads. Input, edits and
/// display use the same entire sensor rectangle at all window sizes.
public struct CameraViewport: Equatable {
    public let width, height, visibleWidth, offset: Double
    public init(width w: Double, height h: Double, aspect: Double, zones: [Zone], mirrored: Bool, editing: Bool) {
        let ratio = aspect.isFinite && aspect > 0 ? aspect : 1
        width = max(0, min(w, h * ratio))
        height = width / ratio
        visibleWidth = width
        offset = 0
    }
}

/// First-run steps advance only after the corresponding operation succeeds
/// or the player explicitly skips it. No synthetic calibration values.
/// First-run setup in order. `ready` is the finish rather than a step.
public enum WalkthroughStep: Int, Equatable, Sendable {
    case outlines, speaker, learn, ready
    public static let total = WalkthroughStep.ready.rawValue
    public var next: Self? { Self(rawValue: rawValue + 1) }
}

public struct FrameWatchdog {
    private var deadline: Double?
    public init() {}
    public mutating func start(at time: Double) { deadline = time + 10 }
    public mutating func received(at time: Double) { deadline = time + 2 }
    public mutating func stop() { deadline = nil }
    public func stalled(at time: Double) -> Bool { deadline.map { time > $0 } ?? false }
}
