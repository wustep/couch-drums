/// Clocks only. The control queue receives a frame after scaling and analysis.
/// The latest available frame keeps getting older until the next one is ready.
public struct CameraDelivery {
    public enum Reading: Equatable {
        case measuring, waiting
        case live(fps: Double, meanAge: Double?, longestGap: Double)
    }

    private struct Sample {
        let capture: Double?
        let ready: Double
    }
    private static let window = 2.0
    private static let capacity = 1024
    private var samples: [Sample] = []
    private var first = 0
    private var last: Double?
    private var refreshAt = 0.0
    public private(set) var reading: Reading = .measuring

    public init() {}

    /// Record only accepted results from the current camera generation.
    public mutating func record(capture: Double?, ready: Double) {
        guard ready.isFinite else { return }
        if let last, ready < last || ready - last >= Self.window { self = Self() }
        let sample = Sample(capture: capture.flatMap { $0.isFinite && $0 <= ready ? $0 : nil }, ready: ready)
        if samples.count == Self.capacity {
            samples[first] = sample
            first = (first + 1) % Self.capacity
        } else {
            samples.append(sample)
        }
        last = ready
    }

    /// Cheap on the regular control poll. Withdraw stale numbers even when no
    /// more callbacks arrive. This is independent of the session watchdog.
    public mutating func poll(at now: Double) -> Reading {
        guard let last, now.isFinite, now >= last else { return reading }
        if now - last >= 0.15 {
            reading = .waiting
            refreshAt = now
        } else if now >= refreshAt {
            reading = measure(at: now)
            refreshAt = now + 0.35
        }
        return reading
    }

    private func measure(at now: Double) -> Reading {
        let start = max(now - Self.window, samples[first].ready)
        let span = now - start
        guard span >= 0.5 else { return .measuring }

        // Integrate backward to include the partial intervals at both ends.
        // Count ready events in (start, now], including bursts after a stall.
        var end = now
        var count = 0
        var longest = 0.0
        var area: Double? = 0
        for offset in (0..<samples.count).reversed() {
            let sample = samples[(first + offset) % Self.capacity]
            let begin = max(sample.ready, start)
            let duration = end - begin
            longest = max(longest, duration)
            if duration > 0 {
                if let capture = sample.capture, let sum = area {
                    area = sum + duration * (begin - capture + duration / 2)
                } else {
                    area = nil
                }
            }
            if sample.ready <= start { break }
            count += 1
            end = begin
        }
        return .live(fps: Double(count) / span, meanAge: area.map { $0 / span }, longestGap: longest)
    }
}
