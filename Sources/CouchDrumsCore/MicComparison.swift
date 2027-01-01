import DrumDSP

/// Microphone crossings on one repeat, before camera focus, chords or
/// playback. An occupied window says nothing about which pad was played.
public struct MicComparison: Equatable, Sendable {
    public struct Responses: Equatable, Sendable {
        fileprivate let occupied: [Bool]
        public let extras, restHits: Int
        public var hits: Int { occupied.filter { $0 }.count }
        public var prompts: Int { occupied.count }

        fileprivate init?(pattern: GuidedPattern, times: [Double]) {
            var windows = [Bool](repeating: false, count: pattern.prompts.count)
            var next = 0, extra = 0, rest = 0
            var last = -Double.infinity
            for time in times {
                guard time >= 0, time < pattern.duration, time > last else { return nil }
                last = time
                while next < windows.count && time > pattern.prompts[next].time + pattern.radius {
                    next += 1
                }
                if next < windows.count, time >= pattern.prompts[next].time - pattern.radius, !windows[next] {
                    windows[next] = true
                } else {
                    extra += 1
                }
                if let start = pattern.restStart, time >= start { rest += 1 }
            }
            occupied = windows
            extras = extra
            restHits = rest
        }
    }

    public let usual, trial: Responses

    public init?(pattern: GuidedPattern, usual: [Double], trial: [Double]) {
        guard pattern.freePlayStart == nil, !pattern.prompts.isEmpty,
            let a = Responses(pattern: pattern, times: usual),
            let b = Responses(pattern: pattern, times: trial) else { return nil }
        self.usual = a
        self.trial = b
    }

    public enum Issue: Equatable, Sendable {
        case lostResponse, extraResponses, moreDuringRest, sameCoverage, sameExtras
    }

    public func issue(for direction: SensitivityTrial.Direction) -> Issue? {
        if zip(usual.occupied, trial.occupied).contains(where: { $0 && !$1 }) { return .lostResponse }
        if trial.restHits > usual.restHits { return .moreDuringRest }
        if trial.extras > usual.extras { return .extraResponses }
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
