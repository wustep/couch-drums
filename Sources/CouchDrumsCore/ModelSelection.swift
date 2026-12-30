extension VisionModel {
    /// Use the same causal detector in live capture and replay. Retain the
    /// discrete Round 4 switch only as a reproducible historical control.
    public static let selected: VisionModel = .automatic

    func resolved(horizon: Double) -> VisionModel {
        guard self == .round4 else { return self }
        // Nearest of 0 / 30 / 50 / 80 ms. No new model is fitted online.
        return (0.015..<0.065).contains(horizon) ? .temporal : .conservative
    }
}
