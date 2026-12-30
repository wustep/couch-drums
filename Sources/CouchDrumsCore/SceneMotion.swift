import Foundation

/// A causal view of the entire gesture, including the approach outside a pad.
/// Keep signed flow separate from brightness changes. A retreat can have as
/// much contrast as a fresh stroke, but its velocity is reversed.
struct SceneMotion {
    static let columns = 40, rows = 24
    static let cells = columns * rows
    static let width = 8 * cells + ImpactLocator.count
    private var locator = ImpactLocator()
    private var temporalResolution: Float = 0
    private var recent = [Float](repeating: 0, count: 3 * cells)
    private var context = [Float](repeating: 0, count: cells)
    private(set) var vector = [Float]()

    mutating func advance(_ frame: GrayFrame, previous: GrayFrame, exposure: Int) {
        let dt = frame.time - previous.time
        guard dt > 0, dt <= 0.15 else {
            self = Self()
            return
        }
        locator.advance(frame, previous: previous)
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
                map[7 * n + j] += Float(delta)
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
        temporalResolution = 1 - sparseTime
        let instant = 0.85 - 0.40 * sparseTime
        for i in 0..<n {
            let scale = 2 * (1 - sparseTime) / sqrt(map[i] + 1)
            let level = sqrt(map[i])
            map[i] = level * (1 + sparseTime * (sqrt(level) / 6 - 1))
            let change = map[7 * n + i]
            map[7 * n + i] = temporalResolution * copysign(sqrt(abs(change)), change)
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
        // Equalize channel norms before averaging examples. At slow frame
        // rates the learned point distribution takes over from signed flow.
        if !locator.density.isEmpty {
            let mass = locator.density.reduce(Float.zero) { $0 + $1 * $1 }
            let energy = map.reduce(Float.zero) { $0 + $1 * $1 }
            let scale = (0.3 + 0.6 * sparseTime) * sqrt(energy / mass)
            for (i, value) in locator.density.enumerated() { map[8 * n + i] = value * scale }
        }
        vector = map
    }

    /// Classify each patch independently. A limb can fire even when its
    /// motion is a small fraction of the total movement across the scene.
    func match(_ zones: [Zone], fallback: [Int]) -> [Int] {
        locate(zones, fallback: fallback, sources: LocalSource.learn(zones), lag: 0).zones
    }

    func locate(_ zones: [Zone], fallback: [Int], sources: [LocalSource], lag: Double) -> Focus {
        guard sources.count >= 2, vector.count == Self.width,
            fallback.allSatisfy({ zones[$0].visual?.isScene == true })
        else { return Focus(fallback) }
        let locality = temporalResolution
        // At low frame rates there is little instantaneous flow. Give the
        // contact estimate more weight, diminishing it with camera age.
        let prior = (0.56 - 0.34 * locality) / Float(1 + lag / 0.03)
        var proposals = [(index: Int, rank: Float, local: Float, global: Float)]()
        for source in sources {
            let i = source.index
            let global = zones[i].visual!.similarity(vector)
            let local = source.score(vector)
            let rank = global + prior * locator.support(zones[i]) + 1.6 * locality * local
            proposals.append((i, rank, local, global))
        }
        // Sources were sorted by geometry at calibration. Swift's stable
        // sort retains that order even if two guides are identical.
        proposals.sort { $0.rank > $1.rank }
        guard let first = proposals.first, first.global > 0.12 || first.local > 0.3 else { return Focus(fallback) }
        var result = [first.index]
        for next in proposals.dropFirst() {
            let candidate = zones[next.index]
            // A single broad motion can match several overlapping guides.
            // Require a separately localized peak for each additional voice.
            guard next.local > 0.40 + 0.24 * (1 - locality), next.global > 0.1,
                result.allSatisfy({ other in
                    let primary = zones[other]
                    let distance = (primary.center - candidate.center).length
                    return distance > primary.radius + candidate.radius
                        && primary.visual!.similarity(candidate.visual!.template) < 0.68
                })
            else { continue }
            result.append(next.index)
            if result.count == 3 { break }
        }
        let evidence = Dictionary(uniqueKeysWithValues: proposals.map { ($0.index, $0.rank) })
        return Focus(result, evidence: evidence)
    }
}

/// One linear detector per physical patch. Learn the signed approach from
/// that pad's six prompts, treating motion during all other prompts as
/// interference. Precompute the matched and contrast filters off the camera
/// hot path. No layout, limb names or instrument roles select these filters.
struct LocalSource {
    let index: Int
    private let offsets: [Int]
    private let weights: [Float]
    private let filter: [Float]
    private let floor: Float

    static func learn(_ zones: [Zone]) -> [Self] {
        let ids = zones.indices.filter { !zones[$0].cameraOnly && zones[$0].visual?.isScene == true }.sorted {
            let a = zones[$0].center
            let b = zones[$1].center
            return (a.x, a.y) < (b.x, b.y)
        }
        return ids.count < 2 ? [] : ids.map { Self(index: $0, zones: zones, ids: ids) }
    }

    private init(index: Int, zones: [Zone], ids: [Int]) {
        self.index = index
        let zone = zones[index]
        let c = zone.center
        let rx = max(0.02, zone.points.map { abs($0.x - c.x) }.max()! * 1.25)
        let ry = max(0.02, zone.points.map { abs($0.y - c.y) }.max()! * 1.25)
        var indices = [Int]()
        var mask = [Float]()
        for i in 0..<SceneMotion.cells {
            let x = ((Double(i % SceneMotion.columns) + 0.5) / Double(SceneMotion.columns) - c.x) / rx
            let y = ((Double(i / SceneMotion.columns) + 0.5) / Double(SceneMotion.rows) - c.y) / ry
            let distance = x * x + y * y
            if distance > 6.25 { continue }
            let value = Float(exp(-0.5 * distance))
            for channel in [0, 1, 2, 7] {
                indices.append(i + channel * SceneMotion.cells)
                mask.append(value)
            }
        }
        offsets = indices
        weights = mask
        func length(_ x: [Float]) -> Float { max(1e-6, sqrt(x.reduce(0) { $0 + $1 * $1 })) }
        func patch(_ i: Int) -> [Float] {
            let template = zones[i].visual!.template
            return indices.indices.map { template[indices[$0]] * mask[$0] }
        }
        let target = patch(index)
        let power = length(target)
        let positive = target.map { $0 / power }
        var contrast = positive
        for other in ids where other != index {
            let distractor = patch(other)
            let scale = 1 / (Float(ids.count - 1) * length(distractor))
            for k in contrast.indices { contrast[k] -= distractor[k] * scale }
        }
        let scale = 1 / length(contrast)
        filter = positive.indices.map { 0.5 * (positive[$0] + contrast[$0] * scale) }
        floor = max(0.001, 0.62 * power * (zone.visual?.typicalLevel ?? 1))
    }

    func score(_ vector: [Float]) -> Float {
        var energy: Float = 0
        var product: Float = 0
        for i in offsets.indices {
            let x = vector[offsets[i]] * weights[i]
            energy += x * x
            product += x * filter[i]
        }
        return product / max(floor, sqrt(energy))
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
        // Give a single clipped tap or a quiet brush no leverage over the floor.
        let levels = sound.compactMap(\.attackRMS).sorted()
        target.guideRMS = levels.count == 6 ? (levels[2] + levels[3]) / 2 : nil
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
        if let sound = zone.acoustic,
            let other = others.first(where: {
                guard let sample = $0.acoustic else { return false }
                return !sound.distinguishable(from: sample)
            })
        {
            tips.append("Sounds like \(other.name). Use a different surface or leave surface audio off.")
        }
        return tips
    }
}
