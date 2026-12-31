/// Estimates a quarter-note tempo from taps on a monotonic clock.
public struct TapTempo: Sendable {
    /// Accepted taps since the last pause, including the first tap.
    public private(set) var count = 0
    private var lastTap: Double?
    private var intervals: [Double] = []
    private var period = 0.0

    public init() {}

    /// Returns 30–300 BPM from the second tap onward. Ignored taps and
    /// the first tap of a new run return nil.
    public mutating func tap(at time: Double) -> Int? {
        guard time.isFinite else { return nil }
        // Allow a skipped beat even at slow tempos. Before the tempo is
        // known, 2.5 seconds leaves room for a 30 BPM first interval.
        guard let lastTap, time - lastTap <= max(2.5, 2.2 * period) else {
            self.lastTap = time
            count = 1
            intervals.removeAll(keepingCapacity: true)
            period = 0
            return nil
        }
        let gap = time - lastTap
        // Leave 20 ms of timing tolerance at 300 BPM. A bounce must not
        // become the reference point for the next real beat.
        guard gap >= 0.18 else { return nil }
        self.lastTap = time
        count += 1
        intervals.append(gap)
        if intervals.count > 5 { intervals.removeFirst() }

        // A stray tap can split one interval into two. The other three
        // still determine the median. Break early ties with the last tempo.
        var window = intervals
        if window.count.isMultiple(of: 2) { window.append(period) }
        let middle = window.sorted()[window.count / 2]
        period = min(2, max(0.2, middle))
        return Int((60 / period).rounded())
    }
}
