import Foundation

/// An imprint of a player's approach in this camera view. Each of the three
/// maps contains movement only. No image, timbre or instrument is an input.
struct SceneMotion {
    static let columns = 20, rows = 12
    static let cells = columns * rows
    static let width = 3 * cells
    private var recent = [Float](repeating: 0, count: cells)
    private var context = [Float](repeating: 0, count: cells)
    private(set) var vector = [Float]()

    mutating func advance(_ frame: GrayFrame, previous: GrayFrame, exposure: Int) {
        let dt = frame.time - previous.time
        if dt <= 0 || dt > 0.15 { self = Self() }
        var movement = [Float](repeating: 0, count: Self.cells)
        let w = frame.width
        let h = frame.height
        for y in 0..<h {
            let row = y * Self.rows / h * Self.columns
            for x in 0..<w {
                let i = y * w + x
                let change = abs(Int(frame.pixels[i]) - Int(previous.pixels[i]) - exposure)
                if change > 6 { movement[row + x * Self.columns / w] += Float(min(change - 6, 80)) }
            }
        }
        let fast = Float(exp(-max(0, dt) / 0.052))
        let slow = Float(exp(-max(0, dt) / 0.15))
        for i in movement.indices {
            let level = sqrt(movement[i])
            movement[i] = level
            recent[i] = fast * recent[i] + (1 - fast) * level
            context[i] = slow * context[i] + (1 - slow) * level
        }
        // Different speeds can put the stick on opposite sides of a grid
        // boundary. Retain the path as well as the final frame difference.
        vector = movement.map { $0 * 0.45 } + recent + context
    }

    func match(_ zones: [Zone], fallback: [Int]) -> [Int] {
        let available = zones.indices.filter { !zones[$0].cameraOnly }
        let learned = available.filter { zones[$0].visual?.isScene == true }
        guard learned.count >= 2 else { return fallback }
        // An unlearned pad must remain playable in a partially trained kit.
        if fallback.contains(where: { zones[$0].visual?.isScene != true }) { return fallback }
        let candidates = learned.sorted {
            let a = zones[$0].center
            let b = zones[$1].center
            return (a.x, a.y) < (b.x, b.y)
        }.map { i in (i, zones[i].visual!.similarity(vector)) }
        guard let best = candidates.max(by: { $0.1 < $1.1 }), best.1 > 0.18 else { return fallback }
        return [best.0]
    }
}

/// Same prompt debounce and sample acceptance in Studio and replay. A false
/// trigger during the guide can consume a training slot, just as it can live.
public struct SurfaceGuide {
    private var sound = [SurfaceSignature]()
    private var motion = [[Float]]()
    private var last = -Double.infinity
    public init() {}
    public var count: Int { sound.count }
    public var complete: Bool { count == 6 }
    public mutating func observe(time: Double, signature: SurfaceSignature, vector: [Float]?) {
        guard !complete, time - last > 0.20 else { return }
        last = time
        sound.append(signature)
        if let vector, VisualProfile(examples: [vector])?.isScene == true { motion.append(vector) }
    }
    public func apply(to target: inout Zone) {
        guard complete else { return }
        target.acoustic = SurfaceSignature.learn(sound)
        target.visual = motion.count >= 3 ? VisualProfile(examples: motion) : nil
    }
}
