import Foundation

/// A single-tempo recording of pad strikes. No devices or playback clock are required.
public struct MIDIClip: Sendable {
    private struct Strike: Sendable {
        let note: UInt8
        let velocity: UInt8
        let time: Double
    }

    private struct Event {
        var tick: Int
        let status: UInt8
        let note: UInt8
        let velocity: UInt8
    }

    private enum ExportError: LocalizedError {
        case empty, tooLong

        var errorDescription: String? {
            switch self {
            case .empty: return "Play a pad before exporting MIDI."
            case .tooLong: return "This recording is too long for a MIDI file."
            }
        }
    }

    private static let ppq = 960
    private let microsecondsPerBeat: Int
    private var strikes: [Strike] = []

    public init(bpm: Int) {
        let tempo = min(300, max(30, bpm))
        microsecondsPerBeat = (60_000_000 + tempo / 2) / tempo
    }

    public var count: Int { strikes.count }

    /// Use the original input timestamp in host seconds. Sources may deliver hits out of order.
    @discardableResult
    public mutating func append(note: UInt8, velocity: Int, time: Double) -> Bool {
        guard time.isFinite, note < 128, (1...127).contains(velocity) else { return false }
        strikes.append(Strike(note: note, velocity: UInt8(velocity), time: time))
        return true
    }

    /// Standard MIDI File format 0, with drum events on General MIDI channel 10.
    public func data() throws -> Data {
        let ordered = strikes.sorted { $0.time < $1.time }
        guard let first = ordered.first else { throw ExportError.empty }
        // Convert with the actual integer tempo in the file to avoid drift on long takes.
        let ticksPerSecond = Double(Self.ppq * 1_000_000) / Double(microsecondsPerBeat)
        let gate = Int((0.060 * ticksPerSecond).rounded())
        var events: [Event] = []
        var lastRelease = [Int?](repeating: nil, count: 128)
        for hit in ordered {
            let position = ((hit.time - first.time) * ticksPerSecond).rounded()
            guard let tick = Int(exactly: position), tick <= Int.max - gate else { throw ExportError.tooLong }
            let pad = Int(hit.note)
            if let release = lastRelease[pad], events[release].tick >= tick {
                // Leave a tick of space where possible. For a one-tick gap or a
                // duplicate timestamp, stable order puts the release before the retrigger.
                let previousOnset = events[release - 1].tick
                events[release].tick = tick - previousOnset > 1 ? tick - 1 : tick
            }
            events.append(Event(tick: tick, status: 0x99, note: hit.note, velocity: hit.velocity))
            lastRelease[pad] = events.count
            events.append(Event(tick: tick + gate, status: 0x89, note: hit.note, velocity: 0))
        }
        events.sort { $0.tick < $1.tick }

        var track = Data([0, 0xFF, 0x51, 3])
        for shift in [16, 8, 0] {
            track.append(UInt8(truncatingIfNeeded: microsecondsPerBeat >> shift))
        }
        var previous = 0
        for event in events {
            let delta = event.tick - previous
            guard delta <= 0x0FFF_FFFF else { throw ExportError.tooLong }
            // MIDI delta times use up to four big-endian groups of seven bits.
            for shift in [21, 14, 7] where delta >> shift != 0 {
                track.append(0x80 | UInt8((delta >> shift) & 0x7F))
            }
            track.append(UInt8(delta & 0x7F))
            track.append(event.status)
            track.append(event.note)
            track.append(event.velocity)
            previous = event.tick
        }
        track.append(contentsOf: [0, 0xFF, 0x2F, 0])
        guard let length = UInt32(exactly: track.count) else { throw ExportError.tooLong }

        var file = Data("MThd".utf8)
        file.append(contentsOf: [0, 0, 0, 6, 0, 0, 0, 1])
        withUnsafeBytes(of: UInt16(Self.ppq).bigEndian) { file.append(contentsOf: $0) }
        file.append(contentsOf: "MTrk".utf8)
        withUnsafeBytes(of: length.bigEndian) { file.append(contentsOf: $0) }
        file.append(track)
        return file
    }
}
