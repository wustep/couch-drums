import Foundation

/// All media and events use seconds from one monotonic host-clock origin.
public struct Session: Codable {
    public var setup: Setup
    public var rate: Double
    public var width = 0, height = 0
    public var frameTimes: [Double] = []
    public var frameArrivals: [Double]?
    public var quantum: Int?
    /// Raw monitor samples can supply the first difference directly.
    /// Guided takes store the two envelopes separately.
    public var speakerIsPCM: Bool?
    public var labels: [Hit] = []
    public var output: [Hit] = []
    public var prompts: [Hit] = []
    public var source = "guided"
    public var playtest: PlaytestMetadata?
    public init(setup: Setup, rate: Double) {
        self.setup = setup
        self.rate = rate
    }
    public func save(at url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try encoder.encode(self).write(to: url.appendingPathComponent("session.json"), options: .atomic)
    }
    public static func read(_ url: URL) throws -> Session {
        let session = try JSONDecoder().decode(
            Self.self, from: Data(contentsOf: url.appendingPathComponent("session.json")))
        try session.setup.validate()
        guard session.rate > 0, session.rate <= 384000, (1...4096).contains(session.width),
            (1...4096).contains(session.height), session.frameTimes == session.frameTimes.sorted()
        else { throw CocoaError(.fileReadCorruptFile) }
        if let info = session.playtest {
            guard info.duration.isFinite, info.duration >= 0,
                info.freePlayStart.map({ $0 > 0 && $0 <= info.duration && $0 * session.rate < Double(Int.max) })
                    ?? true
            else { throw CocoaError(.fileReadCorruptFile) }
            for phrase in info.phrases ?? [] {
                let times = phrase.notes.map(\.time)
                guard phrase.notes.count == phrase.played.count, times == times.sorted(),
                    times.allSatisfy({ $0 >= 0 && $0 <= info.duration }),
                    phrase.notes.allSatisfy({ note in session.setup.zones.contains { $0.id == note.zone } })
                else { throw CocoaError(.fileReadCorruptFile) }
            }
        }
        for attempt in session.playtest?.attempts ?? [] {
            guard attempt.start >= 0, attempt.end >= attempt.start, attempt.heard >= 0,
                attempt.pads.allSatisfy({ id in session.setup.zones.contains { $0.id == id } })
            else { throw CocoaError(.fileReadCorruptFile) }
        }
        if let arrivals = session.frameArrivals {
            guard arrivals.count == session.frameTimes.count, arrivals == arrivals.sorted(),
                zip(session.frameTimes, arrivals).allSatisfy({ $1 >= $0 })
            else { throw CocoaError(.fileReadCorruptFile) }
        }
        return session
    }
}

public struct GuidedPattern {
    public let prompts: [Hit]
    public let freePlayStart: Double?
    public let repetitions: Int
    public private(set) var restStart: Double?
    public private(set) var slideStart: Double?
    public var duration: Double {
        if let slideStart { return slideStart + 3 }
        if let restStart { return restStart + 2 }
        return freePlayStart.map { $0 + 30 } ?? ((prompts.last?.time ?? 0) + 0.8)
    }
    let radius: Double

    /// First alternate the two pads, then repeat each one. Each half has
    /// two cues per pad. The first selected pad always gets the first cue.
    public init?(pair first: Zone, and second: Zone) {
        self.init(first, second, order: [0, 1, 0, 1, 0, 0, 1, 1])
    }

    /// Keep the pair cadence and the entire quiet rest. Sliding gets its
    /// own unprompted interval so it cannot change the tap score.
    public init?(scrapeCheck first: Zone, and second: Zone) {
        self.init(pair: first, and: second)
        slideStart = duration
    }

    /// The six-tap guide on two pads, then free play for the fast phrases.
    public init?(phrases first: Zone, and second: Zone, in setup: Setup) {
        guard first.id != second.id else { return nil }
        var pair = setup
        pair.zones = [first, second]
        self.init(playtest: pair, quick: false)
    }

    /// Preserve the original uniformly alternating exercise for comparison.
    public init?(alternating first: Zone, and second: Zone) {
        self.init(first, second, order: [0, 1, 0, 1, 0, 1, 0, 1])
    }

    private init?(_ first: Zone, _ second: Zone, order: [Int]) {
        guard first.id != second.id else { return nil }
        repetitions = 4
        radius = 0.3
        freePlayStart = nil
        let spacing = 0.8
        prompts = order.enumerated().map { index, side in
            Hit(1.5 + Double(index) * spacing, side == 0 ? first.id : second.id, 0)
        }
        restStart = prompts.last.map { $0.time + spacing }
    }

    /// One-based cue number for this physical pad, including consecutive taps.
    public func repetition(at index: Int) -> Int {
        let id = prompts[index].zone
        return prompts[...index].count { $0.zone == id }
    }

    /// Every physical zone gets the same number of prompts, even when two
    /// zones share a drum sound. Leave extra time when changing targets.
    public init(playtest setup: Setup, quick: Bool, tempo: Int? = nil) {
        let zones = setup.zones.sorted {
            ($0.center.x, $0.center.y) < ($1.center.x, $1.center.y)
        }
        repetitions = quick ? 2 : 6
        let spacing = tempo.map { 60 / Double(max(30, min(300, $0))) } ?? (quick ? 0.95 : 0.8)
        let lead = tempo == nil ? 1.5 : spacing
        radius = min(0.34, spacing * 0.43)
        var steps = [Hit]()
        for (i, zone) in zones.enumerated() {
            for _ in 0..<repetitions {
                let change = tempo == nil ? Double(i) * 0.45 : 0
                steps.append(Hit(lead + Double(steps.count) * spacing + change, zone.id, 0))
            }
        }
        prompts = steps
        freePlayStart = quick ? nil : (steps.last?.time ?? 0) + 0.8
    }

    // Preserve the legacy 24-hit fixture for earlier CLI checks.
    public init(_ setup: Setup, tempo: Int? = nil) {
        freePlayStart = nil
        repetitions = 8
        let spacing = tempo.map { 60 / Double(max(30, min(300, $0))) } ?? 0.7
        let lead = tempo == nil ? 1.5 : spacing
        radius = min(0.27, spacing * 0.43)
        let zones = [Instrument.snare, .hiHat, .rightKick].compactMap { instrument in
            setup.zones.first { $0.instrument == instrument }
        }
        var steps: [Hit] = []
        for zone in zones.isEmpty ? setup.zones : zones {
            for _ in 0..<8 { steps.append(Hit(lead + Double(steps.count) * spacing, zone.id, 0)) }
        }
        prompts = steps
    }
    public func index(at elapsed: Double) -> Int? {
        prompts.firstIndex { $0.time + radius + 0.01 >= elapsed }
    }

    /// Weak labels. Use the strongest independent 4 ms attack near a prompt,
    /// never copy predictions into the reference. Leave silent prompts empty.
    public func labels(mic: [Float], rate: Double) -> [Hit] {
        let block = max(1, Int(0.004 * rate))
        return prompts.compactMap { step in
            let start = max(0, Int((step.time - radius) * rate))
            let end = min(mic.count, Int((step.time + radius) * rate))
            guard start + block < end else { return nil }
            var peak: Float = 0
            var score: Float = 0
            var last: Float = 0
            var best = start
            for i in stride(from: start, to: end - block, by: block) {
                var current: Float = 0
                for j in i..<(i + block) { current = max(current, abs(mic[j])) }
                if current - last > score {
                    best = i
                    peak = current
                    score = current - last
                }
                last = current
            }
            guard score > 0.006 else { return nil }
            return Hit(Double(best) / rate, step.zone, max(1, Calibration().velocity(peak)))
        }
    }
}

/// Short takes use an in-memory PCM timeline and an append-only luma file.
/// Caller serializes access on a non-real-time queue.
public final class SessionRecorder {
    public let url: URL
    public let pattern: GuidedPattern
    public let start: Double
    private var session: Session
    private var mic: [Float] = [], speaker: [Float] = [], slopes: [Float] = []
    private let frames: FileHandle
    private let draft: Draft
    /// Set for a take that ends with the fast phrases, in playing order.
    public private(set) var phrasePads: [String]?
    private var events = [RecordedStrike]()

    /// A take can fail or be stopped before the first frame. Keep unfinished media
    /// out of Documents and publish the whole directory in a single move.
    private final class Draft {
        let root: URL
        var folder: URL { root.appending(path: "take", directoryHint: .isDirectory) }

        init(destination: URL) throws {
            let files = FileManager.default
            guard !files.fileExists(atPath: destination.path) else { throw CocoaError(.fileWriteFileExists) }
            let parent = destination.deletingLastPathComponent()
            try files.createDirectory(at: parent, withIntermediateDirectories: true)
            root = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: parent, create: true)
        }

        deinit { try? FileManager.default.removeItem(at: root) }
    }

    public enum Exercise {
        case guided(tempo: Int?)
        case playtest(tempo: Int?)
        case pair(first: String, second: String)
        case phrases(first: String, second: String)
    }

    private struct InvalidPair: LocalizedError {
        var errorDescription: String? { "Choose two different pads from the current setup." }
    }

    private struct NothingCaptured: LocalizedError {
        let camera: Bool
        var errorDescription: String? {
            "No \(camera ? "sound" : "camera picture") was captured, so nothing was saved. Try recording again."
        }
    }

    private var interruptedInput = false
    private var lastBlockStart = -Double.infinity

    public convenience init(
        at url: URL, setup: Setup, rate: Double, start: Double, quantum: Int = 64, tempo: Int? = nil,
        playtest: Bool = false
    ) throws {
        try self.init(at: url, setup: setup, rate: rate, start: start, quantum: quantum,
                      exercise: playtest ? .playtest(tempo: tempo) : .guided(tempo: tempo))
    }

    public init(at url: URL, setup: Setup, rate: Double, start: Double, quantum: Int = 64,
                exercise: Exercise) throws {
        self.url = url
        self.start = start
        session = Session(setup: setup, rate: rate)
        session.quantum = max(1, min(64, quantum))
        session.frameArrivals = []
        switch exercise {
        case .guided(let tempo):
            pattern = GuidedPattern(setup, tempo: tempo)
        case .playtest(let tempo):
            pattern = GuidedPattern(playtest: setup, quick: false, tempo: tempo)
            session.source = "playtest"
        case .pair(let a, let b):
            guard let first = setup.zones.first(where: { $0.id == a }),
                  let second = setup.zones.first(where: { $0.id == b }),
                  let plan = GuidedPattern(pair: first, and: second) else {
                throw InvalidPair()
            }
            session.source = "pair"
            pattern = plan
        case .phrases(let a, let b):
            guard let first = setup.zones.first(where: { $0.id == a }),
                  let second = setup.zones.first(where: { $0.id == b }),
                  let plan = GuidedPattern(phrases: first, and: second, in: setup) else {
                throw InvalidPair()
            }
            session.source = "phrases"
            phrasePads = [a, b]
            pattern = plan
        }
        session.prompts = pattern.prompts
        draft = try Draft(destination: url)
        try FileManager.default.createDirectory(at: draft.folder, withIntermediateDirectories: true)
        let file = draft.folder.appendingPathComponent("camera.gray")
        try Data().write(to: file)
        frames = try FileHandle(forWritingTo: file)
    }
    /// Audio is queued before the detector runs. Wait for a later callback
    /// past the 5 ms surface window, then let the controller drain any routes.
    public func capturedPairEnd(inputFrames: Int) -> Bool {
        pattern.restStart != nil && lastBlockStart >= pattern.duration + 0.005
            + Double(max(1, inputFrames)) / session.rate
    }

    public func append(_ frame: GrayFrame, arrival: Double? = nil) throws {
        guard frame.time >= start, pattern.restStart == nil || frame.time < start + pattern.duration else { return }
        if session.width == 0 {
            session.width = frame.width
            session.height = frame.height
        }
        // A frame without a usable camera time carries its later arrival time, so the next
        // one can appear to go back. Times out of order would make the whole take unreadable.
        guard frame.width == session.width && frame.height == session.height,
            frame.time - start >= session.frameTimes.last ?? 0 else { return }
        try frames.write(contentsOf: Data(frame.pixels))
        session.frameTimes.append(frame.time - start)
        session.frameArrivals?.append(max(frame.time, arrival ?? frame.time) - start)
    }
    public func append(
        time: Double, pcm: UnsafeBufferPointer<Float>, reference: UnsafeBufferPointer<Float>? = nil,
        slope: UnsafeBufferPointer<Float>? = nil
    ) {
        let offset = Int(((time - start) * session.rate).rounded())
        guard offset < Int((pattern.duration + 3) * session.rate) else { return }
        let pair = pattern.restStart != nil
        let limit = Int((pattern.duration * session.rate).rounded())
        if pair {
            guard !pcm.isEmpty else { return }
            lastBlockStart = time - start
            if offset > mic.count + 1 && mic.count < limit &&
                Double(offset) / session.rate > pattern.prompts[0].time - pattern.radius {
                interruptedInput = true
            }
            guard offset < limit else { return }
        }
        if offset > mic.count {
            let silence = repeatElement(Float(0), count: offset - mic.count)
            mic.append(contentsOf: silence)
            speaker.append(contentsOf: silence)
            slopes.append(contentsOf: silence)
        }
        let skip = min(pcm.count, max(0, mic.count - offset))
        let count = pair ? min(pcm.count - skip, max(0, limit - mic.count)) : pcm.count - skip
        mic.append(contentsOf: pcm.dropFirst(skip).prefix(count))
        if let slope, slope.count == pcm.count {
            slopes.append(contentsOf: slope.dropFirst(skip).prefix(count))
        } else {
            slopes.append(contentsOf: repeatElement(.infinity, count: count))
        }
        if let reference, reference.count == pcm.count {
            speaker.append(contentsOf: reference.dropFirst(skip).prefix(count))
        } else {
            speaker.append(contentsOf: repeatElement(0, count: count))
        }
    }
    public func append(_ hit: Hit) {
        if hit.time >= start { session.output.append(Hit(hit.time - start, hit.zone, hit.velocity)) }
    }
    public func append(_ event: Played, zone: String) {
        guard event.input >= start,
              pattern.restStart == nil || event.input < start + pattern.duration else { return }
        append(Hit(event.output, zone, event.velocity))
        events.append(
            RecordedStrike(
                zone: zone, input: event.input - start, output: event.output - start,
                microphone: event.mic, velocity: event.velocity, peak: event.peak))
    }

    public func finish(missedQueueWrites: Int = 0, routesDrained: Bool = false,
                       fast: FastCheck? = nil) throws -> Session {
        try frames.close()
        guard !session.frameTimes.isEmpty, !mic.isEmpty else { throw NothingCaptured(camera: !session.frameTimes.isEmpty) }
        session.labels = pattern.labels(mic: mic, rate: session.rate)
        if pattern.freePlayStart != nil || pattern.restStart != nil {
            let duration = Double(mic.count) / session.rate
            session.prompts.removeAll { $0.time + pattern.radius > duration }
            let completed = session.prompts
            session.labels.removeAll { hit in
                !completed.contains { $0.zone == hit.zone && abs($0.time - hit.time) <= pattern.radius }
            }
            let responses = events.map { Hit($0.input, $0.zone, $0.velocity) }
            session.playtest = PlaytestMetadata(
                duration: duration, freePlayStart: pattern.freePlayStart.flatMap { duration > $0 ? $0 : nil },
                missedQueueWrites: missedQueueWrites, events: events,
                score: PromptScore(pattern: pattern, responses: responses, elapsed: duration))
            if phrasePads != nil {
                // A lost event would shift the order without changing the count heard here.
                session.playtest?.phrases = missedQueueWrites == 0 ? fast?.recorded(from: start) ?? [] : []
                session.playtest?.attempts = pattern.freePlayStart.flatMap {
                    duration > $0 ? fast?.recordedAttempts(from: start, playing: $0, until: duration) : nil
                }
            }
            if let rest = pattern.restStart {
                let review = CheckReview(pattern: pattern, responses: responses, elapsed: duration)
                session.playtest?.pair = RecordedPair(
                    first: pattern.prompts[0].zone, second: pattern.prompts[1].zone,
                    restStart: rest, plannedDuration: pattern.duration, restHits: review.restHits,
                    complete: review.finished && routesDrained && !interruptedInput && missedQueueWrites == 0)
            }
        }
        let folder = draft.folder
        try mic.withUnsafeBytes { try Data($0).write(to: folder.appendingPathComponent("mic.f32")) }
        try speaker.withUnsafeBytes { try Data($0).write(to: folder.appendingPathComponent("speaker.f32")) }
        if slopes.contains(where: \.isFinite) {
            try slopes.withUnsafeBytes { try Data($0).write(to: folder.appendingPathComponent("slope.f32")) }
        }
        try session.save(at: folder)
        try FileManager.default.moveItem(at: folder, to: url)
        return session
    }
}

public struct Replay {
    public var session: Session
    public var frames: Data
    public var mic: [Float]
    public var speaker: [Float] = []
    public var slopes: [Float] = []

    public init(session: Session, frames: Data, mic: [Float]) throws {
        let area = session.width * session.height
        guard area > 0, frames.count % area == 0, frames.count / area == session.frameTimes.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.session = session
        self.frames = frames
        self.mic = mic
    }
    public init(url: URL) throws {
        let metadata = try Session.read(url)
        let data = try Data(contentsOf: url.appendingPathComponent("mic.f32"))
        try self.init(
            session: metadata,
            frames: Data(contentsOf: url.appendingPathComponent("camera.gray"), options: .mappedIfSafe),
            mic: data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) })
        let reference = url.appendingPathComponent("speaker.f32")
        if FileManager.default.fileExists(atPath: reference.path) {
            speaker = try Data(contentsOf: reference).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
        let slope = url.appendingPathComponent("slope.f32")
        if FileManager.default.fileExists(atPath: slope.path) {
            let bytes = try Data(contentsOf: slope)
            guard bytes.count == speaker.count * MemoryLayout<Float>.size else {
                throw CocoaError(.fileReadCorruptFile)
            }
            slopes = bytes.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
    }
    public func frame(_ i: Int) -> GrayFrame {
        let w = session.width
        let h = session.height
        let start = w * h * i
        return GrayFrame(
            width: w, height: h, pixels: Array(frames[start..<(start + w * h)]), time: session.frameTimes[i])
    }
    public func save(at url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try session.save(at: url)
        try frames.write(to: url.appendingPathComponent("camera.gray"))
        try mic.withUnsafeBytes { try Data($0).write(to: url.appendingPathComponent("mic.f32")) }
        if !slopes.isEmpty {
            try slopes.withUnsafeBytes { try Data($0).write(to: url.appendingPathComponent("slope.f32")) }
        }
        if !speaker.isEmpty {
            try speaker.withUnsafeBytes { try Data($0).write(to: url.appendingPathComponent("speaker.f32")) }
        }
    }
}
