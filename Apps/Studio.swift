import AVFoundation
#if RENDER_SNAPSHOTS
@_spi(Preview) import CouchDrumsCore
#else
import CouchDrumsCore
#endif
import SwiftUI

private func hostTime() -> Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }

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
        case sound, setup, settings, cameraSettings, welcome, checkResults
        var id: String { rawValue }
    }
    @Published var setup: Setup {
        didSet {
            // A different layout or detector setting invalidates a pending comparison,
            // even if the user later puts the control back in its original position.
            if oldValue != setup {
                checkEpoch = nil
                savedTrial = false
                resetPairTiming()
            }
            if oldValue.id != setup.id || oldValue.zones.map(\.id) != setup.zones.map(\.id) {
                clearCheck()
            }
            if oldValue.trigger != setup.trigger || oldValue.zones != setup.zones || oldValue.lag != setup.lag
                || oldValue.anchor != setup.anchor
                || oldValue.ensemble != setup.ensemble || oldValue.chordResponse != setup.chordResponse
                || oldValue.id != setup.id || oldValue.lookAhead != setup.lookAhead
            {
                fastCheck = nil
                let sameView = oldValue.id == setup.id && oldValue.anchor && setup.anchor
                    && setup.zones.hasSameOutlines(as: oldValue.zones)
                anchored = sameView ? setup.zones.moved(to: anchored) : setup.zones
                generation = analyzer.reset(setup, keepingView: sameView)
            }
            // A check vouches only for the values it measured.
            if oldValue.bleedDelay != setup.bleedDelay || oldValue.bleedGain != setup.bleedGain { speakerChecked = false }
            if oldValue.lookAhead != setup.lookAhead || oldValue.useSurfaceAudio != setup.useSurfaceAudio {
                resetRouteMeasurements()
            }
            if !testingLatency { configure() }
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
    @Published var preferences = StudioPreferences() {
        didSet {
            guard !preview, oldValue != preferences else { return }
            if preferences.bpm != oldValue.bpm || preferences.beatGrid != oldValue.beatGrid
                || preferences.showBeatGuide != oldValue.showBeatGuide
            {
                beatGuide = BeatGuide()
            }
            UserDefaults.standard.set(try? JSONEncoder().encode(preferences), forKey: "studio.preferences")
            if preferences.routeDiffers(from: oldValue) && (audio.running || live) {
                let clicking = metronome
                restart()
                if clicking { setMetronome(true) }
            } else if preferences.cameraID != oldValue.cameraID && live && videoReady {
                restart()
            } else {
                updateClick()
            }
        }
    }
    @Published var tutorial: WalkthroughStep?
    /// The learning guide was started by setup, so it returns there.
    private var coached = false
    /// The pads this guide set out to learn. Nil when one pad was opened by itself.
    private var guideQueue: [Int]?
    /// A clean pad moves on by itself, so nobody has to walk back to the device.
    /// The mic is not learning during this pause, which leaves time to move.
    static let guidePause = 2.0
    @Published private(set) var upcomingPad: Int?
    private var movesOnAt = 0.0
    /// The pad to mark on the camera view and the pad grid.
    var guideTarget: Int? { learningZone ?? upcomingPad ?? reviewZone }
    @Published var firstRun = false
    private var watchdog = FrameWatchdog()
    private var micWatchdog = FrameWatchdog(), lastHeard = -Double.infinity
    @Published var metronome = false
    @Published var beatGuide = BeatGuide()
    var showingBeatGuide: Bool {
        metronome && preferences.showBeatGuide && !busy && !editing && !sensor && !countingIn
    }
    func beatPosition() -> Double? {
        if preview { return 1.63 }
        let bpm = preferences.bpm
        guard let start = audio.beatOrigin(bpm: bpm) else { return nil }
        return BeatGuide.position(time: hostTime(), origin: start, bpm: bpm)
    }
    @Published var countingIn = false
    @Published var privacy: AVMediaType?
    @Published var cameraFallback = false
    @Published var padIndex: Int?
    @Published var learningZone: Int?
    struct GuideWarning {
        enum Finding {
            case conflict(Int)
            case weak(Int)
        }
        let target, rival: String
        let finding: Finding
        let reviewed: Int

        func message(other: String) -> String {
            switch finding {
            case .conflict(let count): return "\(count) of \(reviewed) taps looked like \(other)."
            case .weak(let count): return "Camera chose this pad for \(count) of \(reviewed) taps."
            }
        }
    }
    @Published var reviewZone: Int?
    @Published var guideWarning: GuideWarning?
    @Published private(set) var guideAdvice: GuideHelp.Advice?
    private var guideHelp: GuideHelp?
    /// Offered when the learning taps on both pads point to earlier motion.
    @Published private(set) var guideTimingOffer: PairTimingTrial?
    private var guideTiming: GuideTiming?
    @Published var guideTaps = 0
    @Published private(set) var guideMotionTaps = 0
    @Published private(set) var keptPreviousGuide = false
    var guideZones: [Int] { setup.zones.indices.filter { !setup.zones[$0].cameraOnly } }
    var unlearnedPads: [Int] { guideZones.filter { setup.zones[$0].visual?.isScene != true } }
    /// The pads a new guide asks for. Once every pad is learned, it goes through them all again.
    var padsToLearn: [Int] { unlearnedPads.isEmpty ? guideZones : unlearnedPads }
    /// The pads in the guide on screen.
    var guideRun: [Int] {
        guard let guideQueue, let i = learningZone ?? reviewZone, guideQueue.contains(i) else { return guideZones }
        return guideQueue
    }
    var canLearn: Bool { canRecord && setup.trigger == .fused && !cameraFallback && !guideZones.isEmpty }
    private var surfaceGuide = SurfaceGuide()
    @Published var inputs: [SoundDevice] = []
    @Published var outputs: [SoundDevice] = []
    @Published var inputName = "System input"
    @Published var outputName = "System output"
    @Published var sessionInput: Double?
    @Published var sessionOutput: Double?
    var previewImage: CGImage?
    var snapshotTime: Double?
    var preview = false
    private var calibration = PadCalibration()
    private var epoch = UUID()
    private var observers: [NSObjectProtocol] = []
    #if os(macOS)
    private var monitor: RouteMonitor?
    private var deviceMonitor: RouteMonitor?
    #else
    private var activeSessionRoute: [String] = []
    private func routeSignature() -> [String] {
        let audio = AVAudioSession.sharedInstance()
        let route = audio.currentRoute
        return (route.inputs + route.outputs).map(\.uid) + [
            String(audio.sampleRate), String(audio.ioBufferDuration),
        ]
    }
    #endif
    @Published var cameraLabel = ""
    @Published var message: String?
    @Published var editing = false {
        didSet { if editing { resetPairTiming() } }
    }
    @Published var drawing = false
    @Published var vertices: [Point] = []
    @Published var history: [Flash] = []
    @Published var latency: Double?
    @Published var bufferInterval: Double?
    private var routeBegan = -Double.infinity
    private func resetRouteMeasurements() {
        routeBegan = hostTime()
        latency = nil
        bufferInterval = nil
    }
    @Published var acousticPeak: Double?
    #if os(macOS)
    @Published var hardware: HardwareLatency?
    #endif
    @Published private(set) var cameraReading = CameraDelivery.Reading.measuring
    /// The camera moved too far to follow.
    private var cameraGone = false { didSet { cameraMoved = cameraGone } }
    @Published private var cameraMoved = false
    var showingCameraMoved: Bool {
        cameraMoved && !lockMix && !editing && tutorial == nil && learningZone == nil && reviewZone == nil
    }
    func dismissCameraMoved() { cameraMoved = false }
    func previewCameraMoved(_ moved: Bool) {
        precondition(preview)
        cameraGone = moved
    }
    /// False once a live camera turns out not to say when its frames were taken.
    var cameraTimed: Bool {
        if case .live(_, .none, _) = cameraReading { return false }
        return true
    }
    @Published var prompt = ""
    @Published var lastTake: URL?
    @Published var guiding = false
    @Published var checking = false
    @Published private(set) var fastCheck: FastCheck?
    var fastChecking: Bool { fastCheck.map { !$0.finished } ?? false }
    @Published var promptZone: Int?
    @Published var progress: PromptScore?
    @Published private(set) var checkReview: CheckReview?
    @Published private(set) var micTrial: SensitivityTrial?
    @Published private(set) var timingTrial: PairTimingTrial?
    @Published private(set) var timingOffer: PairTimingTrial?
    @Published private(set) var timingComparison: PairTimingComparison?
    @Published private(set) var surfaceTrial: SurfaceTrial?
    @Published private(set) var surfaceComparison: PairRouteComparison?
    private var surfaceDecisions = [SurfaceDecision]()
    private var checkedAdjustment: PairAdjustment?
    @Published private(set) var adjustmentComparison: PairRouteComparison?
    var adjustmentReview: PairAdjustment? { currentCheck ? checkedAdjustment : nil }
    private var comparingSurface: Bool {
        tryingSurfaceAudio || (checking && checkEpoch == epoch && checkedAdjustment == .surfaceAudio)
    }
    @Published private(set) var earlierFrames: Int?
    private var pairHistory = PairMotionHistory()
    private var micResponsesOnly = true
    private var originalFocus: (scene: Focus, delivery: Double)?
    private var frameSize: (width: Int, height: Int)?
    @Published private(set) var savedTrial = false
    private var checkEpoch: UUID? {
        didSet {
            if checkEpoch == nil {
                stopMicComparison()
                if checking && surfaceTrial != nil {
                    audio.captureSurfaces(false)
                    resetRouteMeasurements()
                }
                surfaceDecisions.removeAll()
                surfaceComparison = nil
                adjustmentComparison = nil
            }
        }
    }
    @Published private(set) var micComparison: MicComparison?
    private var awaitingMic = false

    private func stopMicComparison() {
        audio.cancelMicComparison()
        awaitingMic = false
    }

    var sensitivityCard: SensitivityTrial? {
        guard savedTrial || currentCheck else { return nil }
        return micTrial ?? sensitivityOffer
    }

    var sensitivityIssue: SensitivityTrial.Issue? {
        guard currentCheck, micResponsesOnly, let micTrial, let checkReview else { return .incomplete }
        return micTrial.issue(checkReview, comparison: micComparison)
    }
    private var currentCheck: Bool {
        canLearn && checkEpoch == epoch
    }
    var sensitivityOffer: SensitivityTrial? {
        guard micTrial == nil, timingTrial == nil, surfaceTrial == nil,
            micResponsesOnly, currentCheck, let checkReview else { return nil }
        return SensitivityTrial(report: checkReview, setup: setup)
    }
    var surfaceOffer: SurfaceTrial? {
        guard currentCheck, checkedPair, micResponsesOnly, earlierFrames == nil, audio.supportsSurfaceAudio,
            timingOffer == nil, timingTrial == nil, micTrial == nil, surfaceTrial == nil,
            let checkReview else { return nil }
        return SurfaceTrial(report: checkReview, setup: setup)
    }
    var surfaceCard: SurfaceTrial? {
        currentCheck ? surfaceTrial ?? surfaceOffer : nil
    }
    var tryingSurfaceAudio: Bool {
        checking && surfaceTrial != nil && checkEpoch == epoch
    }
    var canUseSurfaceAudio: Bool {
        guard currentCheck, micResponsesOnly, let surfaceTrial, let surfaceComparison,
            surfaceComparison.candidate == checkReview else { return false }
        return surfaceTrial.issue(surfaceComparison) == nil
    }
    var canSaveTrial: Bool {
        !savedTrial && sensitivityIssue == nil
    }
    var sensitivityTimingReview: MicComparison.ShiftedAttack? {
        guard !savedTrial, let micComparison, !micComparison.isScrapeCheck,
            sensitivityIssue == .microphone(.differentAttack) else { return nil }
        return micComparison.shiftedAttack
    }
    var canUseEarlierMotion: Bool {
        guard currentCheck, micResponsesOnly, let timingTrial, let timingComparison,
            timingComparison.earlier == checkReview else { return false }
        return timingTrial.canKeep(timingComparison)
    }
    var activeFrameOffset: Int? {
        guard live, !sensor, !cameraFallback, !editing, !guiding, PairTimingTrial.supports(setup) else { return nil }
        if checking, checkEpoch == epoch, let timingTrial { return timingTrial.framesBack }
        return earlierFrames
    }
    var activeThreshold: Float {
        if checking, awaitingMic, let micTrial, checkEpoch == epoch { return micTrial.threshold }
        return setup.threshold
    }
    var checkResult: PromptScore? { checkReview?.score }
    var checkedPair: Bool { (checkPattern ?? lastCheck)?.restStart != nil }
    var checkingScrapes: Bool { (checkPattern ?? lastCheck)?.slideStart != nil }
    var supportsScrapeCheck: Bool {
        setup.trigger == .fused && !cameraFallback && !setup.zones.contains(where: \.cameraOnly)
    }
    var tapPrompt: Bool { prompt.hasPrefix("Tap ·") || prompt.hasPrefix("Tap softly ·") }
    var returningToCheck: Bool { afterLearning != nil }
    /// "Rest", "Slide gently" and what comes next. These have no pad to point at.
    var restPrompt: String? {
        (checking || guiding) && promptZone == nil && fastCheck == nil && !freePlaying && !prompt.isEmpty ? prompt : nil
    }
    @Published var savedLabels: Int?
    @Published private(set) var savedPair: PlaytestMetadata?
    var recordingPair: Bool { recorder?.pattern.restStart != nil }
    var recordingPhrases: Bool { recorder?.phrasePads != nil }
    @Published private(set) var savedPhrases: PlaytestMetadata?
    @Published var exportingMovie = false
    @Published var freePlaying = false
    private var checkPattern: GuidedPattern?
    private var lastCheck: GuidedPattern?
    private var afterLearning: GuidedPattern?
    private var checkStart: Double = 0
    private var responses = [Hit]()
    private var ordinaryResponses = [Hit]()
    private var dropsAtStart = 0
    @Published var calibrating = false
    @Published var testingEcho = false
    /// The last speaker check finished without hearing its own clicks.
    @Published private(set) var noEcho = false
    /// The speaker check heard its clicks on the current route. The latency test doesn't count.
    @Published private(set) var speakerChecked = false
    @Published var testingLatency = false
    private var probeCalibration: ProbeCalibration?
    @Published var sensor = false
    @Published var linkStatus = ""
    @Published var pairingCode = ""
    @Published var midiOn = false
    @Published var padStatus = PadTake.Status.idle
    @Published private(set) var finishingMIDI = false
    @Published var padLoop = PadLoopState.idle
    var looping: Bool { padLoop != .idle }
    var loopProgress: Double { preview ? 0.58 : audio.loopProgress }
    private var padTake = PadTake()
    private let padDirectory: URL
    @Published var availableDevices: [AVCaptureDevice] = []
    private var midi: MIDISource?
    private var recorder: SessionRecorder?
    private let audio = DrumAudio()
    private let analyzer: LiveAnalyzer
    private var generation = 0
    private var timer: DispatchSourceTimer?
    private var claps = ClapCalibration()
    private var onset: Double?
    private var lastClap = -1.0
    private var visualPeak = 0.0
    private var visualTime = 0.0
    private var delivery = CameraDelivery()
    private var lastPrompt = 0.0
    private var lastFocus: Focus?
    private var saveJob: DispatchWorkItem?
    private let disk = DispatchQueue(label: "CouchDrums.library", qos: .utility)
    private static let store = URL.applicationSupportDirectory.appending(path: "CouchDrums/library.json")
    private lazy var network = SensorLink(
        status: { [weak self] value in
            DispatchQueue.main.async {
                guard let self, self.sensor else { return }
                self.linkStatus = value
                if value == "Paired" { self.pairingCode = "" }
                #if os(iOS)
                self.configure()
                #endif
            }
        },
        receive: { [weak self] packet in
            DispatchQueue.main.async { self?.playRemote(packet) }
        })
    lazy var camera = DrumCamera(onRotation: { [weak self] in
        DispatchQueue.main.async { [weak self] in
            self?.resetPairTiming()
            self?.guideTiming = nil
            self?.resetDelivery()
        }
    }) { [weak self] frame, arrival in
        guard let self else { return }
        let (revision, motion, zones) = self.analyzer.analyze(frame, arrival: arrival)
        DispatchQueue.main.async { [weak self] in
            self?.received(frame, arrival: arrival, revision: revision, motion: motion, zones: zones)
        }
    }
    init(previewSetup: Setup? = nil, padDirectory: URL = URL.documentsDirectory.appending(path: "Couch Drums")) {
        self.padDirectory = padDirectory
        if let previewSetup {
            preview = true
            library = [previewSetup]
            setup = previewSetup
            anchored = previewSetup.zones
            analyzer = LiveAnalyzer(previewSetup)
            audio.configure(previewSetup)
            return
        }
        let file = try? Data(contentsOf: Self.store)
        let saved = file.map(SetupLibrary.read)
        if let file, saved?.complete == false {
            try? file.write(to: Self.store.deletingLastPathComponent().appending(path: "library-unread.json"), options: .atomic)
        }
        let valid = saved?.setups ?? []
        let setups = valid.isEmpty ? [Setup.couch, Setup.starter, Setup.desk] : valid
        let preferred = UserDefaults.standard.string(forKey: "selectedSetup")
        let current = setups.first { $0.id.uuidString == preferred } ?? setups[0]
        library = setups
        setup = current
        anchored = current.zones
        analyzer = LiveAnalyzer(current)
        preferences = StudioPreferences.restore(UserDefaults.standard.data(forKey: "studio.preferences"))
        observeRoutes()
        if !UserDefaults.standard.bool(forKey: "studio.welcomed") {
            firstRun = true
            panel = .welcome
        }
        do { try audio.load(current) } catch { message = error.localizedDescription }
        configure()
    }
    var zone: Zone { setup.zones[max(0, min(selected, setup.zones.count - 1))] }
    var quanta: String { "\(audio.backend) · \(audio.frames) frames · \(Int(audio.outputRate)) Hz" }
    var isCalibrating: Bool { calibrating || padIndex != nil || learningZone != nil || reviewZone != nil }
    var busy: Bool { checking || fastChecking || guiding || isCalibrating || testingEcho || testingLatency }
    var recordingPads: Bool { padStatus.isRecording }
    var retryMIDI: Bool {
        if case .retry = padStatus { return true }
        return false
    }
    var padsOnly: Bool { !live && !editing && !sensor }
    /// Nobody touches the device while these run, so the screen could lock and stop them.
    var staysAwake: Bool { live || sensor || looping || metronome }
    var lockMix: Bool { busy || recordingPads || looping }
    var lockSettings: Bool { guiding || checking || fastChecking || recordingPads || looping }
    var canRecordLiveMIDI: Bool {
        live && videoReady && !lockMix && !sensor && !editing && !retryMIDI
    }
    var canRecord: Bool { canRecordLiveMIDI && (audio.hasInput || preview) }
    var showMIDI: Bool { padStatus != .idle && (padsOnly || (live && !sensor && !busy)) }
    var midiIssue: PadTake.Issue? { padTake.issue }
    var roundTrip: RoundTrip? {
        RoundTrip(input: sessionInput, output: sessionOutput, scheduling: latency)
    }

    func refreshDevices() {
        guard !preview else { return }
        availableDevices = DrumCamera.devices
        #if os(macOS)
        inputs = SoundDevice.list(input: true)
        outputs = SoundDevice.list(input: false)
        func name(_ devices: [SoundDevice], _ input: Bool, _ uid: String) -> String {
            let resolved = SoundDevice.resolve(
                uid: uid, available: devices, system: SoundDevice.system(input: input))
            return devices.first { $0.object == resolved }?.title ?? "Unavailable"
        }
        inputName = name(inputs, true, preferences.inputUID)
        outputName = name(outputs, false, preferences.outputUID)
        #else
        let route = AVAudioSession.sharedInstance().currentRoute
        inputName = route.inputs.first?.portName ?? "System microphone"
        outputName = route.outputs.first?.portName ?? "System speaker"
        #endif
    }
    private func observeRoutes() {
        func observe(
            _ name: Notification.Name, object: Any? = nil, action: @escaping (Studio, Notification) -> Void
        ) {
            observers.append(
                NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) {
                    [weak self] note in
                    if let self { action(self, note) }
                })
        }
        observe(AVCaptureDevice.wasConnectedNotification) { s, _ in s.refreshDevices() }
        observe(AVCaptureDevice.wasDisconnectedNotification) { s, notification in
            s.refreshDevices()
            guard s.live, let disconnected = notification.object as? AVCaptureDevice,
                s.camera.session.inputs.compactMap({ ($0 as? AVCaptureDeviceInput)?.device.uniqueID }).contains(
                    disconnected.uniqueID)
            else { return }
            s.interrupt("Camera disconnected. Choose a camera in Settings or play the pads.")
        }
        for name in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
            observe(name, object: camera.session) { s, _ in
                if s.live { s.interrupt("Camera paused. Tap Go live to reconnect when it’s available.") }
            }
        }
        #if os(macOS)
        monitor = RouteMonitor { [weak self] in
            guard let self else { return }
            self.refreshDevices()
            guard self.audio.running else { return }
            let mic = self.audio.hasInput ? SoundDevice.object(uid: self.preferences.inputUID, input: true) : nil
            let out = SoundDevice.object(uid: self.preferences.outputUID, input: false)
            if self.audio.activeDevices != [mic, out].compactMap({ $0 }) {
                self.interrupt("The audio route changed. Check Audio in Settings, then tap Go live.")
            }
        }
        #else
        observe(AVAudioSession.interruptionNotification) { s, n in
            if n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                == AVAudioSession.InterruptionType.began.rawValue
            {
                s.interrupt("Audio interrupted. Tap Go live to resume.")
            }
        }
        observe(AVAudioSession.routeChangeNotification) { s, n in
            s.refreshDevices()
            guard let code = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                let reason = AVAudioSession.RouteChangeReason(rawValue: code)
            else { return }
            guard !s.activeSessionRoute.isEmpty, s.routeSignature() != s.activeSessionRoute else { return }
            if [
                .newDeviceAvailable, .oldDeviceUnavailable, .noSuitableRouteForCategory,
                .routeConfigurationChange, .override,
            ].contains(reason) {
                s.interrupt("Audio route changed. Tap Go live to reconnect and check calibration.")
            }
        }
        observe(AVAudioSession.mediaServicesWereResetNotification) { s, _ in
            s.interrupt("Audio services restarted. Tap Go live to reconnect.")
        }
        #endif
    }
    deinit { for observer in observers { NotificationCenter.default.removeObserver(observer) } }
    private func interrupt(_ text: String) {
        guard live || audio.running || metronome || sensor else { return }
        stopLive()
        message = text
    }
    func privacySettings() {
        #if os(macOS)
        let key = privacy == .audio ? "Microphone" : "Camera"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + key) {
            NSWorkspace.shared.open(url)
        }
        #else
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        #endif
        privacy = nil
    }
    func finishIntro(live: Bool, kit: FirstKit?) {
        // Later visits through Quick start keep the setup in use.
        if firstRun, let kit, setup.name != kit.template.name {
            choose(library.first { $0.name == kit.template.name } ?? kit.template)
        }
        firstRun = false
        if !preview { UserDefaults.standard.set(true, forKey: "studio.welcomed") }
        panel = nil
        guard live else { return }
        tutorial = .outlines
        if !self.live { toggleLive() }
        else if !audio.hasInput && !preview { tutorial = nil }
        else { placeOutlines() }
    }
    /// The step to show now. The speaker check keeps its own card up.
    var coachStep: WalkthroughStep? {
        guard let tutorial else { return nil }
        let working = editing ? tutorial == .outlines : canRecord || testingEcho
        return working ? tutorial : nil
    }
    private func placeOutlines() {
        if tutorial == .outlines, live, videoReady, !editing { toggleEditing() }
    }
    /// Finish or skip this step. Skipping the learning step ends setup.
    func advanceSetup() {
        let next = tutorial == .learn ? nil : tutorial?.next
        noEcho = false
        if tutorial == .outlines && editing { stopEditing() }
        tutorial = next
    }
    /// One drag moves every outline, along with what the pads learned.
    @Published var movingAll = false { didSet { if !movingAll { endMoveAll(); moved = nil } } }
    /// Always measured from the outlines before the first drag, so nothing wears off.
    private var moved: (start: [Zone], offset: Point, drag: Point)?
    func moveAll(by drag: Point) {
        guard editing, movingAll else { return }
        if moved?.start.map(\.id) != setup.zones.map(\.id) { moved = (setup.zones, Point(0, 0), drag) }
        moved?.drag = drag
        placeMoved(learned: false)
    }
    func endMoveAll() {
        guard let last = moved, last.drag != Point(0, 0) else { return }
        moved = (last.start, last.offset + last.drag, Point(0, 0))
        placeMoved(learned: true)
    }
    private func placeMoved(learned: Bool) {
        guard let moved, moved.start.map(\.id) == setup.zones.map(\.id) else { return }
        var zones = setup.zones
        for (i, pad) in moved.start.shifted(by: moved.offset + moved.drag, learned: learned).enumerated() {
            zones[i].points = pad.points
            if learned { zones[i].visual = pad.visual }
        }
        setup.zones = zones
    }
    /// After a knock every outline is off by the same amount.
    func fixOutlines() {
        guard !editing else { return }
        toggleEditing()
        movingAll = setup.zones.count > 1
    }
    func toggleEditing() {
        if editing {
            if tutorial == .outlines { advanceSetup() } else { stopEditing() }
        } else {
            reanchor()
            editing = true
            drawing = false
            vertices = []
        }
    }
    private func stopEditing() {
        movingAll = false
        // The outlines fit the picture they were just drawn on, wherever the camera went meanwhile.
        resetPairTiming()
        anchored = setup.zones
        generation = analyzer.reset(setup)
        cameraGone = false
        editing = false
        drawing = false
        vertices = []
    }
    func resetPreferences() {
        stopLive()
        if midiOn { toggleMIDI() }
        preferences = StudioPreferences()
        setup.resetControls()
        refreshDevices()
    }
    func setMetronome(_ enabled: Bool) {
        guard !countingIn else { return }
        do {
            if enabled && !audio.running { try beginAudio(input: false) }
            beatGuide = BeatGuide()
            metronome = enabled
            updateClick()
        } catch { message = error.localizedDescription }
    }
    private func updateClick() {
        let enabled = (metronome || countingIn) && !checking && !fastChecking && !recordingPair && !recordingPhrases
            && !isCalibrating
            && !testingLatency && !testingEcho
        if !showingBeatGuide && !beatGuide.offsets.isEmpty { beatGuide = BeatGuide() }
        audio.controls(preferences, metronome: enabled)
    }

    func startPolling() {
        guard timer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(deadline: .now(), repeating: .milliseconds(2), leeway: .microseconds(400))
        source.setEventHandler { [weak self] in self?.poll() }
        timer = source
        source.resume()
    }
    private func configure() {
        if (isCalibrating || testingLatency || testingEcho) && (earlierFrames != nil || timingTrial != nil) {
            resetPairTiming()
        }
        #if os(iOS)
        let muted = (sensor && linkStatus == "Paired") || isCalibrating
        #else
        let muted = isCalibrating
        #endif
        updateClick()
        var active = setup
        // During a sensitivity trial the saved detector stays warm.
        // Only the input callback selects which crossings become notes.
        // The speaker check listens for its own clicks. Drum sounds would cover them.
        if cameraFallback || testingEcho { active.trigger = .camera }
        guard audio.configure(active, muted: muted, calibrating: isCalibrating) else {
            checkEpoch = nil
            resetPairTiming()
            message = "Unable to prepare the drum sounds. Free some memory and choose a kit again."
            return
        }
        let assist = !isCalibrating && !testingEcho && !testingLatency
            && (setup.useSurfaceAudio == true || tryingSurfaceAudio) && setup.learnedSurfaces >= 2
        audio.captureSurfaces(active.trigger == .fused && (learningZone != nil || assist))
        if isCalibrating {
            audio.focus([padIndex ?? selected])
        } else if let lastFocus {
            audio.focus(lastFocus.filter { setup.zones.indices.contains($0) && !setup.zones[$0].cameraOnly })
        }
    }
    private func beginAudio(input: Bool) throws {
        if audio.running && audio.hasInput == input { return }
        #if os(macOS)
        deviceMonitor = nil
        #else
        activeSessionRoute = []
        #endif
        try audio.start(
            input: input, quantum: preferences.buffer, inputUID: preferences.inputUID,
            outputUID: preferences.outputUID)
        beatGuide = BeatGuide()
        latency = nil
        bufferInterval = nil
        acousticPeak = nil
        speakerChecked = false
        #if os(macOS)
        hardware = audio.hardwareLatency
        sessionInput = hardware?.input.hardware
        sessionOutput = hardware?.output.hardware
        let token = epoch
        deviceMonitor = RouteMonitor(devices: audio.activeDevices) { [weak self] in
            guard let self, self.epoch == token else { return }
            self.interrupt("The audio device changed format or disconnected. Tap Go live to reconnect.")
        }
        #else
        activeSessionRoute = routeSignature()
        let route = AVAudioSession.sharedInstance()
        sessionInput = input ? route.inputLatency : nil
        sessionOutput = input ? route.outputLatency : nil
        #endif
        startPolling()
        configure()
    }
    func tap(_ index: Int, velocity: Int = 100) {
        guard !busy, setup.zones.indices.contains(index) else { return }
        do {
            if !preview && !audio.running { try beginAudio(input: false) }
            let time = hostTime()
            let level = min(127, velocity)
            guard audio.play(index, velocity: level, time: time), recordingPads, !padTake.isLive else { return }
            let note = setup.sound.mix(for: setup.zones[index]).instrument.note
            padTake.record(note: note, velocity: level, time: time)
            padStatus = padTake.status
            if padTake.atLimit(time: time) { finishPads() }
        } catch { message = error.localizedDescription }
    }
    func togglePadRecording() {
        guard !busy, !looping, panel == nil, !sensor, !editing else { return }
        switch padStatus {
        case .recording where padTake.isLive:
            padTake.requestFinish(at: hostTime())
            finishingMIDI = true
        case .recording, .retry:
            finishPads()
        case .idle, .saved:
            guard padsOnly || canRecordLiveMIDI else { return }
            dismissResult()
            if live {
                tutorial = nil
                padTake.beginLive(setup: setup, bpm: preferences.bpm, at: hostTime(),
                                  mic: audio.hasInput, dropped: audio.dropped)
            } else {
                padTake.begin(bpm: preferences.bpm)
            }
            padStatus = padTake.status
        }
    }
    func toggleLoop() {
        guard padsOnly, !busy, !recordingPads, panel == nil else { return }
        if looping {
            guard audio.clearLoop() else {
                message = "The audio queue is full. Try clearing the loop again."
                return
            }
            padLoop = .idle
            return
        }
        if case .retry = padStatus { return }
        do {
            if !preview && !audio.running { try beginAudio(input: false) }
            guard audio.armLoop(bpm: preferences.bpm) else {
                message = "Couldn’t start a loop. Check the audio output and try again."
                return
            }
            dismissResult()
            beatGuide = BeatGuide()
            padLoop = .armed
        } catch { message = error.localizedDescription }
    }
    var canSaveLoop: Bool {
        guard case .playing = padLoop, padsOnly, !busy, panel == nil else { return false }
        switch padStatus {
        case .idle, .retry: return true
        case .saved, .recording: return false
        }
    }
    func saveLoop() {
        guard canSaveLoop else { return }
        if case .retry = padStatus {
            finishPads()
            return
        }
        guard let clip = audio.loopClip() else {
            message = "The bar isn’t ready. Wait for the loop to repeat and try again."
            return
        }
        finishPads(loop: clip)
    }
    private func finishPads(loop: MIDIClip? = nil) {
        finishingMIDI = false
        defer { padStatus = padTake.status }
        do {
            if let loop { try padTake.saveLoop(loop, in: padDirectory) }
            else {
                let wasLive = padTake.isLive
                try padTake.finish(in: padDirectory, dropped: audio.dropped)
                if wasLive && padTake.status == .idle {
                    message = "No notes were captured. No MIDI file was saved."
                }
            }
        } catch {
            message = "MIDI couldn’t be saved. The take is still in memory. Retry before quitting. "
                + error.localizedDescription
        }
    }
    func select(_ index: Int) {
        guard !lockMix else { return }
        selected = index
        panel = .sound
    }
    private func playRemote(_ packet: SensorPacket) {
        guard sensor, audio.running, !isCalibrating, !testingEcho, !testingLatency else { return }
        if !audio.playRemote(packet, setup: setup, time: hostTime()) {
            linkStatus = "Use the same setup on both devices"
        } else if linkStatus != "Paired" {
            linkStatus = "Paired"
        }
    }
    func toggleLive() {
        guard !recordingPads, !looping else { return }
        if live {
            stopLive()
            return
        }
        #if os(macOS)
        // Do not arm a second microphone while receiving phone hits.
        if sensor { pair() }
        #endif
        dismissPadResult()
        live = true
        privacy = nil
        epoch = UUID()
        let token = epoch
        Task { @MainActor [weak self] in
            guard let self, self.epoch == token else { return }
            let video = await AVCaptureDevice.requestAccess(for: .video)
            guard self.epoch == token else { return }
            let mic =
                video && self.setup.trigger == .fused ? await AVCaptureDevice.requestAccess(for: .audio) : false
            guard self.epoch == token else { return }
            let plan = CapturePlan.resolve(video: video, mic: mic, requested: self.setup.trigger)
            guard plan != .pads else {
                self.stopLive()
                self.privacy = .video
                self.message = "Camera access is off. Enable it in Settings or keep playing the pads."
                return
            }
            do {
                if !mic { self.tutorial = nil }
                self.cameraFallback = !mic && self.setup.trigger == .fused
                try self.beginAudio(input: plan == .fused)
                if self.cameraFallback {
                    self.privacy = .audio
                    self.message =
                        "Microphone access is off. Camera-only play is available. Enable the mic for faster triggers and recording."
                }
                self.startCamera()
            } catch {
                self.stopLive()
                self.message = error.localizedDescription
            }
        }
    }
    private func resetDelivery() {
        delivery = CameraDelivery()
        cameraReading = .measuring
    }
    private func updateDelivery(at now: Double) {
        let value = delivery.poll(at: now)
        if value != cameraReading { cameraReading = value }
    }
    private func startCamera() {
        resetDelivery()
        cameraLabel = ""
        resetPairTiming()
        guideTiming = nil
        frameSize = nil
        let token = epoch
        watchdog.start(at: hostTime())
        if audio.hasInput { micWatchdog.start(at: hostTime()) }
        generation = analyzer.reset(setup, keepingView: true)
        videoReady = false
        availableDevices = DrumCamera.devices
        camera.start(device: preferences.cameraID) { [weak self] label in
            DispatchQueue.main.async {
                guard let self, self.live, self.epoch == token else { return }
                self.cameraLabel = label
                if !self.camera.session.isRunning {
                    self.stopLive()
                    self.message = label
                }
            }
        }
    }
    /// Some changes need the audio and camera to start again. A paired device stays paired.
    private func restart(applying change: () -> Void = {}) {
        let resume = live
        stopLive(keepingLink: true)
        change()
        if resume {
            toggleLive()
        } else if sensor {
            // A Mac that plays a paired iPhone's hits has audio but no camera.
            do {
                try beginAudio(input: false)
            } catch {
                pair()
                message = error.localizedDescription
            }
        }
    }
    func stopLive(keepingLink: Bool = false) {
        resetPairTiming()
        guideTiming = nil
        if recordingPads {
            if padTake.isLive { padTake.requestFinish(at: hostTime()) }
            else { finishPads() }
        }
        padLoop = .idle
        afterLearning = nil
        epoch = UUID()
        watchdog.stop()
        micWatchdog.stop()
        if tutorial == .outlines && editing { stopEditing() }
        tutorial = nil
        coached = false
        guideQueue = nil
        #if os(macOS)
        deviceMonitor = nil
        #else
        activeSessionRoute = []
        #endif
        if guiding || checking { finishTake() }
        fastCheck = nil
        if sensor && !keepingLink {
            network.stop()
            sensor = false
            linkStatus = ""
            pairingCode = ""
        }
        endLearning()
        padIndex = nil
        cameraFallback = false
        metronome = false
        beatGuide = BeatGuide()
        sessionInput = nil
        sessionOutput = nil
        #if os(macOS)
        hardware = nil
        #endif
        live = false
        testingLatency = false
        testingEcho = false
        noEcho = false
        probeCalibration = nil
        acousticPeak = nil
        speakerChecked = false
        videoReady = false
        cameraGone = false
        calibrating = false
        timer?.cancel()
        timer = nil
        camera.stop()
        audio.stop()
        if recordingPads && padTake.isLive {
            // Interruptions cannot wait for another input or render callback.
            // Salvage the final published notes before configure can reset the rings.
            while let event = audio.poll() { padTake.record(event) }
            finishPads()
        }
        latency = nil
        bufferInterval = nil
        resetDelivery()
        lastFocus = nil
        prompt = ""
        // Going live again continues from the same view, even after a knock.
        generation = analyzer.reset(setup, keepingView: true)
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
        if live { restart { setup.trigger = trigger } } else { setup.trigger = trigger }
    }
    private func received(_ frame: GrayFrame, arrival: Double, revision: Int, motion: MotionResult, zones: [Zone])
    {
        guard live, generation == revision else { return }
        watchdog.received(at: arrival)
        if let frameSize, frameSize != (frame.width, frame.height) {
            resetPairTiming()
            guideTiming = nil
            resetDelivery()
        }
        delivery.record(capture: frame.hasCaptureTime ? frame.time : nil, ready: hostTime())
        frameSize = (frame.width, frame.height)
        if !videoReady || aspect != Double(frame.width) / Double(frame.height) {
            if videoReady {
                // A session has a single frame shape. Finalize the old take
                // before appending the first differently oriented buffer.
                checkEpoch = nil
                if guiding || checking { finishTake() }
                if fastChecking { endFastCheck() }
                if isCalibrating { cancelCalibration() }
                lastFocus = nil
            }
            videoReady = true
            aspect = Double(frame.width) / Double(frame.height)
            // Changing the setup resets the analyzer, so let this frame finish.
            if tutorial == .outlines { DispatchQueue.main.async { [weak self] in self?.placeOutlines() } }
        }
        if !editing && anchored != zones { anchored = zones }
        if motion.cameraGone != cameraGone { cameraGone = motion.cameraGone }
        if learningZone != nil {
            guideTiming?.append(capture: frame.time, delivery: arrival, side: motion.pairSide)
        }
        if !editing && !isCalibrating && !testingLatency && !testingEcho {
            audio.observe(motion, at: arrival)
            let choice = pairFocus(motion, capture: frame.time, delivery: arrival)
            if lastFocus != choice {
                lastFocus = choice
                audio.focus(choice, at: arrival)
            }
            for strike in motion.strikes
            where setup.zones.indices.contains(strike.zone)
                && (cameraFallback || setup.trigger == .camera || setup.zones[strike.zone].cameraOnly)
            {
                audio.play(strike.zone, velocity: strike.velocity, time: frame.time)
            }
            if finishingMIDI { padTake.cameraSubmitted(at: frame.time) }
        }
        if calibrating, let onset, arrival >= onset && arrival - onset < 0.32, motion.energy > visualPeak {
            visualPeak = motion.energy
            visualTime = arrival
        }
        if let recorder {
            do { try recorder.append(frame, arrival: arrival) } catch { endFailedRecording(error) }
        }
    }
    /// When the mic was last heard. Nil without a mic.
    private var heardThrough: Double? {
        #if RENDER_SNAPSHOTS
        if preview { return previewHeardThrough }
        #endif
        return audio.hasInput ? audio.heardThrough : nil
    }
    private func poll() {
        if let originalFocus, hostTime() - originalFocus.delivery >= 0.15 { restoreCameraFocus() }
        if looping {
            let snapshot = audio.padLoop
            if snapshot != .idle && snapshot != padLoop { padLoop = snapshot }
        }
        if recordingPads && !padTake.isLive && padTake.atLimit(time: hostTime()) { finishPads() }
        if live {
            let now = hostTime()
            if watchdog.stalled(at: now) {
                interrupt("No camera frames arrived. Check your camera, then tap Go live.")
                return
            }
            if let heard = heardThrough {
                // Going live again resets the clock, which is not sound.
                if heard != lastHeard && heard.isFinite { micWatchdog.received(at: now) }
                lastHeard = heard
                if micWatchdog.stalled(at: now) {
                    interrupt("The mic stopped sending sound. Tap Go live to reconnect.")
                    return
                }
            }
            updateDelivery(at: now)
        }
        if countingIn {
            let beats = audio.beatsRemaining
            if beats == 0 {
                countingIn = false
                updateClick()
                if recorder == nil { recordTake() }
            } else {
                // Arm one beat before the first cue. The last count click
                // precedes the first label window even at the fastest tempo.
                if beats == 1 && recorder == nil { recordTake() }
                let next = "Count in · " + String(beats)
                if prompt != next { prompt = next }
            }
        }
        // A previous guide can leave a completed impact queued after its
        // generation changes. Discard it before testing for an empty route queue.
        if learningZone != nil || setup.useSurfaceAudio == true || tryingSurfaceAudio
            || recordingPair || awaitingMic || finishingMIDI
        {
            var route = setup
            if tryingSurfaceAudio { route.useSurfaceAudio = true }
            audio.processSurfaces(route, now: hostTime(), learning: learningZone != nil,
                                  compare: comparingSurface ? observeSurfaceDecision : nil) { time, sound in
                self.learn(time, sound)
            }
        }
        // Once every in-window route has fired, this same poll collects
        // its played notes before reviewing the check.
        if awaitingMic {
            switch audio.pollMicComparison() {
            case .collecting: break
            case .invalid:
                awaitingMic = false
                finishTake()
                message = "The mic comparison was interrupted. Check again to retry."
            case .complete(let comparison):
                awaitingMic = false
                micComparison = comparison
            }
        }
        // Confirm input coverage on a prior drain, then empty the played-note
        // queue after the last delayed route. Never claim a silent rest on timeout.
        let pairDrained = recordingPair && recorder?.capturedPairEnd(inputFrames: audio.inputFrames) == true
            && audio.recordingRoutesDrained
        let liveTake = recordingPads && padTake.isLive
        let midiDrained = liveTake && padTake.readyToFinish(audio: audio, at: hostTime())
        while let event = audio.poll() {
            if learningZone != nil || reviewZone != nil { continue }
            guard setup.zones.indices.contains(event.zone) else { continue }
            let verified = !testingLatency || probeCalibration?.matches(event.input - audio.probeTime) == true
            if verified && event.mic && event.input >= routeBegan && event.latency >= 0 && event.latency < 1 {
                latency = event.latency
                bufferInterval = event.output - event.inputBlock
            }
            if testingLatency || testingEcho || countingIn { continue }
            if let i = padIndex, setup.zones.indices.contains(i) {
                guard event.mic, event.zone == i else { continue }
                if var result = calibration.observe(event.peak) {
                    result.curve = setup.zones[i].calibration.curve
                    setup.zones[i].calibration = result
                    cancelCalibration()
                    if tutorial == .learn { tutorial = nil }
                    message = "Saved the velocity range for " + setup.zones[i].name + "."
                } else {
                    padPrompt(i)
                }
                continue
            }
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
            // Repeats light the pads. Only the player's own strokes are
            // eligible for timing feedback, MIDI output and capture.
            if event.looped { continue }
            if liveTake { padTake.record(event) }
            if showingBeatGuide, panel == nil, let origin = audio.beatOrigin(bpm: preferences.bpm) {
                beatGuide.observe(time: event.input, origin: origin, bpm: preferences.bpm, grid: preferences.beatGrid)
            }
            if fastChecking, event.mic { fastCheck?.observe(zone.id, at: event.input) }
            if checking, acceptsCheckInput(event.input) {
                if !event.mic { micResponsesOnly = false }
                let reply = Hit(event.input - checkStart, zone.id, event.velocity)
                responses.append(reply)
                if timingTrial != nil || (checkedAdjustment != nil && checkedAdjustment != .surfaceAudio) {
                    let original = event.originalPairZone ?? event.zone
                    if setup.zones.indices.contains(original) {
                        ordinaryResponses.append(Hit(reply.time, setup.zones[original].id, reply.velocity))
                    }
                }
            }
            recorder?.append(event, zone: zone.id)
            midi?.send(note: setup.sound.mix(for: zone).instrument.note, velocity: event.velocity)
            #if os(iOS)
            if sensor && linkStatus == "Paired" { network.transmit(zone: zone, velocity: event.velocity) }
            #endif
        }
        if fastChecking { advanceFastCheck(to: hostTime()) }
        if learningZone != nil { updateGuideAdvice(at: hostTime()) }
        advanceGuide(at: hostTime())
        if midiDrained { finishPads() }
        else if liveTake && padStatus != padTake.status { padStatus = padTake.status }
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
                prompt = "Clap over a pad · \(claps.count)/3"
            }
        }
        if let recorder {
            audio.drain { recorder.append(time: $0, pcm: $1, reference: $2, slope: $3) }
            let elapsed = hostTime() - recorder.start
            if recordingPair && elapsed >= recorder.pattern.duration {
                if pairDrained || elapsed >= recorder.pattern.duration + 0.5 {
                    finishRecording(routesDrained: pairDrained)
                } else if prompt != "Finishing…" {
                    promptZone = nil
                    prompt = "Finishing…"
                }
            } else {
                updatePractice(recorder.pattern, elapsed: elapsed)
            }
        } else if let checkPattern {
            updatePractice(checkPattern, elapsed: hostTime() - checkStart)
        }
    }

    private func updatePractice(_ pattern: GuidedPattern, elapsed: Double) {
        if elapsed >= pattern.duration {
            // A stopped input or output must never count as a clean rest.
            if awaitingMic && elapsed < pattern.duration + 0.5 {
                if promptZone != nil { promptZone = nil }
                if prompt != "Checking mic…" { prompt = "Checking mic…" }
                return
            }
            finishTake()
            return
        }
        guard !countingIn, elapsed - lastPrompt > 0.025 else { return }
        lastPrompt = elapsed
        if checking {
            let score = PromptScore(pattern: pattern, responses: responses, elapsed: elapsed)
            if score != progress { progress = score }
        }
        let text: String
        if let slide = pattern.slideStart, elapsed >= slide {
            if promptZone != nil { promptZone = nil }
            text = "Slide gently · \(Int(ceil(pattern.duration - elapsed)))s"
        } else if let start = pattern.restStart, elapsed >= start {
            if promptZone != nil { promptZone = nil }
            let end = pattern.slideStart ?? pattern.duration
            text = "Rest · \(Int(ceil(end - elapsed)))s left"
        } else if let start = pattern.freePlayStart, elapsed >= start {
            if !freePlaying {
                freePlaying = true
                promptZone = nil
                if let pads = recorder?.phrasePads { fastCheck = FastCheck(pads[0], pads[1]) }
            }
            text = "\(recordingPhrases ? "Fast taps" : "Free play") · \(Int(ceil(pattern.duration - elapsed)))s left"
        } else if let i = pattern.index(at: elapsed) {
            let cue = pattern.prompts[i]
            let index = setup.zones.firstIndex { $0.id == cue.zone }
            if promptZone != index { promptZone = index }
            let name = checkName(cue.zone)
            let tap = pattern.slideStart != nil && i < 4 ? "Tap softly" : "Tap"
            let action = cue.time - elapsed < 0.075 ? tap : "Ready"
            let repetition = pattern.repetition(at: i)
            text = "\(action) · \(name) · \(repetition)/\(pattern.repetitions)"
        } else {
            if promptZone != nil { promptZone = nil }
            text = pattern.restStart != nil ? "Get ready to rest" : checking ? "Checking hits…"
                : recordingPhrases ? "Fast taps next" : "Free play next"
        }
        if text != prompt { prompt = text }
    }

    func dismissResult() {
        clearCheck()
        savedLabels = nil
        savedPair = nil
        savedPhrases = nil
        dismissPadResult()
    }
    private func clearCheck() {
        if fastCheck != nil { fastCheck = nil }
        if timingTrial != nil { restoreCameraFocus() }
        checkReview = nil
        checkedAdjustment = nil
        micTrial = nil
        checkEpoch = nil
        surfaceTrial = nil
        micComparison = nil
        timingTrial = nil
        timingOffer = nil
        timingComparison = nil
        if earlierFrames == nil { pairHistory = PairMotionHistory() }
        savedTrial = false
        lastCheck = nil
        if panel == .checkResults { panel = nil }
    }
    private func dismissPadResult() {
        padTake.dismiss()
        padStatus = padTake.status
    }

    func checkName(_ id: String) -> String {
        guard let index = setup.zones.firstIndex(where: { $0.id == id }) else { return id }
        let name = setup.zones[index].name
        if setup.zones.contains(where: { $0.name == name && $0.id != id }) {
            return "\(name) · \(index + 1)"
        }
        return name
    }
    func beginCheck() {
        beginCheck(GuidedPattern(playtest: setup, quick: true))
    }
    func beginPair(_ a: String, _ b: String) {
        guard let first = setup.zones.first(where: { $0.id == a }),
            let second = setup.zones.first(where: { $0.id == b }),
            let pattern = GuidedPattern(pair: first, and: second)
        else { return }
        beginCheck(pattern)
    }
    func beginFastCheck(_ a: String, _ b: String) {
        guard canRecord, setup.zones.contains(where: { $0.id == a }), setup.zones.contains(where: { $0.id == b }),
            let check = FastCheck(a, b)
        else { return }
        dismissResult()
        panel = nil
        tutorial = nil
        fastCheck = check
        configure()
    }
    func repeatFastCheck() {
        if let pads = fastCheck?.pads { beginFastCheck(pads[0], pads[1]) }
    }
    private func advanceFastCheck(to now: Double) {
        fastCheck?.advance(to: now)
        guard !fastChecking else { return }
        if recordingPhrases { finishTake() } else { configure() }
    }
    func endFastCheck() {
        guard fastCheck != nil else { return }
        if recordingPhrases {
            finishTake()
            return
        }
        fastCheck = nil
        configure()
    }
    /// The pair to play faster once a slow check has gone well.
    var fastPair: (String, String)? {
        guard checkedPair, !checkingScrapes, canRecord, let report = checkReview, report.finished, report.score.correct >= 7,
            report.score.extras == 0, report.rows.count == 2, timingTrial == nil, timingOffer == nil, sensitivityCard == nil, surfaceCard == nil
        else { return nil }
        return (report.rows[0].id, report.rows[1].id)
    }
    func beginScrapeCheck(_ a: String, _ b: String) {
        guard let first = setup.zones.first(where: { $0.id == a }),
            let second = setup.zones.first(where: { $0.id == b }),
            let pattern = GuidedPattern(scrapeCheck: first, and: second)
        else { return }
        beginCheck(pattern)
    }
    func repeatCheck() {
        if let lastCheck { beginCheck(lastCheck) }
    }
    func trySensitivity() {
        guard let trial = sensitivityOffer, let lastCheck else { return }
        beginCheck(lastCheck, trial: trial)
    }
    /// Play the same taps again with the trial setting still on trial.
    func repeatSensitivity() {
        if sensitivityTimingReview != nil, let micTrial, let lastCheck { beginCheck(lastCheck, trial: micTrial) }
    }
    func saveSensitivity(confirming shift: MicComparison.ShiftedAttack? = nil) {
        guard let micTrial, shift == nil ? canSaveTrial : sensitivityTimingReview == shift else { return }
        // Both checks used this session's approved motion offset. Committing
        // just the tested threshold must keep the same camera routing.
        let testedOffset = activeFrameOffset
        setup.threshold = micTrial.threshold
        if let testedOffset { earlierFrames = testedOffset }
        savedTrial = true
    }
    /// Only a complete review of the still-active route offers this shortcut.
    func turnOffReviewedAdjustment() {
        guard let adjustmentReview, let adjustmentComparison, adjustmentComparison.candidate == checkReview,
            let lastCheck, PairAdjustment(setup: setup, earlierFrames: activeFrameOffset, pattern: lastCheck) == adjustmentReview
        else { return }
        clearCheck()
        switch adjustmentReview {
        case .earlierMotion: resetPairTiming()
        case .surfaceAudio: setup.useSurfaceAudio = false
        }
    }
    func trySurfaceAudio() {
        guard let surfaceOffer, let lastCheck else { return }
        beginCheck(lastCheck, surface: surfaceOffer)
    }
    func useSurfaceAudio() {
        guard canUseSurfaceAudio else { return }
        clearCheck()
        setup.useSurfaceAudio = true
    }
    // Input time decides membership, even if the output arrives during the
    // final drain or a later stroke arrives in the same poll.
    private func acceptsCheckInput(_ time: Double) -> Bool {
        guard let checkPattern else { return false }
        return time >= checkStart && time < checkStart + checkPattern.duration
    }
    private func observeSurfaceDecision(_ decision: SurfaceDecision) {
        guard acceptsCheckInput(decision.time), surfaceDecisions.count < 9 else { return }
        // The ninth crossing invalidates the comparison. No further details are needed.
        surfaceDecisions.append(decision)
    }
    func tryEarlierMotion() {
        guard currentCheck, let timingOffer, let lastCheck else { return }
        beginCheck(lastCheck, timing: timingOffer)
    }
    func useEarlierMotion() {
        guard canUseEarlierMotion, let timingTrial else { return }
        earlierFrames = timingTrial.framesBack
        clearCheck()
    }
    func resetPairTiming() {
        if checkedPair { checkEpoch = nil }
        if earlierFrames != nil { earlierFrames = nil }
        if timingOffer != nil { timingOffer = nil }
        if guideTimingOffer != nil { guideTimingOffer = nil }
        if timingTrial != nil { timingTrial = nil }
        if timingComparison != nil { timingComparison = nil }
        pairHistory = PairMotionHistory()
        restoreCameraFocus()
    }
    private func restoreCameraFocus() {
        guard let originalFocus else { return }
        self.originalFocus = nil
        lastFocus = originalFocus.scene
        if !isCalibrating && !testingLatency && !testingEcho { audio.focus(originalFocus.scene) }
    }
    private func pairFocus(_ motion: MotionResult, capture: Double, delivery: Double, now: Double? = nil) -> Focus {
        let raw = motion.scene
        let offset = activeFrameOffset
        let reviewing = checking && checkedPair && !checkingScrapes && checkEpoch == epoch && micTrial == nil
            && surfaceTrial == nil && offset == nil
        guard (reviewing || offset != nil) && PairTimingTrial.supports(setup) else { return raw }
        pairHistory.append(capture: capture, delivery: delivery, side: motion.pairSide, reviewing: reviewing)
        guard let offset else { return raw }
        let choice = pairHistory.route(raw, at: now ?? hostTime(), framesBack: offset)
        originalFocus = choice == raw ? nil : (raw, delivery)
        return choice
    }
    #if RENDER_SNAPSHOTS
    var previewHeardThrough: Double?
    func previewPoll(micStarted: Double? = nil) {
        if let micStarted { micWatchdog.start(at: micStarted) }
        poll()
    }
    var previewCheckStart: Double { checkStart }
    var previewNow: Double { hostTime() }
    var previewRecording: SessionRecorder? { recorder }
    func previewMIDIRender(submitFrame: Bool = true, pollEvents: Bool = true) {
        precondition(preview)
        if submitFrame { padTake.cameraSubmitted(at: hostTime()) }
        audio.renderPreview(at: hostTime())
        if pollEvents { poll() }
    }
    var previewPairOptions = false
    func previewRecordedPair(_ play: PlaytestMetadata) {
        precondition(preview && play.pair != nil)
        savedPair = play
        savedLabels = play.score.prompts
        lastTake = URL(fileURLWithPath: "/preview.drumsession")
    }

    func previewDelivery(waiting: Bool, timestamps: Bool = true) {
        precondition(preview)
        resetDelivery()
        precondition(cameraReading == .measuring)
        for index in 0...60 where index != 15 {
            let ready = Double(index) / 30
            delivery.record(capture: timestamps ? ready - 0.038 : nil, ready: ready)
        }
        updateDelivery(at: 2)
        guard case .live(let fps, let age, _) = cameraReading else { preconditionFailure() }
        precondition(fps == 29.5 && (age != nil) == timestamps)
        if waiting {
            updateDelivery(at: 2.16)
            precondition(cameraReading == .waiting)
        }
    }

    /// Drive the same control-queue path with synthetic camera frames only.
    func previewPairFocus(_ motion: MotionResult, at time: Double) -> Focus {
        let arrival = checkStart + time
        let choice = pairFocus(motion, capture: arrival - 0.02, delivery: arrival, now: arrival)
        lastFocus = choice
        return choice
    }
    var previewCameraFocus: Focus? { lastFocus }

    func previewPrompt(at elapsed: Double) {
        precondition(preview && checking)
        updatePractice(checkPattern!, elapsed: elapsed)
    }

    func previewMicComparison(usual: [Double], trial: [Double]) {
        precondition(preview && awaitingMic && (micTrial != nil || checkingScrapes || checkedAdjustment != nil))
        stopMicComparison()
        micComparison = MicComparison(pattern: checkPattern!, usual: usual, trial: trial)
    }

    func previewSurfaceComparison(camera: [Hit], assisted: [Hit]) -> [Hit] {
        precondition(preview && awaitingMic && comparingSurface)
        stopMicComparison()
        let end = checkStart + checkPattern!.duration
        precondition(acceptsCheckInput(checkStart) && acceptsCheckInput(end.nextDown))
        precondition(!acceptsCheckInput(checkStart.nextDown) && !acceptsCheckInput(end))
        let zones = setup.zones.map(\.id)
        let played = zip(camera, assisted).map { original, note in
            let time = checkStart + note.time
            observeSurfaceDecision(SurfaceDecision(
                time: time, camera: [zones.firstIndex(of: original.zone)!],
                assisted: [zones.firstIndex(of: note.zone)!]))
            return Hit(time - checkStart, note.zone, note.velocity)
        }
        let times = played.map(\.time)
        micComparison = MicComparison(pattern: checkPattern!, usual: times, trial: times)
        return played
    }

    func previewGuideAdvance(after seconds: Double) {
        precondition(preview)
        advanceGuide(at: hostTime() + seconds)
    }
    func previewUpcoming(_ pad: Int?) {
        precondition(preview)
        upcomingPad = pad
    }
    var previewListening: Bool { audio.listening }
    func previewEcho(_ echo: (delay: Double, gain: Float)?) {
        precondition(preview)
        testingEcho = true
        finishEcho(echo)
    }
    func previewReturning(to pattern: GuidedPattern?) {
        precondition(preview)
        afterLearning = pattern
    }
    func previewGuideAdvice(_ advice: GuideHelp.Advice?) {
        precondition(preview)
        guideAdvice = advice
    }
    func previewGuideSilence(_ seconds: Double) {
        precondition(preview && learningZone != nil)
        if guideHelp == nil { guideHelp = GuideHelp(at: hostTime()) }
        updateGuideAdvice(at: hostTime() + seconds)
    }
    func previewPhraseEnd(at time: Double) {
        precondition(preview && fastChecking)
        advanceFastCheck(to: time)
    }
    func previewRecording(at elapsed: Double) {
        precondition(preview && recorder != nil)
        lastPrompt = -1
        updatePractice(recorder!.pattern, elapsed: elapsed)
    }
    func previewRecordedPhrases(_ play: PlaytestMetadata) {
        precondition(preview && play.phrases != nil)
        savedPhrases = play
        savedLabels = play.score.prompts
        lastTake = URL(fileURLWithPath: "/preview.drumsession")
    }

    /// Play pad indices from the check's pair, or -1 for another pad.
    func previewFastNotes(_ notes: [Int], gap: Double, from start: Double, ending: Bool = true) {
        precondition(preview && fastChecking)
        for (i, pad) in notes.enumerated() {
            fastCheck?.observe(pad < 0 ? "other" : fastCheck!.pads[pad], at: start + Double(i) * gap)
        }
        if ending { fastCheck?.advance(to: start + Double(notes.count) * gap + FastCheck.quiet) }
    }

    func previewTimingOffer(_ offer: PairTimingTrial?) {
        precondition(preview)
        guideTimingOffer = offer
    }

    func previewGuideTap(at time: Double, signature: SurfaceSignature) {
        precondition(preview && learningZone != nil)
        learn(time, signature)
    }

    func previewGuideCoverage(_ count: Int, kept: Bool = false) {
        precondition(preview && (0...guideTaps).contains(count))
        guideMotionTaps = count
        keptPreviousGuide = kept
    }
    func previewGuideFrame(_ frame: GrayFrame, tap: SurfaceSignature? = nil) {
        precondition(preview && learningZone != nil)
        let (_, motion, _) = analyzer.analyze(frame, arrival: frame.time)
        guideTiming?.append(capture: frame.time, delivery: frame.time, side: motion.pairSide)
        if let tap { learn(frame.time, tap) }
    }
    #endif
    func relearn(_ id: String) {
        guard canLearn, let lastCheck,
            let index = guideZones.first(where: { setup.zones[$0].id == id })
        else { return }
        selected = index
        dismissResult()
        learnSurface()
        if learningZone == index { afterLearning = lastCheck }
    }
    private func beginCheck(_ pattern: GuidedPattern, trial: SensitivityTrial? = nil,
                            timing: PairTimingTrial? = nil, surface: SurfaceTrial? = nil) {
        guard canRecord, pattern.slideStart == nil || supportsScrapeCheck else { return }
        dismissResult()
        panel = nil
        tutorial = nil
        responses.removeAll()
        ordinaryResponses.removeAll()
        dropsAtStart = audio.dropped
        micResponsesOnly = true
        checkEpoch = epoch
        micTrial = trial
        timingTrial = timing
        surfaceTrial = surface
        if surface != nil { resetRouteMeasurements() }
        checking = true
        checkPattern = pattern
        if trial == nil, timing == nil, surface == nil, !cameraFallback,
            let active = PairAdjustment(setup: setup, earlierFrames: activeFrameOffset, pattern: pattern),
            active != .surfaceAudio || audio.supportsSurfaceAudio
        {
            checkedAdjustment = active
        }
        lastPrompt = -1
        configure()
        // Arm before the first sample of the comparison. The two mic
        // streams and the displayed prompts use the same host clock.
        let checkInput = trial != nil || surface != nil || pattern.slideStart != nil || checkedAdjustment != nil
        checkStart = hostTime() + (checkInput ? 0.1 : 0)
        if checkInput {
            let started: Bool
            if checkEpoch != epoch { started = false }
            else if let trial {
                started = audio.beginMicComparison(trial, setup: setup, pattern: pattern, start: checkStart)
            } else if checkedAdjustment != nil {
                started = audio.beginPairReview(setup: setup, earlierFrames: activeFrameOffset, pattern: pattern, start: checkStart)
            } else if pattern.slideStart != nil {
                started = audio.beginScrapeCheck(setup: setup, pattern: pattern, start: checkStart)
            } else {
                started = audio.beginSurfaceComparison(setup: setup, pattern: pattern, start: checkStart)
            }
            guard started else {
                finishCheck(responses: [], elapsed: 0)
                message = "Couldn’t start the mic comparison. Check your audio input and try again."
                return
            }
            awaitingMic = true
        }
        updatePractice(pattern, elapsed: 0)
    }
    func reviewCheck(_ pattern: GuidedPattern, responses: [Hit], elapsed: Double) {
        let result = CheckReview(pattern: pattern, responses: responses, elapsed: elapsed)
        if result.score.prompts > 0 {
            lastCheck = pattern
            checkReview = result
            if checking, micResponsesOnly, checkEpoch == epoch, earlierFrames == nil,
                timingTrial == nil, micTrial == nil, surfaceTrial == nil
            {
                timingOffer = PairTimingTrial(setup: setup, pattern: pattern, responses: responses,
                                              elapsed: elapsed, start: checkStart, history: pairHistory)
            }
        } else if let timingTrial {
            // Stopping before the first tap returns to the failed check behind
            // this offer. An offer from the learning guide has none.
            if let baseline = timingTrial.baseline {
                lastCheck = pattern
                checkReview = baseline
                timingOffer = timingTrial
            }
            self.timingTrial = nil
        } else if let surfaceTrial {
            lastCheck = pattern
            checkReview = surfaceTrial.baseline
            self.surfaceTrial = nil
        } else if let micTrial {
            // Stopping before the first prompt preserves the original result.
            lastCheck = pattern
            checkReview = micTrial.baseline
            self.micTrial = nil
        }
    }

    func reanchor() {
        guard !recordingPads else { return }
        resetPairTiming()
        setup.zones = setup.zones.settled(at: anchored)
        generation = analyzer.reset(setup)
    }
    func startSurfaceGuide() {
        let queue = padsToLearn
        guard canLearn, let first = queue.first else { return }
        selected = first
        let coached = tutorial == .learn || tutorial == .ready
        learnSurface()
        guard learningZone == first else { return }
        guideQueue = queue
        self.coached = coached
    }
    var guidePair: (target: String, partner: String)? {
        guard let i = reviewZone, !returningToCheck, !keptPreviousGuide, guideZones.contains(i),
            live, videoReady, audio.hasInput || preview, !sensor, !editing, !cameraFallback,
            setup.trigger == .fused, !guiding, !checking
        else { return nil }
        let target = setup.zones[i].id
        if let warning = guideWarning {
            guard warning.target == target,
                guideZones.contains(where: { $0 != i && setup.zones[$0].id == warning.rival })
            else { return nil }
            return (target, warning.rival)
        }
        guard let partner = setup.learnedPartner(for: target) else { return nil }
        return (target, partner)
    }
    func checkGuidePair() {
        guard let pair = guidePair else { return }
        cancelCalibration()
        beginPair(pair.target, pair.partner)
    }
    func tryGuideTiming() {
        guard let pair = guidePair, let offer = guideTimingOffer,
            let first = setup.zones.first(where: { $0.id == pair.target }),
            let second = setup.zones.first(where: { $0.id == pair.partner }),
            let pattern = GuidedPattern(pair: first, and: second)
        else { return }
        cancelCalibration()
        beginCheck(pattern, timing: offer)
    }
    func continueGuide(retry: Bool = false) {
        guard let current = learningZone ?? reviewZone else { return }
        if let afterLearning {
            let reviewed = reviewZone != nil
            cancelCalibration()
            if retry {
                selected = current
                learnSurface()
                if learningZone == current { self.afterLearning = afterLearning }
            } else if reviewed {
                beginCheck(afterLearning)
            }
            return
        }
        let next = retry ? current : guideRun.first { $0 > current }
        let coached = coached, queue = guideQueue
        cancelCalibration()
        guard let next else {
            if coached { tutorial = .ready }
            return
        }
        selected = next
        learnSurface()
        guideQueue = queue
        self.coached = coached
    }
    func learnSurface() {
        guard canLearn, setup.zones.indices.contains(selected), !zone.cameraOnly,
            audio.supportsSurfaceAudio
        else { return }
        endLearning()
        tutorial = nil
        learningZone = selected
        if guideTiming?.describes(setup) != true { guideTiming = GuideTiming(setup: setup) }
        guideTiming?.begin(selected)
        guideHelp = GuideHelp(at: hostTime())
        analyzer.collect(selected)
        prompt = ""
        configure()
        panel = nil
    }
    private func endLearning() {
        learningZone = nil
        reviewZone = nil
        guideWarning = nil
        guideTimingOffer = nil
        guideTaps = 0
        guideMotionTaps = 0
        keptPreviousGuide = false
        guideHelp = nil
        if guideAdvice != nil { guideAdvice = nil }
        if upcomingPad != nil { upcomingPad = nil }
        analyzer.collect(nil)
        surfaceGuide = SurfaceGuide()
    }
    private func updateGuideAdvice(at now: Double) {
        let advice = guideHelp?.advice(at: now, threshold: setup.threshold)
        if advice != guideAdvice { guideAdvice = advice }
    }
    /// Keep the taps already learned and listen for quieter ones on every pad.
    func hearSofterTaps() {
        guard learningZone != nil, guideAdvice == .softer, let threshold = GuideHelp.softer(than: setup.threshold)
        else { return }
        guideTiming?.adopt(threshold: threshold)
        guideHelp?.raise(at: hostTime())
        setup.threshold = threshold
        updateGuideAdvice(at: hostTime())
    }
    private func learn(_ time: Double, _ signature: SurfaceSignature) {
        guard let i = learningZone, setup.zones.indices.contains(i) else { return }
        let accepted = surfaceGuide.count
        surfaceGuide.observe(time: time, signature: signature, camera: analyzer, deadline: time + setup.lookAhead)
        if surfaceGuide.count > accepted {
            guideTiming?.tap(at: time)
            guideHelp?.tap(at: hostTime())
            updateGuideAdvice(at: hostTime())
        }
        let usable = surfaceGuide.motionCount
        if !surfaceGuide.complete {
            guideTaps = surfaceGuide.count
            guideMotionTaps = usable
            return
        }
        var learned = setup.zones[i]
        let updated = surfaceGuide.relearn(&learned)
        let review = updated ? surfaceGuide.review(in: setup, index: i) : nil
        if updated { guideTiming?.finish(surfaceGuide) }
        endLearning()
        prompt = ""
        reviewZone = i
        guideTaps = 6
        guideMotionTaps = usable
        keptPreviousGuide = !updated
        guard updated else { return }
        // A skipped or cancelled guide keeps the previous result. Once a
        // new profile is saved its predecessor's score no longer applies.
        clearCheck()
        setup.zones[i] = learned
        guideTimingOffer = guideTiming.flatMap { PairTimingTrial(setup: setup, guide: $0) }
        if let review {
            if let rival = review.conflict, let votes = review.wrong[rival] {
                guideWarning = GuideWarning(target: review.target, rival: rival, finding: .conflict(votes), reviewed: review.total)
            } else if let partner = review.weakPair(in: setup) {
                guideWarning = GuideWarning(target: review.target, rival: partner, finding: .weak(review.correct), reviewed: review.total)
            }
        }
        // Stop for anything the player should read or decide.
        if guideQueue != nil, afterLearning == nil, guideWarning == nil, guideTimingOffer == nil, guideTip(for: i) == nil {
            upcomingPad = guideRun.first { $0 > i }
            movesOnAt = hostTime() + Self.guidePause
        }
    }
    func guideTip(for i: Int) -> String? { setup.guidance(for: i, sound: setup.useSurfaceAudio == true).first }
    private func advanceGuide(at now: Double) {
        guard upcomingPad != nil else { return }
        // Wait while Settings or another sheet covers the guide.
        if panel != nil { movesOnAt = max(movesOnAt, now + Self.guidePause) }
        else if now >= movesOnAt { continueGuide() }
    }
    func forgetSurface() {
        var edited = setup
        edited.zones[selected].forgetGuide()
        clearCheck()
        if edited.learnedSurfaces < 2 { edited.useSurfaceAudio = nil }
        setup = edited
    }
    func calibratePad() {
        guard canRecord, setup.zones.indices.contains(selected) else { return }
        padIndex = selected
        calibration = PadCalibration()
        padPrompt(selected)
        configure()
        panel = nil
    }
    private func padPrompt(_ i: Int) {
        prompt =
            setup.zones[i].name + (calibration.peaks.count < 2 ? " · Soft " : " · Firm ")
            + String(calibration.peaks.count % 2 + 1) + "/2"
    }
    func cancelCalibration() {
        afterLearning = nil
        coached = false
        guideQueue = nil
        endLearning()
        padIndex = nil
        calibrating = false
        onset = nil
        prompt = ""
        configure()
    }
    func calibrate() {
        guard canRecord else { return }
        claps = ClapCalibration()
        onset = nil
        lastClap = -1
        calibrating.toggle()
        prompt = calibrating ? "Clap over a pad · 0/3" : ""
        configure()
        panel = nil
    }
    func testLatency() {
        guard canRecord, !testingLatency, !testingEcho else { return }
        resetPairTiming()
        testingLatency = true
        audio.captureSurfaces(false)
        updateClick()
        let token = epoch
        latency = nil
        bufferInterval = nil
        acousticPeak = nil
        probeCalibration = nil
        var test = Setup.desk
        test.trigger = .camera
        test.lookAhead = setup.lookAhead
        test.zones[0].calibration = Calibration(soft: 0.001, hard: 0.025)
        var mix = Mix(.snare)
        mix.level = 0.18
        test.sounds[0].channels[test.zones[0].id] = mix
        audio.configure(test)
        audio.probe()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { [weak self] in
            guard let self, self.epoch == token, self.testingLatency else { return }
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
                if self?.epoch == token { self?.finishLatencyTest() }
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
        guard canRecord else { return }
        let token = epoch
        testingEcho = true
        noEcho = false
        configure()
        acousticPeak = nil
        speakerChecked = false
        playEchoClick(ClickReturn(inputRate: audio.rate, outputRate: audio.outputRate), token: token)
    }
    /// Click until enough returns agree. A quiet room needs three.
    private func playEchoClick(_ check: ClickReturn, token: UUID) {
        audio.probe()
        hearEchoClick(check, token: token, until: hostTime() + 0.8)
    }
    private func hearEchoClick(_ check: ClickReturn, token: UUID, until deadline: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
            guard let self, self.epoch == token, self.testingEcho else { return }
            guard let heard = self.audio.heardAfterProbe() else {
                if hostTime() < deadline { self.hearEchoClick(check, token: token, until: deadline) }
                else { self.finishEcho(nil) }
                return
            }
            var check = check
            check.add(heard.samples, offset: heard.offset)
            if check.finished { self.finishEcho(check.result) } else { self.playEchoClick(check, token: token) }
        }
    }
    private func finishEcho(_ echo: (delay: Double, gain: Float)?) {
        testingEcho = false
        noEcho = false
        configure()
        if let echo {
            acousticPeak = echo.delay
            setup.bleedDelay = echo.delay
            setup.bleedGain = min(2, max(0.02, echo.gain * 1.55))
            speakerChecked = true
            if tutorial == .speaker { tutorial = .learn }
        } else {
            noEcho = tutorial == .speaker
            // The setup card says so too, but Settings covers it.
            guard tutorial != .speaker || panel != nil else { return }
            message = "No click heard. That's fine with headphones. With a speaker, turn it up and try again."
        }
    }
    func beginTake() {
        beginRecording(pair: nil)
    }

    func recordPair(_ first: String, _ second: String) {
        guard first != second, setup.zones.contains(where: { $0.id == first }),
            setup.zones.contains(where: { $0.id == second }) else { return }
        beginRecording(pair: .pair(first: first, second: second))
    }

    /// Six guide taps per pad, then the fast phrases with their pads labelled.
    func recordPhrases(_ first: String, _ second: String) {
        guard first != second, setup.zones.contains(where: { $0.id == first }),
            setup.zones.contains(where: { $0.id == second }) else { return }
        beginRecording(pair: .phrases(first: first, second: second))
    }

    private func beginRecording(pair: SessionRecorder.Exercise?) {
        guard canRecord else { return }
        // Session recordings must reproduce with the saved setup.
        resetPairTiming()
        dismissResult()
        tutorial = nil
        panel = nil
        guiding = true
        if let pair {
            recordTake(pair: pair)
            configure()
            return
        }
        configure()
        if preferences.countIn {
            countingIn = true
            audio.countIn(4, continuous: metronome)
            updateClick()
        } else {
            recordTake()
        }
    }
    private func recordTake(pair: SessionRecorder.Exercise? = nil) {
        prompt = ""
        do {
            let stamp = Date().ISO8601Format().replacingOccurrences(of: ":", with: "-")
            let prefix = switch pair {
            case .pair: "Pair"
            case .phrases: "Fast"
            default: "Playtest"
            }
            let name = "\(prefix)-\(stamp)-\(UUID().uuidString.prefix(6)).drumsession"
            let url = padDirectory.appending(path: name, directoryHint: .isDirectory)
            recorder = try SessionRecorder(
                at: url, setup: setup, rate: audio.rate, start: hostTime(), quantum: audio.inputFrames,
                exercise: pair ?? .playtest(tempo: preferences.countIn ? preferences.bpm : nil))
            dropsAtStart = audio.dropped
            audio.record(true)
            guiding = true
            lastPrompt = -1
            if let recorder, pair != nil { updatePractice(recorder.pattern, elapsed: 0) }
        } catch { endFailedRecording(error) }
    }
    private func endFailedRecording(_ error: Error) {
        defer { configure() }
        if countingIn {
            audio.countIn(0)
            countingIn = false
            updateClick()
        }
        audio.record(false)
        recorder = nil
        fastCheck = nil
        guiding = false
        promptZone = nil
        freePlaying = false
        prompt = ""
        message = error.localizedDescription
    }
    func finishCheck(responses: [Hit], elapsed: Double, ordinary: [Hit] = []) {
        guard let pattern = checkPattern else { return }
        let wasTimingTrial = timingTrial != nil
        if surfaceTrial != nil { resetRouteMeasurements() }
        if awaitingMic || elapsed < pattern.duration {
            micComparison = nil
        }
        stopMicComparison()
        let verifyWindow = pattern.slideStart != nil || checkedAdjustment != nil
        if verifyWindow && elapsed >= pattern.duration
            && (micComparison == nil || (micTrial == nil && micComparison?.usual != micComparison?.trial))
        {
            checkEpoch = nil
            message = "The mic didn’t cover the full check. Check again to retry."
        }
        // Half a second covers a slow wireless mic.
        let unheard = heardThrough.map { $0 < checkStart + min(elapsed, pattern.duration) - 0.5 } ?? false
        if unheard {
            checkEpoch = nil
            message = "The mic didn’t cover the full check. Check again to retry."
        }
        if audio.dropped != dropsAtStart {
            checkEpoch = nil
            message = "Some audio events were lost. Repeat the check before changing your settings."
        }
        if unheard {
            clearCheck()
        } else if verifyWindow, let rest = pattern.restStart, elapsed >= rest,
            micComparison == nil || checkEpoch != epoch
        {
            // Wall time alone cannot verify a quiet rest or slide. An
            // interrupted take must not leave clean zeroes in Details.
            clearCheck()
        } else {
            reviewCheck(pattern, responses: responses, elapsed: elapsed)
        }
        if let checkedAdjustment, micResponsesOnly, checkEpoch == epoch {
            adjustmentComparison = checkedAdjustment.compare(
                setup: setup, pattern: pattern, played: responses, elapsed: elapsed, start: checkStart,
                ordinary: ordinary, decisions: surfaceDecisions, input: micComparison)
        }
        if timingTrial != nil, micResponsesOnly, checkEpoch == epoch {
            timingComparison = PairTimingComparison(
                pattern: pattern, played: responses, uncorrected: ordinary, elapsed: elapsed)
        }
        if let surfaceTrial, micResponsesOnly, checkEpoch == epoch {
            surfaceComparison = surfaceTrial.compare(
                pattern: pattern, played: responses, elapsed: elapsed, start: checkStart,
                decisions: surfaceDecisions, input: micComparison)
        }
        surfaceDecisions.removeAll()
        checking = false
        if wasTimingTrial { restoreCameraFocus() }
        if earlierFrames == nil { pairHistory = PairMotionHistory() }
        checkPattern = nil
        progress = nil
        self.responses.removeAll()
        ordinaryResponses.removeAll()
        promptZone = nil
        prompt = ""
        configure()
        if (checkingScrapes || checkedAdjustment != nil || micTrial != nil || timingOffer != nil
            || timingTrial != nil || surfaceCard != nil)
            && currentCheck
            && checkReview?.finished == true { panel = .checkResults }
    }
    func finishTake() {
        if checkPattern != nil {
            finishCheck(responses: responses, elapsed: hostTime() - checkStart, ordinary: ordinaryResponses)
            return
        }
        finishRecording(routesDrained: false)
    }
    private func finishRecording(routesDrained: Bool) {
        defer { configure() }
        promptZone = nil
        prompt = ""
        freePlaying = false
        if countingIn {
            audio.countIn(0)
            countingIn = false
            updateClick()
            guiding = false
            prompt = ""
        }
        guard let take = recorder else { return }
        audio.record(false)
        audio.drain { take.append(time: $0, pcm: $1, reference: $2, slope: $3) }
        guiding = false
        prompt = ""
        recorder = nil
        do {
            let missed = max(0, audio.dropped - dropsAtStart)
            let session = try take.finish(missedQueueWrites: missed, routesDrained: routesDrained, fast: fastCheck)
            fastCheck = nil
            savedPhrases = session.playtest?.phrases == nil ? nil : session.playtest
            savedPair = session.playtest?.pair == nil ? nil : session.playtest
            lastTake = take.url
            savedLabels = session.labels.count
            #if RENDER_SNAPSHOTS
            if preview { return }
            #endif
            exportingMovie = true
            let folder = take.url
            Task { @MainActor [weak self] in
                do {
                    try await ReviewMovie.export(in: folder)
                } catch {
                    if self?.lastTake == folder && self?.savedLabels != nil {
                        self?.message = "The raw camera, mic and event files were saved. Could not make Review.mov. " + error.localizedDescription
                    }
                }
                if self?.lastTake == folder { self?.exportingMovie = false }
            }
            if missed > 0 {
                message = "Saved a partial take. The audio queue dropped \(missed) writes."
            }
        } catch { endFailedRecording(error) }
    }
    func pair() {
        guard !recordingPads, !looping else { return }
        if sensor {
            network.stop()
            sensor = false
            linkStatus = ""
            pairingCode = ""
            configure()
            return
        }
        #if os(macOS)
        if live { stopLive() }
        do { try beginAudio(input: false) } catch {
            message = error.localizedDescription
            return
        }
        pairingCode = SensorLink.invitation()
        network.host(code: pairingCode)
        #else
        guard SensorLink.valid(pairingCode) else { return }
        network.connect(code: pairingCode)
        if !live { toggleLive() }
        #endif
        resetPairTiming()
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
        copy.dropUnusedSamples()
        selected = 0
        setup = copy
        panel = nil
    }
    /// A template, copy or import gets its own name and becomes the setup in use.
    func add(_ layout: Setup) {
        var new = layout
        new.id = UUID()
        new.name = SetupLibrary.freeName(layout.name, in: library.map(\.name))
        choose(new)
    }
    func rename(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if setup.id == id {
            setup.name = name
        } else if let i = library.firstIndex(where: { $0.id == id }) {
            library[i].name = name
            saveSoon()
        }
    }
    func delete(_ id: UUID) {
        guard let next = SetupLibrary.next(without: id, in: library) else { return }
        if setup.id == id {
            choose(next)
            // It couldn't load, so the player is still using this one.
            guard setup.id != id else { return }
        }
        library.removeAll { $0.id == id }
        saveSoon()
    }
    func choose(_ layout: Setup) {
        var new = layout
        new.adoptSpeaker(from: setup)
        resetPairTiming()
        dismissResult()
        do {
            try new.validate()
            try audio.load(new)
            let apply = {
                self.lastFocus = nil
                self.selected = 0
                self.vertices = []
                self.drawing = false
                self.history = []
                self.setup = new
            }
            if live && setup.trigger != new.trigger { restart(applying: apply) } else { apply() }
        } catch { message = error.localizedDescription }
    }
    func importSample(_ bytes: Data) throws {
        var copy = setup
        var mix = setup.sound.mix(for: zone)
        let key = UUID().uuidString
        copy.samples[key] = bytes
        mix.sample = key
        copy.sounds[copy.activeSound].channels[zone.id] = mix
        copy.dropUnusedSamples()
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
        guard !preview else { return }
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
