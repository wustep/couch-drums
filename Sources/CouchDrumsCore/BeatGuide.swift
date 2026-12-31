/// Number of subdivisions per quarter-note beat.
public enum BeatGrid: Int, Codable, CaseIterable, Sendable {
    case quarter = 1
    case eighth = 2
    case sixteenth = 4
}

/// Compare input and metronome timestamps on the same host clock.
public struct BeatGuide: Equatable, Sendable {
    /// Signed seconds from the nearest grid line, oldest first. Early hits are negative.
    public private(set) var offsets: [Double] = []
    private var lastTime: Double?
    private var bpm = 0
    private var grid = BeatGrid.quarter

    public init() {}

    public mutating func observe(time: Double, origin: Double, bpm: Int, grid: BeatGrid) {
        let elapsed = time - origin
        guard elapsed.isFinite, (30...300).contains(bpm) else { return }
        // Keep the first voice as the timestamp for the whole chord. Later
        // voices must not extend the window and swallow the next stroke.
        if let lastTime, time <= lastTime + 0.012 { return }
        if self.bpm != bpm || self.grid != grid {
            offsets.removeAll(keepingCapacity: true)
            self.bpm = bpm
            self.grid = grid
        }
        lastTime = time
        let interval = 60 / Double(bpm * grid.rawValue)
        if offsets.count == 16 { offsets.removeFirst() }
        offsets.append(elapsed.remainder(dividingBy: interval))
    }

    /// Position in a four-beat bar, including the lead-in before the first downbeat.
    public static func position(time: Double, origin: Double, bpm: Int) -> Double {
        let elapsed = time - origin
        guard elapsed.isFinite, (30...300).contains(bpm) else { return 0 }
        // Wrap in beat units. A non-binary bar length such as 0.8 seconds
        // can otherwise leave an exact downbeat just below beat four.
        let beats = elapsed * (Double(bpm) / 60)
        guard beats.isFinite else { return 0 }
        let phase = beats.truncatingRemainder(dividingBy: 4)
        let wrapped = phase < 0 ? phase + 4 : phase
        // An infinitesimal negative phase can round up to exactly four.
        return wrapped < 4 ? wrapped : 0
    }
}
