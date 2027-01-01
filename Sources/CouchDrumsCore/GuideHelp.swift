/// What to say when a pad's guide stops hearing taps.
///
/// Four of our nine real recordings never finished the guide, and most of the
/// missing taps were just under the mic threshold (eval/OPUS-7.md). One step
/// more sensitive hears them, but adds a few extra notes where the guide already
/// works. So offer the step only when the player is stuck.
public struct GuideHelp: Equatable, Sendable {
    public enum Advice: Equatable, Sendable {
        /// Offer the more sensitive setting.
        case softer
        /// It was just turned on. Ask for another tap.
        case listening
        /// Already as sensitive as we have tested.
        case closer
    }

    /// The guide asks for a tap every half second.
    public static let patience = 6.0
    /// Nothing below this was tested on real taps with a finished guide.
    public static let quietest: Float = 0.009

    private var since: Double
    private var raised = false
    public init(at time: Double) { since = time }

    public mutating func tap(at time: Double) { self = Self(at: time) }
    public mutating func raise(at time: Double) {
        since = time
        raised = true
    }

    public static func softer(than threshold: Float) -> Float? {
        SensitivityTrial.Direction.more.threshold(from: threshold).flatMap { $0 >= quietest * 0.999 ? $0 : nil }
    }

    public func advice(at time: Double, threshold: Float) -> Advice? {
        guard time - since >= Self.patience else { return raised ? .listening : nil }
        return Self.softer(than: threshold) == nil ? .closer : .softer
    }
}
