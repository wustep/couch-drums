import Accelerate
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
    // At about 30 fps the template drops signed flow. Keep this frame's
    // raw motion weight and vertical flow available for local comparisons.
    private var vertical = [SIMD2<Float>]()
    // A guide can be reviewed with the pads in a different order.
    private var descending: String?
    private var sparse: Bool { temporalResolution < 0.001 }
    private(set) var vector = [Float]()

    /// Motion evidence for one calibration deadline. Never holds the
    /// locator's source frames, or a history that could include later taps.
    struct Observation: Sendable {
        let vector, density: [Float]
        let vertical: [SIMD2<Float>]
        let resolution: Float
        let lag: Double
        let descending: String?

        func classify(_ zones: [Zone], ensemble: ChordResponse?) -> [Int] {
            var frame = SceneMotion()
            frame.vector = vector
            frame.temporalResolution = resolution
            frame.descending = descending
            frame.vertical = vertical
            frame.locator = ImpactLocator(density: density)
            return frame.locate(zones, fallback: [], sources: LocalSource.learn(zones), lag: lag,
                                ensemble: ensemble).zones
        }
    }

    func observation(lag: Double) -> Observation? {
        guard !vector.isEmpty else { return nil }
        return Observation(vector: vector, density: locator.density, vertical: sparse ? vertical : [],
                           resolution: temporalResolution, lag: lag, descending: descending)
    }

    mutating func advance(_ frame: GrayFrame, previous: GrayFrame, exposure: Int, descending: String? = nil) {
        let dt = frame.time - previous.time
        guard dt > 0, dt <= 0.15 else {
            self = Self()
            return
        }
        self.descending = descending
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
        if sparse {
            if vertical.isEmpty { vertical = Array(repeating: .zero, count: n) }
            for i in 0..<n { vertical[i] = SIMD2(map[i], map[2 * n + i]) }
        }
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

    private typealias Proposal = (index: Int, rank: Float, local: Float, attack: Float, global: Float, source: Int)

    static func historyWeight(age: Float, locality: Float) -> Float {
        // Blend in two frames of approach, then fade the path once the
        // delivered frame itself is older than the motion accumulator.
        let decay = Float(motionDecay)
        return min(age * 30, decay / max(decay, age)) * locality
    }

    static func supportsPartner(attack: Float, local: Float, locality: Float, freshness: Float) -> Bool {
        // Always require an independent current attack. When the frame
        // is late, a coherent approach can corroborate a quieter attack.
        attack > 0.40 + 0.24 * (1 - locality) && max(attack, local) > 0.40 + 0.24 * (1 - freshness)
    }

    func locate(
        _ zones: [Zone], fallback: [Int], sources: [LocalSource], lag: Double,
        ensemble: ChordResponse? = nil, reboundStart: Double? = nil
    ) -> Focus {
        guard sources.count >= 2, vector.count == Self.width else { return Focus(fallback) }
        let locality = temporalResolution
        // A late frame can catch the pause between lift and descent. Fade in
        // the preceding movement over two 60 Hz frames. At low frame rates
        // there is little directional information, so retain the contact prior.
        let age = Float(max(0, lag))
        let history = Self.historyWeight(age: age, locality: locality)
        let prior = (0.56 - 0.34 * locality) / (1 + age / 0.03)
        var proposals = [Proposal]()
        for (slot, source) in sources.enumerated() {
            let i = source.index
            let global = zones[i].visual!.similarity(vector)
            let score = source.score(vector, history: history, locality: locality)
            let rank = global + prior * locator.support(zones[i]) + 1.6 * locality * score.local
            proposals.append((i, rank, score.local, score.attack, global, slot))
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
        var evidence = Dictionary(uniqueKeysWithValues: proposals.map { ($0.index, $0.rank) })
        if let ensemble {
            let chord = separate(proposals, zones: zones, response: ensemble, freshness: freshness)
            return Focus(chord, evidence: evidence)
        }
        for next in proposals.dropFirst() {
            let candidate = zones[next.index]
            // A single broad motion can match several overlapping guides.
            // Require a separately localized peak for each additional voice.
            guard next.global > 0.1,
                Self.supportsPartner(attack: next.attack, local: next.local, locality: locality, freshness: freshness),
                result.allSatisfy({ zones[$0].canPair(with: candidate) })
            else { continue }
            result.append(next.index)
            if result.count == 3 { break }
        }
        // A descending hand can look just like its rising neighbor at low
        // cadence. Only break a single-pad tie between disjoint guides that
        // resemble each other. Leave chords and acoustic evidence intact.
        if sparse && result.count == 1 {
            let leading = sources[first.source]
            let direction = leading.direction(vertical)
            var best = first.rank
            for next in proposals.dropFirst() {
                guard next.global > 0.12, zones[first.index].isSeparated(from: zones[next.index])
                else { continue }
                let delta = sources[next.source].direction(vertical) - direction
                let rank = next.rank + prior * leading.similarity[next.source] * delta
                if rank > best {
                    best = rank
                    result[0] = next.index
                }
            }
        }
        // Trust a longer stroke only when the two guides are too similar
        // for a chord and the player demonstrated this motion on the pad.
        if let descending, result.count == 1, zones.count == 2,
            sources[0].similarity[1] >= Zone.chordSimilarityLimit,
            zones[0].isSeparated(from: zones[1], allowSharedEdge: true),
            let pad = zones.firstIndex(where: { $0.id == descending }), pad != result[0],
            zones[pad].visual?.descent == .confirmed, zones[1 - pad].visual?.descent != .contradicted
        {
            let rebound = reboundStart.map { Focus.Rebound(start: $0, fallback: result[0], evidence: evidence) }
            // The raw rank predates the rebound check. Remove its advantage
            // for the rejected pad. A distinct acoustic attack can still
            // decide a tie, including in favor of the original pad.
            evidence[pad] = first.rank
            return Focus([pad], evidence: evidence, rebound: rebound)
        }
        return Focus(result, evidence: evidence)
    }

    /// Greedy nonnegative matching pursuit. Preserve the primary, then ask
    /// how much of the current frame each additional guide can explain after
    /// removing the selected gestures. History can rank the first voice but
    /// cannot supply the energy for a chord. No future frames are consulted.
    private func separate(
        _ proposals: [Proposal], zones: [Zone], response: ChordResponse, freshness: Float
    ) -> [Int] {
        // Instantaneous magnitude and x/y flow only. A change in lighting
        // polarity must not turn an otherwise identical tap into a new voice.
        let count = 3 * Self.cells
        func dot(_ a: [Float], _ b: [Float]) -> Float {
            var sum: Float = 0
            vDSP_dotpr(a, 1, b, 1, &sum, vDSP_Length(count))
            return sum
        }
        let floor: Float
        switch response {
        case .strict: floor = 0.42
        case .balanced: floor = 0.30
        case .open: floor = 0.22
        }
        let minimum = floor + 0.20 * (1 - freshness)
        var remaining = Array(vector.prefix(count))
        var result = [proposals[0].index]
        while result.count < 3 {
            let selected = zones[result[result.count - 1]].visual!.template
            let power = dot(selected, selected)
            guard power > 1e-6 else { break }
            let gain = max(0, dot(remaining, selected) / power)
            for i in remaining.indices { remaining[i] -= gain * selected[i] }
            let length = sqrt(dot(remaining, remaining))
            guard length > 0.001 else { break }
            var best: (index: Int, strength: Float)?
            for candidate in proposals.dropFirst() {
                let zone = zones[candidate.index]
                guard candidate.attack > minimum, candidate.global > 0.1,
                    !result.contains(candidate.index), result.allSatisfy({ zones[$0].canPair(with: zone) }),
                    let motion = zone.visual
                else { continue }
                let norm = sqrt(dot(motion.template, motion.template))
                guard norm > 0.001 else { continue }
                // Very quiet residuals can be perfectly aligned. Compare
                // them against a guide-scale energy floor as well.
                let typical = norm * (motion.typicalLevel ?? 1)
                let fit = dot(remaining, motion.template) / (norm * max(length, 0.62 * typical))
                guard fit > minimum * 0.5 else { continue }
                let strength = fit * candidate.attack
                if strength > (best?.strength ?? 0) { best = (candidate.index, strength) }
            }
            guard let best else { break }
            result.append(best.index)
        }
        return result
    }
}

/// Two views of each guided patch. The instantaneous one can corroborate
/// another voice. The longer one helps rank pads even during a reversal.
/// Both use the same persisted scene vector, including pre-R12 guides.
struct LocalSource {
    let index: Int
    private let cells: [Cell]
    private let instant, trajectory: Filter
    private let region: [Int]
    private let guideMass: Float
    fileprivate let similarity: [Float]

    fileprivate func direction(_ motion: [SIMD2<Float>]) -> Float {
        var total = SIMD2<Float>.zero
        for i in region { total += motion[i] }
        // Apply the same quiet-patch floor as the instantaneous detector.
        return total.y / max(1, total.x, 0.62 * guideMass)
    }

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
        // Only complete scene guides enter learn(). Cache in geometric
        // source order, independent of the user's zone numbering.
        let profile = zone.visual!
        let level = profile.typicalLevel ?? 1
        similarity = ids.map { max(0, min(1, profile.similarity(zones[$0].visual!.template))) }
        region = (0..<SceneMotion.cells).filter { i in
            zone.contains(Point(
                (Double(i % SceneMotion.columns) + 0.5) / Double(SceneMotion.columns),
                (Double(i / SceneMotion.columns) + 0.5) / Double(SceneMotion.rows)))
        }
        // Estimate typical raw weight from the saved low-rate brightness
        // channel, 0.45 * weight^(3/4) / 6. No stored guide format changes.
        guideMass = region.reduce(Float.zero) { sum, i in
            sum + powf(max(0, profile.template[i] * level * 6 / 0.45), 4.0 / 3.0)
        }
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
    private var observations = [SceneMotion.Observation]()
    private var last = -Double.infinity
    public init() {}
    public private(set) var count = 0
    public var complete: Bool { count == 6 }
    /// Accepted microphone taps that also supplied a usable scene vector.
    public var motionCount: Int { motion.count }
    public mutating func observe(time: Double, signature: SurfaceSignature?, vector: [Float]?) {
        guard !complete, time - last > 0.20 else { return }
        last = time
        count += 1
        if let signature { sound.append(signature) }
        if let vector, VisualProfile(examples: [vector])?.isScene == true { motion.append(vector) }
    }
    public mutating func observe(time: Double, signature: SurfaceSignature?, camera: LiveAnalyzer, deadline: Double) {
        let sample = camera.sample(at: deadline)
        let previous = motion.count
        observe(time: time, signature: signature, vector: sample?.vector)
        if motion.count > previous, let observation = sample?.observation { observations.append(observation) }
    }

    /// A hand might descend silently on the other pad. Any such vote
    /// during calibration vetoes the correction. Withhold the reviewed
    /// observation from both the template and this decision.
    private func profile(for id: String, excluding held: Int? = nil) -> VisualProfile? {
        var examples = motion
        if let held { examples.remove(at: held) }
        guard examples.count >= 3, var profile = VisualProfile(examples: examples) else { return nil }
        if motion.count == observations.count {
            for i in observations.indices where i != held {
                guard let down = observations[i].descending else { continue }
                if down != id {
                    profile.descent = .contradicted
                    break
                }
                profile.descent = .confirmed
            }
        }
        return profile
    }

    /// Compare each camera example to a guide learned without that example.
    /// A single shared motion winning two or more voices is inconclusive.
    public func review(in setup: Setup, index: Int) -> GuideReview? {
        guard complete, setup.zones.indices.contains(index), !setup.zones[index].cameraOnly,
              observations.count == motion.count, motion.count >= 4,
              setup.zones.indices.contains(where: {
                  $0 != index && !setup.zones[$0].cameraOnly && setup.zones[$0].visual?.isScene == true
              })
        else { return nil }
        let response = setup.ensemble == true && setup.trigger == .fused ? setup.chordResponse ?? .balanced : nil
        var results = [String?]()
        var zones = setup.zones
        for i in observations.indices {
            guard let held = profile(for: zones[index].id, excluding: i) else { return nil }
            zones[index].visual = held
            let voices = observations[i].classify(zones, ensemble: response)
            results.append(voices.count == 1 ? zones[voices[0]].id : nil)
        }
        return GuideReview(target: zones[index].id, results: results)
    }
    /// A complete mic count does not guarantee a usable camera profile.
    /// Reject the whole retake to avoid mixing a new sound with old motion.
    @discardableResult
    public func relearn(_ target: inout Zone) -> Bool {
        guard complete else { return false }
        var candidate = target
        apply(to: &candidate)
        guard target.visual?.isScene != true || candidate.visual?.isScene == true else { return false }
        target = candidate
        return true
    }

    public func apply(to target: inout Zone) {
        guard complete else { return }
        // Give a single clipped tap or a quiet brush no leverage over the floor.
        let levels = sound.compactMap(\.attackRMS).sorted()
        target.guideRMS = levels.count == 6 ? (levels[2] + levels[3]) / 2 : nil
        target.acoustic = SurfaceSignature.learn(sound)
        target.visual = profile(for: target.id)
    }
}

extension Zone {
    fileprivate static let chordSimilarityLimit: Float = 0.68

    fileprivate func canPair(with other: Zone) -> Bool {
        guard !cameraOnly, !other.cameraOnly, let a = visual, a.isScene, let b = other.visual, b.isScene
        else { return false }
        return isSeparated(from: other) && a.similarity(b.template) < Self.chordSimilarityLimit
    }

    // A gap between projections proves separation even if the bounding
    // circles overlap. Two regions can abut for a single directional vote,
    // while chord detection and adjacent-frame ranking still need a gap.
    fileprivate func isSeparated(from other: Zone, allowSharedEdge: Bool = false) -> Bool {
        let axis = other.center - center
        func project(_ p: Point) -> Double { p.x * axis.x + p.y * axis.y }
        guard let end = points.map(project).max(), let start = other.points.map(project).min() else {
            return false
        }
        return allowSharedEdge ? axis.length > 0 && end <= start : end < start
    }
}

extension Setup {
    /// Use the same geometry and profile check as the live camera matcher.
    public func chordPartners(for index: Int) -> [String] {
        guard zones.indices.contains(index) else { return [] }
        return zones.filter { zones[index].canPair(with: $0) }.map(\.name)
    }

    /// Recompute after each guide so the second zone can explain a collision
    /// with the first. Only compare physical targets in this camera view.
    /// Leave out `sound` where surface audio is off and its advice has no use.
    public func guidance(for index: Int, sound: Bool = true) -> [String] {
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
        if sound, let profile = zone.acoustic,
            let other = others.first(where: {
                guard let sample = $0.acoustic else { return false }
                return !profile.distinguishable(from: sample)
            })
        {
            tips.append("Sounds like \(other.name). Use a different surface or leave surface audio off.")
        }
        return tips
    }
}
