import DrumDSP

/// Microphone crossings on one repeat, before camera focus, chords or
/// playback. An occupied window says nothing about which pad was played.
public struct MicComparison: Equatable, Sendable {
    public struct Responses: Equatable, Sendable {
        fileprivate let first: [Double?]
        public let extras, restHits, slideHits: Int
        public var hits: Int { first.count { $0 != nil } }
        public var prompts: Int { first.count }

        fileprivate init?(pattern: GuidedPattern, times: [Double]) {
            var windows = [Double?](repeating: nil, count: pattern.prompts.count)
            var next = 0, extra = 0, rest = 0, sliding = 0
            var last = -Double.infinity
            for time in times {
                guard time >= 0, time < pattern.duration, time > last else { return nil }
                last = time
                while next < windows.count && time > pattern.prompts[next].time + pattern.radius {
                    next += 1
                }
                if next < windows.count, time >= pattern.prompts[next].time - pattern.radius, windows[next] == nil {
                    windows[next] = time
                } else {
                    extra += 1
                }
                if let start = pattern.slideStart, time >= start { sliding += 1 }
                else if let start = pattern.restStart, time >= start { rest += 1 }
            }
            first = windows
            extras = extra
            restHits = rest
            slideHits = sliding
        }
    }

    public let usual, trial: Responses
    public let isScrapeCheck: Bool
    /// The first cue on which both settings responded but may have
    /// responded to different sounds. Repetition is one-based on this pad.
    public struct ShiftedAttack: Equatable, Sendable {
        public let zone: String
        public let repetition: Int
        public let offset: Double
    }
    /// The first moved tap, and how many moved.
    public let shiftedAttack: ShiftedAttack?
    public let shiftedCount: Int

    public init?(pattern: GuidedPattern, usual: [Double], trial: [Double]) {
        guard pattern.freePlayStart == nil, !pattern.prompts.isEmpty,
            let a = Responses(pattern: pattern, times: usual),
            let b = Responses(pattern: pattern, times: trial) else { return nil }
        isScrapeCheck = pattern.slideStart != nil
        self.usual = a
        self.trial = b
        // A later rebound can otherwise replace a lost tap, or a quieter
        // sound can open the retrigger guard just before the actual tap.
        // Allow 5 ms for the threshold to move along the same attack.
        let shifts = pattern.prompts.indices.compactMap { i -> ShiftedAttack? in
            guard let first = a.first[i], let next = b.first[i], abs(next - first) > 0.005 + 1e-9 else { return nil }
            return ShiftedAttack(zone: pattern.prompts[i].zone, repetition: pattern.repetition(at: i),
                                 offset: next - first)
        }
        shiftedAttack = shifts.first
        shiftedCount = shifts.count
    }

    /// A routed comparison needs exactly the played attacks. Equal counts
    /// alone could hide a silent crossing replaced by a different note.
    func confirms(_ played: [Hit]) -> Bool {
        guard !isScrapeCheck, usual == trial, usual.prompts == 8, usual.hits == 8,
            usual.extras == 0, played.count == 8 else { return false }
        return zip(usual.first, played.map(\.time).sorted()).allSatisfy { $0 == $1 }
    }

    public enum Issue: Equatable, Sendable {
        case lostResponse, extraResponses, moreDuringRest, sameCoverage, sameExtras
        case differentAttack, moreDuringSlide, noSlideReduction, extraWhileTapping
    }

    public func issue(for direction: SensitivityTrial.Direction) -> Issue? {
        if zip(usual.first, trial.first).contains(where: { $0 != nil && $1 == nil }) { return .lostResponse }
        if isScrapeCheck {
            if trial.slideHits > usual.slideHits { return .moreDuringSlide }
            if direction == .less && trial.slideHits == usual.slideHits { return .noSlideReduction }
            if trial.extras - trial.restHits - trial.slideHits > usual.extras - usual.restHits - usual.slideHits {
                return .extraWhileTapping
            }
        }
        if trial.restHits > usual.restHits { return .moreDuringRest }
        if trial.extras > usual.extras { return .extraResponses }
        if isScrapeCheck && shiftedAttack != nil { return .differentAttack }
        switch direction {
        case .more: return trial.hits > usual.hits ? nil : .sameCoverage
        case .less: return trial.extras < usual.extras ? nil : .sameExtras
        }
    }

    public enum Progress {
        case collecting, invalid
        case complete(MicComparison)
    }
}

/// The control thread consumes a bounded callback queue. Keep only
/// relative crossing times until both input boundaries have been seen.
struct MicCapture {
    let token: UInt64
    let pattern: GuidedPattern
    let start: Double
    private var began = false
    private var ended = false
    private var usual = [Double]()
    private var trial = [Double]()

    init(token: UInt64, pattern: GuidedPattern, start: Double) {
        self.token = token
        self.pattern = pattern
        self.start = start
    }

    mutating func drain(_ dsp: OpaquePointer, pendingSurface: Double?) -> MicComparison.Progress {
        guard cd_micComparisonValid(dsp, token) else { return .invalid }
        var event = CDMicComparisonEvent()
        while cd_readMicComparison(dsp, &event) {
            guard event.token == token else { continue }
            guard !ended else { return .invalid }
            switch Int(event.kind) {
            case CDMicStarted:
                guard !began, event.time == start else { return .invalid }
                began = true
            case CDMicComplete:
                guard began, event.time == start + pattern.duration else { return .invalid }
                ended = true
            case CDMicUsual, CDMicTrial:
                guard began else { return .invalid }
                if event.kind == CDMicUsual { usual.append(event.time - start) }
                else { trial.append(event.time - start) }
            default:
                return .invalid
            }
        }
        guard ended, (pendingSurface ?? .infinity) >= start + pattern.duration,
            cd_micRoutesDrained(dsp) else { return .collecting }
        guard cd_micComparisonValid(dsp, token),
            let result = MicComparison(pattern: pattern, usual: usual, trial: trial)
        else { return .invalid }
        return .complete(result)
    }
}
