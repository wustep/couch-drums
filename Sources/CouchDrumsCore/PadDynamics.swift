import Foundation

/// Device-local response of the illustrated pads. Live sensor velocity has
/// its own calibration and never passes through this curve.
public enum PadDynamics: String, CaseIterable, Codable, Sendable {
    case fixed = "Fixed"
    case height = "Height"
    case center = "Center"

    public static let soft = 32
    public static let normal = 100
    public static let accent = 127

    /// Unit coordinates start at the upper left of the actual pad bounds.
    /// Leave a finger-width target near each extreme of the response.
    public func velocity(x: Double, y: Double) -> Int {
        guard self != .fixed, x.isFinite, y.isFinite else { return Self.normal }
        let distance = self == .height ? y : 2 * hypot(x - 0.5, y - 0.5)
        let t = min(1, max(0, (distance - 0.1) / 0.8))
        // The midpoint stays at the familiar 100. The lower half has
        // a wider range for ghost notes, with no jump at the transition.
        let high = Double(Self.accent), mid = Double(Self.normal), low = Double(Self.soft)
        let value = t < 0.5 ? high + (mid - high) * (2 * t) : mid + (low - mid) * (2 * t - 1)
        return Int(value.rounded())
    }
}

extension Setup {
    /// One order for the pad grid, key badges and Mac command shortcuts.
    public var padOrder: [Int] {
        let order: [Instrument] = [
            .crash1, .ride, .crash2, .hiHat, .rackTom, .floorTom, .leftKick, .snare, .rightKick,
        ]
        return zones.indices.sorted {
            (order.firstIndex(of: zones[$0].instrument) ?? 0, $0)
                < (order.firstIndex(of: zones[$1].instrument) ?? 0, $1)
        }
    }
}
