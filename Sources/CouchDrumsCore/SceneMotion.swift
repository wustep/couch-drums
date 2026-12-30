import Foundation

/// A causal view of the entire gesture, including the approach outside a pad.
/// Keep signed flow separate from brightness changes. A retreat can have as
/// much contrast as a fresh stroke, but its velocity is reversed.
struct SceneMotion {
    static let columns = 40, rows = 24
    static let cells = columns * rows
    static let width = 7 * cells
    private var recent = [Float](repeating: 0, count: 3 * cells)
    private var context = [Float](repeating: 0, count: cells)
    private(set) var vector = [Float]()

    mutating func advance(_ frame: GrayFrame, previous: GrayFrame, exposure: Int) {
        let dt = frame.time - previous.time
        guard dt > 0, dt <= 0.15 else {
            self = Self()
            return
        }
        let n = Self.cells
        var map = [Float](repeating: 0, count: Self.width)
        let w = frame.width
        let h = frame.height
        let a = frame.pixels
        let b = previous.pixels
        for y in 0..<h {
            let row = y * Self.rows / h * Self.columns
            for x in 0..<w {
                let i = y * w + x
                let delta = Int(a[i]) - Int(b[i]) - exposure
                guard abs(delta) > 6 else { continue }
                let j = row + x * Self.columns / w
                let weight = Float(min(abs(delta) - 6, 80))
                map[j] += weight
                guard x > 0, x + 1 < w, y > 0, y + 1 < h else { continue }
                let gx = Float(Int(a[i + 1]) + Int(b[i + 1]) - Int(a[i - 1]) - Int(b[i - 1])) * 0.25
                let gy = Float(Int(a[i + w]) + Int(b[i + w]) - Int(a[i - w]) - Int(b[i - w])) * 0.25
                let d = Float(delta)
                let u = -2 * d * weight / (gx * gx + gy * gy + d * d + 12)
                map[n + j] += u * gx
                map[2 * n + j] += u * gy
            }
        }
        let fast = Float(exp(-dt / 0.052))
        let slow = Float(exp(-dt / 0.15))
        // At low frame rates a stick can cross several cells between
        // exposures. Trust the longer path over the instantaneous velocity
        // and emphasize the largest displacements in the difference map.
        let sparseTime = Float(min(1, max(0, (dt - 1.0 / 60) * 60)))
        let instant = 0.85 - 0.40 * sparseTime
        for i in 0..<n {
            let scale = 2 * (1 - sparseTime) / sqrt(map[i] + 1)
            let level = sqrt(map[i])
            map[i] = level * (1 + sparseTime * (sqrt(level) / 6 - 1))
            map[n + i] *= scale
            map[2 * n + i] *= scale
            context[i] += (1 - slow) * (map[i] - context[i])
            map[6 * n + i] = (0.8 + 0.2 * sparseTime) * context[i]
        }
        for i in recent.indices {
            recent[i] += (1 - fast) * (map[i] - recent[i])
            map[i + 3 * n] = recent[i]
            map[i] *= instant
        }
        vector = map
    }

    // Require a second motion pattern to survive subtraction of the best
    // match. Recheck it inside its own patch so a shared arm path cannot
    // light two surfaces. Compare the patch level with that player's guide.
    private func localMatch(_ zone: Zone) -> Float {
        guard let profile = zone.visual, let level = profile.typicalLevel else { return 0 }
        let c = zone.center
        let rx = max(0.02, zone.points.map { abs($0.x - c.x) }.max()! * 2)
        let ry = max(0.02, zone.points.map { abs($0.y - c.y) }.max()! * 2)
        let w = Double(Self.columns)
        let h = Double(Self.rows)
        var energy: Float = 0
        var support: Float = 0
        var product: Float = 0
        for y in max(0, Int((c.y - ry) * h))..<min(Self.rows, Int((c.y + ry) * h) + 1) {
            for x in max(0, Int((c.x - rx) * w))..<min(Self.columns, Int((c.x + rx) * w) + 1) {
                let dx = ((Double(x) + 0.5) / w - c.x) / rx
                let dy = ((Double(y) + 0.5) / h - c.y) / ry
                let weight = Float(max(0, 1 - dx * dx - dy * dy))
                for j in stride(from: y * Self.columns + x, to: Self.width, by: Self.cells) {
                    let a = vector[j]
                    let b = profile.template[j]
                    energy += weight * a * a
                    support += weight * b * b
                    product += weight * a * b
                }
            }
        }
        guard support > 0.025 else { return 0 }
        return product / max(sqrt(energy * support), level * support)
    }

    func match(_ zones: [Zone], fallback: [Int]) -> [Int] {
        let learned = zones.indices.filter { !zones[$0].cameraOnly && zones[$0].visual?.isScene == true }
        guard learned.count >= 2, vector.count == Self.width,
            fallback.allSatisfy({ zones[$0].visual?.isScene == true })
        else { return fallback }
        let ranked = learned.map { i in (i, zones[i].visual!.similarity(vector)) }.sorted {
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            let a = zones[$0.0].center
            let b = zones[$1.0].center
            return (a.x, a.y) < (b.x, b.y)
        }
        let (best, score) = ranked[0]
        guard score > 0.18 else { return fallback }
        var result = [best]
        for (i, similarity) in ranked.dropFirst() where similarity >= 0.21 {
            let candidate = zones[i]
            guard
                result.allSatisfy({ other in
                    let primary = zones[other]
                    let common = primary.visual!.similarity(candidate.visual!.template)
                    let delta = primary.center - candidate.center
                    // Do the two local patches describe independent image
                    // regions? Broad, touching pads often share one arm.
                    let reach = primary.radius + candidate.radius
                    return delta.length > max(0.15, reach * 1.05) && common < 0.64
                        && similarity - common * primary.visual!.similarity(vector) > 0.14
                }), localMatch(candidate) > 0.53
            else { continue }
            result.append(i)
            if result.count == 3 { break }
        }
        return result
    }
}

/// Same prompt debounce and sample acceptance in Studio and replay. A false
/// trigger during the guide can consume a training slot, just as it can live.
public struct SurfaceGuide {
    private var sound = [SurfaceSignature]()
    private var motion = [[Float]]()
    private var last = -Double.infinity
    public init() {}
    public private(set) var count = 0
    public var complete: Bool { count == 6 }
    public mutating func observe(time: Double, signature: SurfaceSignature?, vector: [Float]?) {
        guard !complete, time - last > 0.20 else { return }
        last = time
        count += 1
        if let signature { sound.append(signature) }
        if let vector, VisualProfile(examples: [vector])?.isScene == true { motion.append(vector) }
    }
    public func apply(to target: inout Zone) {
        guard complete else { return }
        target.acoustic = SurfaceSignature.learn(sound)
        target.visual = motion.count >= 3 ? VisualProfile(examples: motion) : nil
    }
}

extension Zone {
    fileprivate var radius: Double {
        let c = center
        return points.map { ($0 - c).length }.max() ?? 0
    }
}

extension Setup {
    /// Recompute after each guide so the second zone can explain a collision
    /// with the first. Only compare physical targets in this camera view.
    public func guidance(for index: Int) -> [String] {
        guard zones.indices.contains(index), !zones[index].cameraOnly else { return [] }
        let zone = zones[index]
        let others = zones.indices.filter { $0 != index && !zones[$0].cameraOnly }.map { zones[$0] }
        var tips = [String]()
        if let other = others.first(where: { $0.contains(zone.center) || zone.contains($0.center) }) {
            tips.append("Overlaps \(other.name). Move the outlines apart in Zones.")
        }
        if let motion = zone.visual, motion.isScene {
            if (motion.consistency ?? 1) < 0.55 {
                tips.append("Motion varies. Keep the camera still and tap the same spot.")
            }
            if let other = others.first(where: { ($0.visual?.similarity(motion.template) ?? 0) > 0.78 }) {
                tips.append("Looks like \(other.name). Raise the camera to separate the stick paths.")
            }
        } else {
            tips.append("No clear motion. Light the stick against a contrasting background and retry.")
        }
        if let sound = zone.acoustic, let other = others.first(where: {
            guard let sample = $0.acoustic else { return false }
            return !sound.distinguishable(from: sample)
        }) {
            tips.append("Sounds like \(other.name). Use a different surface or leave surface audio off.")
        }
        return tips
    }
}
