import Foundation

/// A causal view of the entire gesture, including the approach outside a pad.
/// Keep signed flow separate from brightness changes. A retreat can have as
/// much contrast as a fresh stroke, but its velocity is reversed.
struct SceneMotion {
    static let columns = 40, rows = 24
    static let cells = columns * rows
    static let width = 8 * cells + ImpactLocator.count
    static let motionDecay = 0.052
    static let instantGain: Float = 0.85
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
        let fast = Float(exp(-dt / Self.motionDecay))
        let slow = Float(exp(-dt / 0.15))
        // At low frame rates a stick can cross several cells between
        // exposures. Trust the longer path over the instantaneous velocity
        // and emphasize the largest displacements in the difference map.
        let sparseTime = Float(min(1, max(0, (dt - 1.0 / 60) * 60)))
        temporalResolution = 1 - sparseTime
        let instant = Self.instantGain - 0.40 * sparseTime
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
        guard sources.count >= 2, vector.count == Self.width else { return Focus(fallback) }
        let locality = temporalResolution
        // A late frame can catch the pause between lift and descent. Fade in
        // the preceding movement over two 60 Hz frames. At low frame rates
        // there is little directional information, so retain the contact prior.
        let age = Float(max(0, lag))
        let history = min(1, age * 30) * locality
        let prior = (0.56 - 0.34 * locality) / (1 + age / 0.03)
        var proposals = [(index: Int, rank: Float, local: Float, attack: Float, global: Float)]()
        for source in sources {
            let i = source.index
            let global = zones[i].visual!.similarity(vector)
            let score = source.score(vector, history: history, locality: locality)
            let rank = global + prior * locator.support(zones[i]) + 1.6 * locality * score.local
            proposals.append((i, rank, score.local, score.attack, global))
        }
        // Sources were sorted by geometry at calibration. Swift's stable
        // sort retains that order even if two guides are identical.
        proposals.sort { $0.rank > $1.rank }
        guard let first = proposals.first, first.global > 0.12 || first.local > 0.3 else { return Focus(fallback) }
        // An unlearned pad still owns an ambiguous regional guess. Let a
        // positive local match beat it, without ever inventing a cold guide.
        if fallback.contains(where: { zones[$0].visual?.isScene != true }),
            first.local * locality <= 0.40 || first.global <= 0.1
        {
            return Focus(fallback)
        }
        var result = [first.index]
        let freshness = locality * max(0, 1 - age / 0.15)
        for next in proposals.dropFirst() {
            let candidate = zones[next.index]
            // A single broad motion can match several overlapping guides.
            // Require a separately localized peak for each additional voice.
            guard next.attack > 0.40 + 0.24 * (1 - freshness), next.global > 0.1,
                result.allSatisfy({ other in
                    let primary = zones[other]
                    return primary.isSeparated(from: candidate)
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

/// Two views of each guided patch. The instantaneous one can corroborate
/// another voice. The longer one helps rank pads even during a reversal.
/// Both use the same persisted scene vector, including pre-R12 guides.
struct LocalSource {
    let index: Int
    private let cells: [Cell]
    private let instant, trajectory: Filter

    private struct Cell {
        let offset: Int
        let weight: Float

        // The 52 ms moving average includes the current frame. Subtract its
        // nominal 60 Hz contribution on *both* sides of the comparison to
        // keep present and preceding flow distinct. This is an approximation
        // for other cadences. The mix fades out toward 30 Hz.
        static let currentShare = Float(1 - exp(-1 / (60 * SceneMotion.motionDecay))) / SceneMotion.instantGain

        func sample(_ vector: [Float]) -> SIMD8<Float> {
            let n = SceneMotion.cells
            let i = offset
            let now = SIMD4(vector[i], vector[i + n], vector[i + 2 * n], 0)
            let recent = SIMD4(vector[i + 3 * n], vector[i + 4 * n], vector[i + 5 * n], 0)
            // Restore contrast lost to temporal averaging. The signed luma
            // channel helps distinguish phases but depends on which side of
            // a stick faces the camera, so keep it out of the attack test.
            var earlier = 2 * (recent - Self.currentShare * now)
            earlier[3] = vector[i + 7 * n]
            return SIMD8(lowHalf: now, highHalf: earlier) * weight
        }
    }

    /// Contrast a pad's motion with motion at the same place during the
    /// other prompts. Fit once per setup, never on an audio callback.
    private struct Filter {
        let coefficients: [SIMD8<Float>]
        let level: Float

        init(target: [SIMD8<Float>], others: [[SIMD8<Float>]], typicalLevel: Float) {
            func length(_ x: [SIMD8<Float>]) -> Float {
                max(1e-6, sqrt(x.reduce(SIMD8<Float>.zero) { $0 + $1 * $1 }.sum()))
            }
            let power = length(target)
            let positive = target.map { $0 / power }
            var contrast = positive
            for other in others {
                let scale = 1 / (Float(others.count) * length(other))
                for k in contrast.indices { contrast[k] -= other[k] * scale }
            }
            let scale = 1 / length(contrast)
            coefficients = positive.indices.map { 0.5 * (positive[$0] + contrast[$0] * scale) }
            level = power * typicalLevel
        }
    }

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
        var patch = [Cell]()
        for i in 0..<SceneMotion.cells {
            let x = ((Double(i % SceneMotion.columns) + 0.5) / Double(SceneMotion.columns) - c.x) / rx
            let y = ((Double(i / SceneMotion.columns) + 0.5) / Double(SceneMotion.rows) - c.y) / ry
            let distance = x * x + y * y
            if distance > 6.25 { continue }
            patch.append(Cell(offset: i, weight: Float(exp(-0.5 * distance))))
        }
        cells = patch
        func samples(_ i: Int) -> [SIMD8<Float>] {
            let template = zones[i].visual!.template
            return patch.map { $0.sample(template) }
        }
        func current(_ samples: [SIMD8<Float>]) -> [SIMD8<Float>] {
            samples.map { SIMD8(lowHalf: $0.lowHalf, highHalf: .zero) }
        }
        let level = zone.visual?.typicalLevel ?? 1
        let target = samples(index)
        let others = ids.filter { $0 != index }.map(samples)
        instant = Filter(target: current(target), others: others.map(current), typicalLevel: level)
        trajectory = Filter(target: target, others: others, typicalLevel: level)
    }

    func score(_ vector: [Float], history: Float, locality: Float) -> (local: Float, attack: Float) {
        var energy = SIMD8<Float>.zero
        var current = SIMD4<Float>.zero
        var path = SIMD8<Float>.zero
        for k in cells.indices {
            let x = cells[k].sample(vector)
            energy += x * x
            current += x.lowHalf * instant.coefficients[k].lowHalf
            path += x * trajectory.coefficients[k]
        }
        let magnitude = max(0.001, sqrt(energy.lowHalf.sum()))
        let now = current.sum() / max(magnitude, 0.62 * instant.level)
        let recent = path.sum() / max(0.001, sqrt(energy.sum()), 0.62 * trajectory.level)
        // For an additional voice require a fresh patch with guide-scale
        // energy. A strong history alone may only select the primary pad.
        let attack = current.sum() / max(magnitude, (0.62 + 0.38 * locality) * instant.level)
        return (now + history * (recent - now), attack)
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
    // A gap on the line joining the centers proves that the polygons do
    // not overlap. Bounding circles can overlap even on adjacent desk pads.
    fileprivate func isSeparated(from other: Zone) -> Bool {
        let axis = other.center - center
        func project(_ p: Point) -> Double { p.x * axis.x + p.y * axis.y }
        guard let end = points.map(project).max(), let start = other.points.map(project).min() else {
            return false
        }
        return end < start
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
