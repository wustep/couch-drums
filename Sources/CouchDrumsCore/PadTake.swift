import DrumDSP
import Foundation

/// An explicitly armed pad performance. Keep the growing event list out of
/// SwiftUI snapshots. Only the small status value needs to be published.
public struct PadTake: Sendable {
    public enum Status: Sendable, Equatable {
        case idle
        case recording(Int)
        case saved(Int, URL)
        case retry(Int)

        public var isRecording: Bool {
            if case .recording = self { return true }
            return false
        }
    }

    public private(set) var status: Status = .idle
    private var clip: MIDIClip?
    private var firstHit: Double?
    private struct Live: Sendable {
        let start: Double
        let notes: [UInt8]
        let mic: Bool
        let drops: Int
        var needsFrame: Bool
        var end: Double?
        var fence: CDMIDIFence?
        var rendered = false
    }
    public enum Issue: Sendable {
        case interrupted, timeout, queueLoss, limit
    }
    private var live: Live?
    public private(set) var issue: Issue?
    public var isLive: Bool { live != nil }
    public var finishing: Bool { status.isRecording && live?.end != nil }
    static let maxHits = 50_000
    static let maxSpan = 4.0 * 3600

    public init() {}

    public mutating func begin(bpm: Int) {
        guard clip == nil else { return }
        live = nil
        issue = nil
        clip = MIDIClip(bpm: bpm)
        firstHit = nil
        status = .recording(0)
    }

    /// Live uses exactly the notes the mixer fired, including chords, camera
    /// strikes and manual taps. No audio or camera buffers enter the take.
    public mutating func beginLive(setup: Setup, bpm: Int, at start: Double, mic: Bool, dropped: Int) {
        guard clip == nil, start.isFinite else { return }
        begin(bpm: bpm)
        live = Live(start: start, notes: setup.zones.map { setup.sound.mix(for: $0).instrument.note },
                    mic: mic, drops: dropped, needsFrame: !mic || setup.zones.contains(where: \.cameraOnly))
    }

    public mutating func record(_ event: Played) {
        guard let live, !event.looped, live.notes.indices.contains(event.zone),
            event.input >= live.start, event.input < (live.end ?? .infinity) else { return }
        append(note: live.notes[event.zone], velocity: event.velocity, time: event.input)
    }

    public mutating func requestFinish(at time: Double) {
        guard status.isRecording, let start = live?.start, live?.end == nil, time >= start else { return }
        live?.end = time
    }

    /// Call on the camera delivery queue after all strikes from this frame have been submitted.
    public mutating func cameraSubmitted(at time: Double) {
        if let end = live?.end, time >= end { live?.needsFrame = false }
    }

    /// Query before draining the played events. If true, drain them once
    /// more, then finish with the final dropped count.
    public mutating func readyToFinish(audio: DrumAudio, at time: Double) -> Bool {
        guard status.isRecording, var state = live else { return false }
        if atLimit(time: time) {
            issue = .limit
            return true
        }
        guard let end = state.end else { return false }
        state.rendered = !state.needsFrame && audio.renderedMIDI(through: end, mic: state.mic, fence: &state.fence)
        live = state
        if state.rendered { return true }
        guard time - end >= 0.5 else { return false }
        issue = .timeout
        return true
    }

    /// Call on the control thread immediately after a manual strike enters
    /// the engine queue. Waiting for the next audio buffer can lose the last
    /// strike if the player finishes the take or backgrounds the app.
    public mutating func record(note: UInt8, velocity: Int, time: Double) {
        guard live == nil else { return }
        append(note: note, velocity: velocity, time: time)
    }

    private mutating func append(note: UInt8, velocity: Int, time: Double) {
        guard status.isRecording, !atLimit(time: time),
            clip?.append(note: note, velocity: velocity, time: time) == true
        else { return }
        if firstHit == nil { firstHit = time }
        status = .recording(clip?.count ?? 0)
    }

    public func atLimit(time: Double) -> Bool {
        guard case .recording(let count) = status, let firstHit else { return false }
        return count >= Self.maxHits || time - firstHit >= Self.maxSpan
    }

    /// Keep the frozen bar available for Retry even if the player clears
    /// the loop or changes the kit after a failed write.
    public mutating func saveLoop(_ loop: MIDIClip, in directory: URL) throws {
        guard loop.isLoop, status == .idle, clip == nil else { return }
        clip = loop
        try finish(in: directory)
    }

    /// A failed save freezes the performance. Retry writes the same notes,
    /// even if the player taps more pads before the next attempt.
    public mutating func finish(in directory: URL, dropped: Int? = nil) throws {
        guard let clip else { return }
        if status.isRecording, let live, issue == nil {
            if !live.rendered { issue = .interrupted }
            else if dropped != live.drops { issue = .queueLoss }
            else if clip.count >= Self.maxHits { issue = .limit }
        }
        guard clip.count > 0 else {
            self.clip = nil
            live = nil
            issue = nil
            status = .idle
            return
        }
        let stamp = Date().ISO8601Format().replacingOccurrences(of: ":", with: "-")
        let kind = clip.isLoop ? "Loop" : isLive ? (issue == nil ? "Live" : "Live-partial") : "Pads"
        let url = directory.appending(path: "\(kind)-\(stamp)-\(UUID().uuidString.prefix(8)).mid")
        do {
            let data = try clip.data()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            self.clip = nil
            status = .saved(clip.count, url)
        } catch {
            status = .retry(clip.count)
            throw error
        }
    }

    public mutating func dismiss() {
        if case .saved = status {
            status = .idle
            live = nil
            issue = nil
        }
    }
}
