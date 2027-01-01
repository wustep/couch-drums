import AVFoundation
import DrumDSP

#if os(macOS)
import CoreAudio
#endif

public struct Onset {
    public let time: Double
    public let peak: Float
}

public struct OnsetDetector {
    private var state = CDDetector()
    public var threshold: Float
    public init(threshold: Float = 0.018, refractory: Double = 0.016) {
        self.threshold = threshold
        state.refractory = min(0.18, max(0.012, refractory))
    }
    public init(setup: Setup) {
        self.init(threshold: setup.threshold, refractory: setup.guardSeconds)
        state.strikeFloor = setup.strikeFloor
    }
    public mutating func observe(_ motion: MotionResult, at arrival: Double) {
        if motion.approach { state.approach = arrival }
    }
    public mutating func process(
        _ samples: UnsafeBufferPointer<Float>, time: Double,
        rate: Double, reference: Float = 0, slopeReference: Float = .infinity
    ) -> Onset? {
        guard let ptr = samples.baseAddress, samples.count > 0 else { return nil }
        let onset = cd_detect(&state, ptr, Int32(samples.count), time, rate, threshold, reference, slopeReference)
        return onset.peak > 0 ? Onset(time: onset.time, peak: onset.peak) : nil
    }
}

public struct Played {
    public let zone, velocity: Int
    public let input, output: Double
    /// Input block host timestamp and two monotonic host-clock readings.
    public let inputBlock, accepted, scheduled: Double
    public let mic: Bool
    public let peak: Float
    public internal(set) var looped = false
    public internal(set) var originalPairZone: Int? = nil
    public var latency: Double { output - input }
}

public enum PadLoopState: Equatable, Sendable {
    case idle, armed
    case recording(Int, full: Bool)
    case playing(Int, full: Bool)
}

public enum AudioFailure: LocalizedError {
    case unavailable, invalidFile, permission
    public var errorDescription: String? {
        switch self {
        case .unavailable: return "No usable audio route. Check your input and output devices."
        case .invalidFile: return "Choose an audio file up to 10 seconds long."
        case .permission: return "Allow microphone access in Privacy & Security, then try again."
        }
    }
}

#if os(macOS)
// HAL buffer size is a device-wide setting. Restore it on stop if unchanged.
struct HardwareBuffer {
    var device: AudioDeviceID
    var original: UInt32
    var requested: UInt32
    static func property(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
    }
    static func value(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = property(selector)
        var result: UInt32 = 0
        var bytes: UInt32 = 4
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &bytes, &result) == noErr else { return nil }
        return result
    }
    static func request(_ quantum: UInt32, ids: [AudioDeviceID]) -> [Self] {
        return Set(ids).compactMap { device in
            var address = property(kAudioDevicePropertyBufferFrameSize)
            guard let original = value(device, address.mSelector), original != quantum else { return nil }
            for target: UInt32 in [quantum, 64, 128, 256]
            where target >= quantum && (target == quantum || target < original) {
                var frames = target
                if AudioObjectSetPropertyData(device, &address, 0, nil, 4, &frames) == noErr {
                    return Self(device: device, original: original, requested: target)
                }
            }
            return nil
        }
    }
    func restore() {
        var address = Self.property(kAudioDevicePropertyBufferFrameSize)
        var frames = original
        if Self.value(device, address.mSelector) == requested {
            AudioObjectSetPropertyData(device, &address, 0, nil, 4, &frames)
        }
    }
}
#endif

/// One serial control thread owns all methods. Only the C callbacks touch PCM in real time.
public final class DrumAudio {
    private let dsp = cd_createEmpty()
    var preparedSounds: UInt64 { cd_preparedSounds(dsp) }
    private var engine: AVAudioEngine?
    private var imported: [String: Int32] = [:]
    private var routes: [CDRoute] = []
    private var activeFocus = Focus([])
    private let empty = CDRoute(zone: -1, sample: 0, level: 0, pan: 0, tuning: 0, soft: 0, hard: 1, curve: 1, damping: 0)
    public private(set) var rate = 48000.0
    public private(set) var outputRate = 48000.0
    public private(set) var hasInput = false
    public var running: Bool {
        #if os(macOS)
        if hal != nil { return true }
        #endif
        return engine?.isRunning == true
    }
    public var backend: String {
        #if os(macOS)
        if hal != nil { return "AUHAL" }
        #endif
        return "AVAudioEngine"
    }
    public var inputFrames: Int { Int(cd_inputBuffer(dsp)) }
    public var frames: Int { Int(cd_buffer(dsp)) }
    #if os(macOS)
    public var hardwareLatency: HardwareLatency? {
        guard hasInput else { return nil }
        if let hal {
            return HardwareLatency.read(input: cd_halDevice(hal, true), output: cd_halDevice(hal, false))
        }
        guard
            let input = HardwareBuffer.value(
                AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice),
            let output = HardwareBuffer.value(
                AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice)
        else { return nil }
        return HardwareLatency.read(input: input, output: output)
    }
    public var activeDevices: [AudioDeviceID] {
        if let hal { return [cd_halDevice(hal, true), cd_halDevice(hal, false)].filter { $0 != 0 } }
        return [true, false].compactMap { SoundDevice.system(input: $0) }
    }
    public var deviceQuanta: [UInt32] {
        activeDevices
            .compactMap { HardwareBuffer.value($0, kAudioDevicePropertyBufferFrameSize) }
    }
    #endif
    public var dropped: Int { Int(cd_dropped(dsp)) }
    /// Host time up to which the mic has been heard. It stops advancing if input stops.
    public var heardThrough: Double { cd_inputThrough(dsp) }
    public var echo: (delay: Double, gain: Float)? {
        let delay = cd_echo(dsp)
        return delay > 0 ? (delay, cd_echoGain(dsp)) : nil
    }
    #if os(macOS)
    private var buffers: [HardwareBuffer] = []
    private var hal: OpaquePointer?
    #endif
    public init() {}
    deinit {
        stop()
        cd_destroy(dsp)
    }

    public static var preferredQuantum: UInt32 {
        #if os(macOS)
        return 32
        #else
        return 64
        #endif
    }

    private var lastQuantum = DrumAudio.preferredQuantum
    private var lastInput = "", lastOutput = ""
    private var master: Float = 1, clickLevel: Float = 0
    private var guardTime = 0.016
    private var tempo = 0
    public func start(
        input: Bool, quantum: UInt32 = DrumAudio.preferredQuantum, inputUID: String = "", outputUID: String = ""
    ) throws {
        stop()
        lastQuantum = quantum
        lastInput = inputUID
        lastOutput = outputUID
        do {
            #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                input ? .playAndRecord : .playback, mode: input ? .measurement : .default,
                options: input ? [.defaultToSpeaker] : [])
            try session.setPreferredSampleRate(48000)
            try session.setPreferredIOBufferDuration(Double(quantum) / 48000)
            try session.setActive(true)

            #endif
            #if os(macOS)
            guard let speaker = SoundDevice.object(uid: outputUID, input: false) else {
                throw AudioFailure.unavailable
            }
            let mic = input ? SoundDevice.object(uid: inputUID, input: true) : nil
            guard !input || mic != nil else { throw AudioFailure.unavailable }
            buffers = HardwareBuffer.request(quantum, ids: [mic, speaker].compactMap { $0 })
            var status: Int32 = 0
            hal = cd_halStart(dsp, input, mic ?? 0, speaker, &rate, &outputRate, &status)
            if hal != nil {
                hasInput = input
                focus(activeFocus)
                return
            }
            guard outputUID.isEmpty && (!input || inputUID.isEmpty) else { throw AudioFailure.unavailable }
            #endif
            let graph = AVAudioEngine()
            engine = graph
            outputRate = graph.outputNode.inputFormat(forBus: 0).sampleRate
            guard outputRate > 0,
                let stereo = AVAudioFormat(standardFormatWithSampleRate: outputRate, channels: 2)
            else { throw AudioFailure.unavailable }
            if input {
                let hardware = graph.inputNode
                let format = hardware.outputFormat(forBus: 0)
                rate = format.sampleRate
                guard rate > 0, format.channelCount > 0, !format.isInterleaved,
                    format.commonFormat == .pcmFormatFloat32
                else { throw AudioFailure.unavailable }
                let sink = cd_sink(dsp)
                graph.attach(sink)
                graph.connect(hardware, to: sink, format: format)
            }
            cd_prepare(dsp, rate, outputRate)
            let source = cd_source(dsp, stereo)
            graph.attach(source)
            graph.connect(source, to: graph.mainMixerNode, format: stereo)
            graph.prepare()
            try graph.start()
            hasInput = input
            focus(activeFocus)
        } catch {
            stop()
            throw error
        }
    }
    public func stop() {
        cancelMicComparison()
        loopNotes.removeAll()
        if capturingSurfaces { captureSurfaces(false) }
        engine?.stop()
        #if os(iOS)
        if engine != nil {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        #endif
        engine = nil
        hasInput = false
        #if os(macOS)
        if let hal {
            cd_halStop(hal)
            self.hal = nil
        }
        buffers.forEach { $0.restore() }
        buffers.removeAll()
        #endif
    }

    /// Decode a short sample off the audio thread. AVAudioFile infers the container from its header.
    public func load(_ setup: Setup) throws {
        let missing = setup.samples.filter { imported[$0.key] == nil }
        guard !missing.isEmpty else { return }
        let restart = running
        let input = hasInput
        stop()
        do {
            for (key, bytes) in missing {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try bytes.write(to: url)
                defer { try? FileManager.default.removeItem(at: url) }
                let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
                let format = file.processingFormat
                guard file.length > 1, Double(file.length) <= 10 * format.sampleRate,
                    let storage = AVAudioPCMBuffer(
                        pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length))
                else { throw AudioFailure.invalidFile }
                try file.read(into: storage)
                guard let channels = storage.floatChannelData else { throw AudioFailure.invalidFile }
                let index = cd_import(dsp, channels[0], Int32(storage.frameLength), format.sampleRate)
                guard index >= 0 else { throw AudioFailure.invalidFile }
                imported[key] = index
            }
        } catch {
            if restart {
                try? start(input: input, quantum: lastQuantum, inputUID: lastInput, outputUID: lastOutput)
            }
            throw error
        }
        if restart { try start(input: input, quantum: lastQuantum, inputUID: lastInput, outputUID: lastOutput) }
    }
    public func controls(_ values: StudioPreferences, metronome: Bool) {
        master = values.master
        clickLevel = values.clickVolume
        tempo = metronome ? values.bpm : 0
        cd_controls(dsp, master, guardTime, Int32(tempo), clickLevel)
    }
    public func countIn(_ beats: Int, continuous: Bool = false) {
        cd_countIn(dsp, Int32(max(0, min(beats, 16))), continuous)
    }
    public var beatsRemaining: Int { Int(cd_remaining(dsp)) }
    private var routeNotes = [UInt8]()
    private var loopNotes = [UInt8]()

    public func armLoop(bpm: Int) -> Bool {
        guard !hasInput, (30...300).contains(bpm), cd_armLoop(dsp, Int32(bpm)) else { return false }
        loopNotes = routeNotes
        return true
    }
    public func clearLoop() -> Bool {
        guard cd_clearLoop(dsp) else { return false }
        loopNotes.removeAll()
        return true
    }

    /// Copy the completed first bar on the serial control thread. A slow
    /// UI poll or a dropped flash cannot change the captured performance.
    public func loopClip() -> MIDIClip? {
        guard !loopNotes.isEmpty else { return nil }
        var notes = [CDLoopNote](repeating: CDLoopNote(), count: Int(CDLoopCapacity))
        let info = cd_copyLoop(dsp, &notes, Int32(CDLoopCapacity))
        guard info.count > 0 else { return nil }
        var hits = [(frame: UInt64, note: UInt8, velocity: Int)]()
        for hit in notes.prefix(Int(info.count)) {
            let zone = Int(hit.zone)
            guard loopNotes.indices.contains(zone) else { return nil }
            hits.append((hit.offset, loopNotes[zone], Int(hit.velocity)))
        }
        return MIDIClip(loopAt: Int(info.bpm), rate: info.rate, hits: hits)
    }
    public var loopProgress: Double {
        let info = cd_loopStatus(dsp)
        return info.current ? info.progress : 0
    }
    public var padLoop: PadLoopState {
        let info = cd_loopStatus(dsp)
        guard info.current else { return loopNotes.isEmpty ? .idle : .armed }
        switch Int(info.phase) {
        case CDLoopArmed: return .armed
        case CDLoopRecording: return .recording(Int(info.count), full: info.full)
        case CDLoopPlaying: return .playing(Int(info.count), full: info.full)
        default: return .idle
        }
    }
    /// Host seconds of beat one in the current bar, even when the click is silent.
    /// Tempo changes rebase the origin to preserve the rendered beat phase.
    public func beatOrigin(bpm: Int) -> Double? {
        guard running, (30...300).contains(bpm) else { return nil }
        let origin = cd_beatOrigin(dsp, Int32(bpm))
        return origin.isFinite ? origin : nil
    }
    /// Mic sounds can play notes.
    public private(set) var listening = false
    @discardableResult
    public func configure(_ setup: Setup, muted: Bool = false, calibrating: Bool = false) -> Bool {
        guardTime = setup.guardSeconds
        cd_controls(dsp, master, guardTime, Int32(tempo), clickLevel)
        listening = setup.trigger == .fused
        cd_settings(
            dsp, setup.threshold, setup.bleedDelay, setup.bleedRejection ? setup.bleedGain : 0, setup.lookAhead,
            listening)
        cd_strikeFloor(dsp, calibrating ? 0 : setup.strikeFloor)
        cd_mute(dsp, muted)
        let sound = setup.sound
        let bank = Kit.allCases.firstIndex(of: sound.kit)! * Instrument.allCases.count
        var needed: UInt64 = 0
        var notes = [UInt8]()
        let next = setup.zones.enumerated().map { i, zone in
            let mix = sound.mix(for: zone)
            notes.append(mix.instrument.note)
            let c = zone.calibration
            let sample: Int32
            if let custom = mix.sample.flatMap({ imported[$0] }) {
                sample = custom
            } else {
                sample = Int32(bank + mix.instrument.index)
                needed |= 1 << sample
            }
            return CDRoute(
                zone: Int32(i), sample: sample, level: mix.level, pan: mix.pan, tuning: mix.tuning,
                soft: c.soft, hard: c.hard, curve: c.curve, damping: mix.damping ?? 0)
        }
        guard cd_prepareSounds(dsp, needed) else {
            routes.removeAll()
            routeNotes.removeAll()
            focus([])
            return false
        }
        routes = next
        routeNotes = notes
        focus(setup.zones.indices.first { !setup.zones[$0].cameraOnly }.map { [$0] } ?? [])
        return true
    }
    private var micCapture: MicCapture?

    /// Keep the ordinary detector warm while trying the other threshold
    /// and its corresponding learned strike floor on the same input.
    public func beginMicComparison(
        _ trial: SensitivityTrial, setup: Setup, pattern: GuidedPattern, start: Double
    ) -> Bool {
        cancelMicComparison()
        guard setup.threshold == trial.original, setup.trigger == .fused,
            pattern.freePlayStart == nil, !pattern.prompts.isEmpty else { return false }
        var candidate = setup
        candidate.threshold = trial.threshold
        return beginInputWindow(candidate, pattern: pattern, start: start)
    }

    /// Require a complete mic window on the first scrape check too. Both
    /// detectors use the saved setup and no audio or frames are recorded.
    public func beginScrapeCheck(setup: Setup, pattern: GuidedPattern, start: Double) -> Bool {
        cancelMicComparison()
        guard pattern.slideStart != nil, setup.trigger == .fused,
              !setup.zones.contains(where: \.cameraOnly) else { return false }
        return beginInputWindow(setup, pattern: pattern, start: start)
    }

    /// Reuse the same bounded input window and final route drain as a mic
    /// trial. Both detectors keep the saved threshold and learned floor.
    public func beginSurfaceComparison(setup: Setup, pattern: GuidedPattern, start: Double) -> Bool {
        cancelMicComparison()
        guard PairTimingTrial.supports(setup), setup.learnedSurfaces == 2,
            pattern.restStart != nil, capturingSurfaces else { return false }
        return beginInputWindow(setup, pattern: pattern, start: start)
    }

    /// Verify the whole check without changing the route or the threshold.
    public func beginPairReview(setup: Setup, earlierFrames: Int?, pattern: GuidedPattern, start: Double) -> Bool {
        cancelMicComparison()
        guard let active = PairAdjustment(setup: setup, earlierFrames: earlierFrames, pattern: pattern),
            capturingSurfaces == (active == .surfaceAudio) else { return false }
        return beginInputWindow(setup, pattern: pattern, start: start)
    }

    private func beginInputWindow(_ candidate: Setup, pattern: GuidedPattern, start: Double) -> Bool {
        let token = cd_beginMicComparison(dsp, candidate.threshold, candidate.strikeFloor, start, start + pattern.duration)
        guard token != 0 else { return false }
        micCapture = MicCapture(token: token, pattern: pattern, start: start)
        return true
    }

    /// Call after processSurfaces and before draining the played notes.
    public func pollMicComparison() -> MicComparison.Progress {
        guard let progress = micCapture?.drain(dsp, pendingSurface: pendingSurfaces.first?.time)
        else { return .invalid }
        if case .collecting = progress { return progress }
        cancelMicComparison()
        return progress
    }

    public func cancelMicComparison() {
        guard micCapture != nil else { return }
        cd_cancelMicComparison(dsp)
        micCapture = nil
    }

    public func observe(_ motion: MotionResult, at arrival: Double) {
        if motion.approach { cd_approach(dsp, arrival) }
    }
    public func focus(_ zones: [Int]) { focus(Focus(zones)) }
    // The 5 ms acoustic window must never buy an extra camera frame.
    // Keep changes on the control queue, away from the audio callbacks.
    private var focusChanges: [(time: Double, scene: Focus)] = []
    public func focus(_ scene: Focus, at arrival: Double? = nil) {
        if let arrival {
            if focusChanges.isEmpty { focusChanges.append((-.infinity, activeFocus)) }
            focusChanges.append((arrival, scene))
            while focusChanges.count > 2 && focusChanges[1].time < arrival - 0.5 { focusChanges.removeFirst() }
        } else {
            focusChanges.removeAll(keepingCapacity: true)
        }
        activeFocus = scene
        if running { publish(scene) }
    }
    private func publish(_ scene: Focus) {
        func chord(_ zones: [Int]) -> CDChord {
            func route(_ i: Int) -> CDRoute {
                guard zones.indices.contains(i), routes.indices.contains(zones[i]) else { return empty }
                return routes[zones[i]]
            }
            return CDChord(a: route(0), b: route(1), c: route(2))
        }
        let visual = chord(scene.zones)
        if let rebound = scene.rebound, scene.zones.count == 1, routes.indices.contains(rebound.fallback) {
            cd_reboundScene(dsp, visual.a, Int32(scene.originalPairZone ?? -1),
                            routes[rebound.fallback], Int32(rebound.originalPairZone ?? -1), rebound.start, rebound.returning)
        } else if let original = scene.originalPairZone, scene.zones.count == 1 {
            cd_pairScene(dsp, visual.a, Int32(original))
        } else {
            cd_scene(dsp, visual)
        }
    }
    /// Synchronous input/output callbacks for the recorder integration check.
    /// Keep the live route mapping and rings, without opening devices.
    func simulate(
        _ pcm: UnsafeBufferPointer<Float>, at time: Double, scene: Focus?,
        left: inout [Float], right: inout [Float]
    ) {
        precondition(!running && pcm.count == left.count && pcm.count == right.count)
        if let scene { publish(scene) }
        cd_input(dsp, pcm.baseAddress!, Int32(pcm.count), time)
        cd_output(dsp, &left, &right, Int32(pcm.count), time + 0.0035)
    }
    /// Give the offscreen app controller one output callback without a device.
    @_spi(Preview) public func renderPreview(at time: Double) {
        precondition(!running)
        var left = [Float](repeating: 0, count: 64), right = left
        cd_output(dsp, &left, &right, 64, time)
    }
    @discardableResult public func play(
        _ zone: Int, velocity: Int = 100, time: Double = ProcessInfo.processInfo.systemUptime
    ) -> Bool {
        guard routes.indices.contains(zone) else { return false }
        return cd_play(dsp, routes[zone], Int32(min(127, max(0, velocity))), time)
    }
    public func poll() -> Played? {
        var e = CDEvent()
        guard cd_poll(dsp, &e) else { return nil }
        return Played(
            zone: Int(e.zone), velocity: Int(e.velocity), input: e.time, output: e.output,
            inputBlock: e.inputBlock, accepted: e.accepted, scheduled: e.scheduled, mic: e.mic,
            peak: e.peak, looped: e.looped, originalPairZone: e.originalPairZone >= 0 ? Int(e.originalPairZone) : nil)
    }
    private var surfaceGeneration: UInt32 = 0
    private var pendingSurfaces = [CDImpact]()
    public var supportsSurfaceAudio: Bool { (16000...192000).contains(rate) }
    private var capturingSurfaces = false
    public func captureSurfaces(_ enabled: Bool) {
        capturingSurfaces = enabled && supportsSurfaceAudio
        surfaceGeneration = cd_surfaceMode(dsp, capturingSurfaces)
        pendingSurfaces.removeAll()
    }
    /// Off the audio callback, on the same serial control queue as focus.
    /// Never substitute timbre for a predicted chord or a camera-only pad.
    public func processSurfaces(
        _ setup: Setup, now: Double, learning: Bool,
        compare: ((SurfaceDecision) -> Void)? = nil,
        observe: (Double, SurfaceSignature) -> Void
    ) {
        var item = CDImpact()
        while cd_readImpact(dsp, &item) {
            if item.generation == surfaceGeneration { pendingSurfaces.append(item) }
        }
        while let first = pendingSurfaces.first, first.time + setup.lookAhead <= now {
            var captured = pendingSurfaces.removeFirst()
            let signature = withUnsafePointer(to: &captured) { ptr in
                SurfaceSignature(
                    samples: Array(
                        UnsafeBufferPointer(start: cd_impactSamples(ptr), count: Int(ptr.pointee.count))),
                    rate: rate, monitorBound: ptr.pointee.monitorBound)
            }
            if learning {
                if let signature { observe(captured.time, signature) }
                continue
            }
            let cutoff = captured.time + setup.lookAhead
            let focus =
                focusChanges.isEmpty ? activeFocus : focusChanges.last { $0.time <= cutoff }?.scene ?? Focus([])
            let choice = focus.atOnset(previous: captured.previous, current: captured.time)
            let indices = setup.surfaceRoutes(focus: choice, signature: signature)
            compare?(SurfaceDecision(time: captured.time, camera: choice.zones, assisted: indices))
            let peak = cd_splitPeak(captured.peak, Int32(indices.count))
            for i in indices where routes.indices.contains(i) {
                cd_routeImpact(dsp, routes[i], captured.time, captured.block, peak)
            }
        }
    }
    public var probeTime: Double { cd_probeTime(dsp) }
    public func probe(trigger: Bool = false) { cd_probe(dsp, trigger) }
    /// What the mic heard after the last probe click, once enough has arrived.
    public func heardAfterProbe() -> (samples: [Float], offset: Double)? {
        var samples = [Float](repeating: 0, count: 24576), offset = 0.0
        let count = Int(cd_probeInput(dsp, &samples, Int32(samples.count), &offset))
        return count > 0 ? (Array(samples.prefix(count)), offset) : nil
    }
    /// Check before draining played notes, after input has crossed the end of a take.
    public var recordingRoutesDrained: Bool {
        pendingSurfaces.isEmpty && cd_micRoutesDrained(dsp)
    }
    /// Called after processing surface signatures and before polling events.
    /// Freeze the queue positions once so continuing to play cannot stall Finish.
    func renderedMIDI(through end: Double, mic: Bool, fence: inout CDMIDIFence?) -> Bool {
        if let fence { return cd_midiRendered(dsp, fence) }
        if let first = pendingSurfaces.first, first.time < end { return false }
        var snapshot = CDMIDIFence()
        guard cd_midiFence(dsp, end, mic, &snapshot) else { return false }
        fence = snapshot
        return cd_midiRendered(dsp, snapshot)
    }
    public func record(_ enabled: Bool) { cd_record(dsp, enabled) }
    public func drain(_ write: (Double, UnsafeBufferPointer<Float>, UnsafeBufferPointer<Float>) throws -> Void)
        rethrows
    {
        try drain { time, mic, speaker, _ in try write(time, mic, speaker) }
    }
    public func drain(
        _ write: (Double, UnsafeBufferPointer<Float>, UnsafeBufferPointer<Float>, UnsafeBufferPointer<Float>)
            throws -> Void
    )
        rethrows
    {
        var audio = CDAudio()
        while cd_read(dsp, &audio) {
            try withUnsafePointer(to: &audio) { ptr in
                let n = Int(ptr.pointee.count)
                try write(
                    ptr.pointee.time, UnsafeBufferPointer(start: cd_samples(ptr), count: n),
                    UnsafeBufferPointer(start: cd_speaker(ptr), count: n),
                    UnsafeBufferPointer(start: cd_slope(ptr), count: n))
            }
        }
    }
}
