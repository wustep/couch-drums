import AVFoundation
import CouchDrumsCore
import SwiftUI

private func hostTime() -> Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }

/// Runs on the camera delegate queue. A lock protects configuration swaps
/// only between UI and video. Neither audio callback touches this object.
private final class Analyzer {
    private let lock = NSLock()
    private var tracker: MotionTracker
    private var lag: Double
    private var lookAhead: Double
    private var generation = 0
    init(_ setup: Setup) {
        tracker = MotionTracker(setup)
        lag = setup.lag
        lookAhead = setup.lookAhead
    }
    func reset(_ setup: Setup) -> Int {
        lock.lock()
        defer { lock.unlock() }
        tracker = MotionTracker(setup)
        lag = setup.lag
        lookAhead = setup.lookAhead
        generation += 1
        return generation
    }
    func analyze(_ frame: GrayFrame, arrival: Double) -> (Int, MotionResult, [Zone]) {
        lock.lock()
        defer { lock.unlock() }
        let age = lag > 0 ? lag : max(0, arrival - frame.time)
        let result = tracker.process(frame, lag: max(0, age - lookAhead))
        return (generation, result, tracker.zones)
    }
}

final class Studio: ObservableObject {
    struct Flash: Identifiable {
        let id = UUID()
        var zone: String
        var name: String
        var velocity: Int
        var time: Double
        var instrument: Instrument
    }
    enum Panel: String, Identifiable {
        case sound, setup, settings
        var id: String { rawValue }
    }
    @Published var setup: Setup {
        didSet {
            if oldValue.zones != setup.zones || oldValue.lag != setup.lag || oldValue.anchor != setup.anchor
                || oldValue.id != setup.id || oldValue.lookAhead != setup.lookAhead
            {
                anchored = setup.zones
                generation = analyzer.reset(setup)
            }
            configure()
            saveSoon()
        }
    }
    @Published private(set) var library: [Setup]
    @Published private(set) var anchored: [Zone]
    @Published var panel: Panel?
    @Published var selected = 0
    @Published var live = false
    @Published var videoReady = false
    @Published var aspect = 16.0 / 9
    @Published var deviceID = ""
    @Published var cameraLabel = ""
    @Published var message: String?
    @Published var editing = false
    @Published var drawing = false
    @Published var vertices: [Point] = []
    @Published var history: [Flash] = []
    @Published var latency: Double?
    @Published var bufferInterval: Double?
    @Published var acousticPeak: Double?
    #if os(macOS)
    @Published var hardware: HardwareLatency?
    #else
    @Published var sessionIO: Double?
    #endif
    @Published var cameraAge: Double?
    @Published var prompt = ""
    @Published var lastTake: URL?
    @Published var guiding = false
    @Published var calibrating = false
    @Published var testingEcho = false
    @Published var testingLatency = false
    private var probeCalibration: ProbeCalibration?
    @Published var sensor = false
    @Published var linkStatus = ""
    @Published var pairingCode = ""
    @Published var midiOn = false
    @Published var availableDevices: [AVCaptureDevice] = []
    private var midi: MIDISource?
    private var recorder: SessionRecorder?
    private let audio = DrumAudio()
    private let analyzer: Analyzer
    private var generation = 0
    private var timer: DispatchSourceTimer?
    private var claps = ClapCalibration()
    private var onset: Double?
    private var lastClap = -1.0
    private var visualPeak = 0.0
    private var visualTime = 0.0
    private var lastAge = 0.0
    private var lastPrompt = 0.0
    private var lastFocus: Focus?
    private var saveJob: DispatchWorkItem?
    private let disk = DispatchQueue(label: "CouchDrums.library", qos: .utility)
    private static let store = URL.applicationSupportDirectory.appending(path: "CouchDrums/library.json")
    private lazy var network = SensorLink(
        status: { [weak self] value in
            DispatchQueue.main.async { self?.linkStatus = value }
        },
        receive: { [weak self] packet in
            DispatchQueue.main.async { self?.playRemote(packet) }
        })
    lazy var camera = DrumCamera { [weak self] frame, arrival in
        guard let self else { return }
        let (revision, motion, zones) = self.analyzer.analyze(frame, arrival: arrival)
        DispatchQueue.main.async { [weak self] in
            self?.received(frame, arrival: arrival, revision: revision, motion: motion, zones: zones)
        }
    }
    init(previewSetup: Setup? = nil) {
        if let previewSetup {
            library = [previewSetup]
            setup = previewSetup
            anchored = previewSetup.zones
            analyzer = Analyzer(previewSetup)
            return
        }
        let saved = (try? Data(contentsOf: Self.store)).flatMap {
            try? JSONDecoder().decode([Setup].self, from: $0)
        }
        let valid = saved?.filter { (try? $0.validate()) != nil } ?? []
        let setups = valid.isEmpty ? [Setup.couch, Setup.desk] : valid
        let preferred = UserDefaults.standard.string(forKey: "selectedSetup")
        let current = setups.first { $0.id.uuidString == preferred } ?? setups[0]
        library = setups
        setup = current
        anchored = current.zones
        analyzer = Analyzer(current)
        do { try audio.load(current) } catch { message = error.localizedDescription }
        configure()
    }
    var zone: Zone { setup.zones[min(selected, setup.zones.count - 1)] }
    var quanta: String { "\(audio.backend) · \(audio.frames) frames · \(Int(audio.outputRate)) Hz" }
    var canRecord: Bool { live && videoReady && audio.hasInput && !calibrating && !sensor && !editing }

    func startPolling() {
        guard timer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(deadline: .now(), repeating: .milliseconds(2), leeway: .microseconds(400))
        source.setEventHandler { [weak self] in self?.poll() }
        timer = source
        source.resume()
    }
    private func configure() {
        #if os(iOS)
        let muted = sensor || calibrating
        #else
        let muted = calibrating
        #endif
        audio.configure(setup, muted: muted)
        if let lastFocus {
            audio.focus(lastFocus.filter { setup.zones.indices.contains($0) && !setup.zones[$0].cameraOnly })
        }
    }
    private func beginAudio(input: Bool) throws {
        if audio.running && audio.hasInput == input { return }
        try audio.start(input: input)
        latency = nil
        bufferInterval = nil
        acousticPeak = nil
        #if os(macOS)
        hardware = audio.hardwareLatency
        #else
        let route = AVAudioSession.sharedInstance()
        sessionIO = input ? route.inputLatency + route.outputLatency : nil
        #endif
        startPolling()
        configure()
    }
    func tap(_ index: Int, velocity: Int = 100) {
        guard setup.zones.indices.contains(index) else { return }
        do {
            if !audio.running { try beginAudio(input: false) }
            audio.play(index, velocity: velocity, time: hostTime())
        } catch { message = error.localizedDescription }
    }
    func select(_ index: Int) {
        selected = index
        panel = .sound
    }
    private func playRemote(_ packet: SensorPacket) {
        guard sensor else { return }
        let zones = setup.zones
        if let index = zones.firstIndex(where: { $0.id == packet.zone })
            ?? zones.firstIndex(where: { $0.instrument == packet.instrument })
        {
            tap(index, velocity: packet.velocity)
        }
    }
    func toggleLive() {
        if live {
            stopLive()
            return
        }
        live = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            let video = await AVCaptureDevice.requestAccess(for: .video)
            let mic = self.setup.trigger == .fused ? await AVCaptureDevice.requestAccess(for: .audio) : false
            guard self.live else { return }
            do {
                try self.beginAudio(input: mic)
                if !video {
                    self.live = false
                    self.message = "Enable camera access in Privacy & Security. You can still tap the pads."
                    self.audio.stop()
                    return
                }
                if !mic && self.setup.trigger == .fused {
                    self.setup.trigger = .camera
                    self.message = "Microphone unavailable. Camera-only mode is on."
                }
                self.startCamera()
            } catch {
                self.live = false
                self.message = error.localizedDescription
            }
        }
    }
    func startCamera() {
        generation = analyzer.reset(setup)
        videoReady = false
        availableDevices = DrumCamera.devices
        camera.start(device: deviceID) { [weak self] label in
            DispatchQueue.main.async {
                guard let self, self.live else { return }
                self.cameraLabel = label
                if !self.camera.session.isRunning {
                    self.stopLive()
                    self.message = label
                }
            }
        }
    }
    func stopLive() {
        if guiding { finishTake() }
        live = false
        testingLatency = false
        testingEcho = false
        probeCalibration = nil
        acousticPeak = nil
        videoReady = false
        calibrating = false
        timer?.cancel()
        timer = nil
        camera.stop()
        audio.stop()
        latency = nil
        bufferInterval = nil
        cameraAge = nil
        lastFocus = nil
        prompt = ""
        generation = analyzer.reset(setup)
        configure()
    }
    func shutdown() {
        stopLive()
        network.stop()
        timer?.cancel()
        timer = nil
        saveJob?.cancel()
        let snapshot = library
        disk.sync { try? Self.write(snapshot) }
    }
    func setTrigger(_ trigger: Trigger) {
        let restore = live
        if restore { stopLive() }
        setup.trigger = trigger
        if restore { toggleLive() }
    }
    private func received(_ frame: GrayFrame, arrival: Double, revision: Int, motion: MotionResult, zones: [Zone])
    {
        guard live, generation == revision else { return }
        if !videoReady || aspect != Double(frame.width) / Double(frame.height) {
            videoReady = true
            aspect = Double(frame.width) / Double(frame.height)
        }
        if arrival - lastAge > 0.35 {
            cameraAge = max(0, arrival - frame.time)
            lastAge = arrival
        }
        if !editing && anchored != zones { anchored = zones }
        if !editing && !testingLatency && lastFocus != motion.scene {
            lastFocus = motion.scene
            audio.focus(motion.scene)
        }
        if !editing && !calibrating && !testingLatency {
            for strike in motion.strikes where setup.trigger == .camera || setup.zones[strike.zone].cameraOnly {
                audio.play(strike.zone, velocity: strike.velocity, time: frame.time)
            }
        }
        if calibrating, let onset, arrival >= onset && arrival - onset < 0.32, motion.energy > visualPeak {
            visualPeak = motion.energy
            visualTime = arrival
        }
        if let recorder {
            do { try recorder.append(frame, arrival: arrival) } catch { endFailedRecording(error) }
        }
    }
    private func poll() {
        while let event = audio.poll() {
            guard setup.zones.indices.contains(event.zone) else { continue }
            let verified = !testingLatency || probeCalibration?.matches(event.input - audio.probeTime) == true
            if verified && event.mic && event.latency >= 0 && event.latency < 1 {
                latency = event.latency
                bufferInterval = event.output - event.inputBlock
            }
            if testingLatency { continue }
            if calibrating {
                if event.mic && event.input - lastClap > 0.55 {
                    onset = event.input
                    lastClap = event.input
                    visualPeak = 0
                }
                continue
            }
            let zone = setup.zones[event.zone]
            let flash = Flash(
                zone: zone.id, name: zone.name, velocity: event.velocity,
                time: hostTime(), instrument: setup.sound.mix(for: zone).instrument)
            history = Array((history + [flash]).suffix(32))
            recorder?.append(Hit(event.output, zone.id, event.velocity))
            midi?.send(note: setup.sound.mix(for: zone).instrument.note, velocity: event.velocity)
            #if os(iOS)
            if sensor { network.transmit(zone: zone, velocity: event.velocity) }
            #endif
        }
        if calibrating, let onset, hostTime() - onset > 0.33 {
            if visualPeak > 1 { claps.add(audio: onset, visualArrival: visualTime) }
            self.onset = nil
            if claps.count >= 3, let estimate = claps.estimate {
                setup.lag = estimate
                calibrating = false
                configure()
                prompt = ""
                message = String(format: "Camera lead set to %.1f ms", estimate * 1000)
            } else {
                prompt = "Clap over a zone · \(claps.count)/3"
            }
        }
        if let recorder {
            audio.drain { recorder.append(time: $0, pcm: $1, reference: $2, slope: $3) }
            let elapsed = hostTime() - recorder.start
            if elapsed >= recorder.pattern.duration {
                finishTake()
            } else if elapsed - lastPrompt > 0.04 {
                lastPrompt = elapsed
                if let i = recorder.pattern.index(at: elapsed) {
                    let step = recorder.pattern.prompts[i]
                    let name = setup.zones.first { $0.id == step.zone }?.name ?? step.zone
                    let cue = step.time - elapsed < 0.09 ? "●" : "○"
                    let text = "\(cue)  \(name)  \(i%8+1)/8"
                    if text != prompt { prompt = text }
                }
            }
        }
    }
    func reanchor() {
        setup.zones = anchored
        generation = analyzer.reset(setup)
    }
    func calibrate() {
        claps = ClapCalibration()
        onset = nil
        lastClap = -1
        calibrating.toggle()
        prompt = calibrating ? "Clap over a zone · 0/3" : ""
        configure()
        panel = nil
    }
    func testLatency() {
        guard canRecord, !testingLatency, !testingEcho else { return }
        testingLatency = true
        latency = nil
        bufferInterval = nil
        acousticPeak = nil
        probeCalibration = nil
        var test = Setup.desk
        test.trigger = .camera
        test.zones[0].calibration = Calibration(soft: 0.001, hard: 0.025)
        var mix = Mix(.snare)
        mix.level = 0.18
        test.sounds[0].channels[test.zones[0].id] = mix
        audio.configure(test)
        audio.probe()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { [weak self] in
            guard let self, self.testingLatency else { return }
            guard let echo = self.audio.echo, let calibration = ProbeCalibration(returns: [echo]) else {
                self.finishLatencyTest()
                return
            }
            self.acousticPeak = calibration.peakDelay
            self.probeCalibration = calibration
            test.threshold = calibration.threshold
            self.audio.configure(test)
            self.audio.probe(trigger: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.finishLatencyTest()
            }
        }
    }
    private func finishLatencyTest() {
        guard testingLatency else { return }
        testingLatency = false
        probeCalibration = nil
        configure()
        if latency == nil {
            message = "No verified click response. Try a quiet room and audible speaker volume."
        }
    }
    func testEcho() {
        testingEcho = true
        acousticPeak = nil
        audio.probe()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.testingEcho else { return }
            self.testingEcho = false
            if let echo = self.audio.echo {
                self.acousticPeak = echo.delay
                self.setup.bleedDelay = echo.delay
                self.setup.bleedGain = min(2, max(0.02, echo.gain * 1.55))
            } else {
                self.message = "No click returned. Check the mic and speaker volume."
            }
        }
    }
    func beginTake() {
        do {
            let name = "Take-\(Int(Date().timeIntervalSince1970)).drumsession"
            let url = URL.documentsDirectory.appending(path: "Couch Drums").appending(
                path: name, directoryHint: .isDirectory)
            recorder = try SessionRecorder(
                at: url, setup: setup, rate: audio.rate, start: hostTime(), quantum: audio.inputFrames)
            audio.record(true)
            guiding = true
            lastPrompt = -1
        } catch { message = error.localizedDescription }
    }
    private func endFailedRecording(_ error: Error) {
        audio.record(false)
        recorder = nil
        guiding = false
        prompt = ""
        message = error.localizedDescription
    }
    func finishTake() {
        guard let take = recorder else { return }
        audio.record(false)
        audio.drain { take.append(time: $0, pcm: $1, reference: $2, slope: $3) }
        guiding = false
        prompt = ""
        recorder = nil
        do {
            let session = try take.finish()
            lastTake = take.url
            message =
                "Saved \(session.labels.count) guided labels in Documents/Couch Drums/\(take.url.lastPathComponent)"
        } catch { endFailedRecording(error) }
    }
    func pair() {
        if sensor {
            network.stop()
            sensor = false
            linkStatus = ""
            configure()
            return
        }
        #if os(macOS)
        if live { stopLive() }
        do { try beginAudio(input: false) } catch {
            message = error.localizedDescription
            return
        }
        pairingCode = String(Int.random(in: 100000...999999))
        network.host(code: pairingCode)
        #else
        guard pairingCode.count == 6 else { return }
        network.connect(code: pairingCode)
        if !live { toggleLive() }
        #endif
        sensor = true
        configure()
    }
    func toggleMIDI() {
        do {
            midi = midi == nil ? try MIDISource() : nil
            midiOn = midi != nil
        } catch { message = error.localizedDescription }
    }

    func finishPolygon() {
        guard vertices.count >= 3 else { return }
        let zone = Zone(name: "Pad \(setup.zones.count+1)", instrument: .snare, points: vertices)
        setup.zones.append(zone)
        vertices = []
        drawing = false
        select(setup.zones.count - 1)
    }
    func deleteZone() {
        guard setup.zones.count > 1 else { return }
        var copy = setup
        for i in copy.sounds.indices { copy.sounds[i].channels[zone.id] = nil }
        copy.zones.remove(at: selected)
        selected = 0
        setup = copy
        panel = nil
    }
    func choose(_ new: Setup) {
        do {
            try new.validate()
            try audio.load(new)
            let restart = live && setup.trigger != new.trigger
            if restart { stopLive() }
            lastFocus = nil
            selected = 0
            vertices = []
            drawing = false
            history = []
            setup = new
            if restart { toggleLive() }
        } catch { message = error.localizedDescription }
    }
    func importSample(_ bytes: Data) throws {
        var copy = setup
        var mix = setup.sound.mix(for: zone)
        let key = UUID().uuidString
        copy.samples[key] = bytes
        mix.sample = key
        copy.sounds[copy.activeSound].channels[zone.id] = mix
        try audio.load(copy)
        setup = copy
    }
    private static func write(_ setups: [Setup]) throws {
        try FileManager.default.createDirectory(
            at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(setups).write(to: store, options: .atomic)
    }
    private func saveSoon() {
        if let i = library.firstIndex(where: { $0.id == setup.id }) {
            library[i] = setup
        } else {
            library.append(setup)
        }
        UserDefaults.standard.set(setup.id.uuidString, forKey: "selectedSetup")
        saveJob?.cancel()
        let snapshot = library
        let job = DispatchWorkItem { [weak self] in
            do { try Self.write(snapshot) } catch {
                DispatchQueue.main.async { self?.message = error.localizedDescription }
            }
        }
        saveJob = job
        disk.asyncAfter(deadline: .now() + 0.3, execute: job)
    }
}
