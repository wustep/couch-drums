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
    static let maxHits = 50_000
    static let maxSpan = 4.0 * 3600

    public init() {}

    public mutating func begin(bpm: Int) {
        guard clip == nil else { return }
        clip = MIDIClip(bpm: bpm)
        firstHit = nil
        status = .recording(0)
    }

    /// Call on the control thread immediately after a manual strike enters
    /// the engine queue. Waiting for the next audio buffer can lose the last
    /// strike if the player finishes the take or backgrounds the app.
    public mutating func record(note: UInt8, velocity: Int, time: Double) {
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
    public mutating func finish(in directory: URL) throws {
        guard let clip else { return }
        guard clip.count > 0 else {
            self.clip = nil
            status = .idle
            return
        }
        let stamp = Date().ISO8601Format().replacingOccurrences(of: ":", with: "-")
        let kind = clip.isLoop ? "Loop" : "Pads"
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
        if case .saved = status { status = .idle }
    }
}
