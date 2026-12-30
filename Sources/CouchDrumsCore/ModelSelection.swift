extension VisionModel {
    /// Both the live camera and replay use the release decisions from
    /// eval/gate.py. Forecast from actual frame age minus any look-ahead.
    public static let selected: VisionModel = .automatic

    func resolved(horizon: Double) -> VisionModel {
        guard self == .automatic else { return self }
        // Nearest of 0 / 30 / 50 / 80 ms. No new model is fitted online.
        return (0.015..<0.065).contains(horizon) ? .temporal : .conservative
    }
}
