import DrumDSP
import Foundation

public struct Point: Codable, Hashable, Sendable {
    public var x, y: Double
    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }
    public var clipped: Point { Point(min(1, max(0, x)), min(1, max(0, y))) }
    public static func + (a: Point, b: Point) -> Point { Point(a.x + b.x, a.y + b.y) }
    public static func - (a: Point, b: Point) -> Point { Point(a.x - b.x, a.y - b.y) }
    public static func * (a: Point, b: Double) -> Point { Point(a.x * b, a.y * b) }
    public var length: Double { hypot(x, y) }
}

public enum Instrument: String, Codable, CaseIterable, Sendable {
    case leftKick, rightKick, snare, rackTom, floorTom, hiHat, ride, crash1, crash2
    public var index: Int { Self.allCases.firstIndex(of: self)! }
    public var title: String {
        ["Left kick", "Right kick", "Snare", "Rack tom", "Floor tom", "Hi-hat", "Ride", "Crash 1", "Crash 2"][
            index]
    }
    public var note: UInt8 { [35, 36, 38, 48, 41, 42, 51, 49, 57][index] }
    public var isKick: Bool { self == .leftKick || self == .rightKick }
}

public enum Kit: String, CaseIterable, Codable, Sendable {
    case metal = "Metal"
    case acoustic = "Acoustic"
    case electronic = "Electronic"
    case felt = "Felt"
}
public enum Trigger: String, Codable, CaseIterable, Sendable {
    case fused = "Mic + camera"
    case camera = "Camera only"
}

/// How much independent movement a second or third voice needs in Ensemble.
public enum ChordResponse: String, Codable, CaseIterable, Sendable {
    case strict = "Strict"
    case balanced = "Balanced"
    case open = "Open"
}

public struct Calibration: Codable, Equatable, Sendable {
    public var soft: Float
    public var hard: Float
    public var curve: Float
    public init(soft: Float = 0.006, hard: Float = 0.68, curve: Float = 0.53) {
        self.soft = soft
        self.hard = hard
        self.curve = curve
    }
    public func velocity(_ peak: Float) -> Int { Int(cd_velocity(peak, soft, hard, curve)) }
}

public struct Zone: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var instrument: Instrument
    public var points: [Point]
    public var calibration = Calibration()
    public var cameraOnly = false
    public var visual: VisualProfile?
    public var acoustic: SurfaceSignature?
    /// Median first-5-ms level from six prompts. Independent of the optional router.
    public var guideRMS: Float?

    public mutating func forgetGuide() {
        visual = nil
        acoustic = nil
        guideRMS = nil
    }

    public init(id: String = UUID().uuidString, name: String, instrument: Instrument, points: [Point]) {
        self.id = id
        self.name = name
        self.instrument = instrument
        self.points = points
    }
    public var center: Point { points.reduce(Point(0, 0), +) * (1 / Double(max(1, points.count))) }

    // Even-odd fill with inclusive edges. Later zones win overlapping taps.
    public func contains(_ p: Point) -> Bool {
        guard points.count >= 3, var a = points.last else { return false }
        var inside = false
        for b in points {
            let ab = b - a
            let ap = p - a
            if abs(ab.x * ap.y - ab.y * ap.x) < 1e-10 && p.x >= min(a.x, b.x) && p.x <= max(a.x, b.x)
                && p.y >= min(a.y, b.y) && p.y <= max(a.y, b.y)
            {
                return true
            }
            if (a.y > p.y) != (b.y > p.y), p.x < a.x + ab.x * ap.y / ab.y { inside.toggle() }
            a = b
        }
        return inside
    }
}

extension [Zone] {
    /// The same pads in the same places, whatever else about them changed.
    public func hasSameOutlines(as other: [Zone]) -> Bool {
        count == other.count && zip(self, other).allSatisfy { $0.id == $1.id && $0.points == $1.points }
    }
    /// Make where the camera sees these pads their new home, along with what they learned.
    public func settled(at seen: [Zone]) -> [Zone] {
        // A corner cut off at the picture's edge shows less than the full shift.
        shifted(by: zip(self, moved(to: seen)).flatMap { old, new in zip(new.points, old.points).map { $0 - $1 } }
            .max { $0.length < $1.length } ?? Point(0, 0))
    }
    /// Every pad moved alike. What a pad learned is a place in the whole picture, so it has
    /// to come along. That takes a few milliseconds, so leave it out while a finger moves.
    public func shifted(by shift: Point, learned: Bool = true) -> [Zone] {
        // Two drags that cancel out leave a rounding error.
        guard shift.length > 1e-9 else { return self }
        return map { old in
            var pad = old
            let whole = old.points.map { $0 + shift }
            pad.points = whole.map(\.clipped)
            // Losing a corner is fine. A pad that is mostly out of view slides back inside,
            // or it would stay flat for good.
            if Self.area(pad.points) < 0.5 * Self.area(whole) {
                func inside(_ values: [Double]) -> Double {
                    Swift.max(0, -(values.min() ?? 0)) - Swift.max(0, (values.max() ?? 1) - 1)
                }
                let back = Point(inside(whole.map(\.x)), inside(whole.map(\.y)))
                pad.points = whole.map { ($0 + back).clipped }
            }
            if learned { pad.visual = pad.visual?.moved(by: shift) }
            return pad
        }
    }
    private static func area(_ points: [Point]) -> Double {
        guard let last = points.last else { return 0 }
        var twice = 0.0, a = last
        for b in points {
            twice += a.x * b.y - b.x * a.y
            a = b
        }
        return abs(twice) / 2
    }
    /// These pads, drawn where the camera last found them.
    public func moved(to other: [Zone]) -> [Zone] {
        guard map(\.id) == other.map(\.id) else { return self }
        return zip(self, other).map { pad, place in
            var pad = pad
            pad.points = place.points
            return pad
        }
    }
}

public struct Mix: Codable, Equatable, Sendable {
    public var instrument: Instrument
    public var level: Float = 0.85
    public var pan: Float = 0
    public var tuning: Float = 0
    /// Nil preserves the natural tail of older kits and imported samples.
    public var damping: Float?
    public var sample: String?
    public init(_ instrument: Instrument) { self.instrument = instrument }
}

public struct SoundSetting: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    public var kit: Kit
    public var channels: [String: Mix] = [:]
    public init(_ kit: Kit) {
        self.kit = kit
        name = kit.rawValue
    }
    public func mix(for zone: Zone) -> Mix { channels[zone.id] ?? Mix(zone.instrument) }
}

public struct Setup: Identifiable, Codable, Equatable, Sendable {
    public var version = 1
    public var id = UUID()
    public var name: String
    public var zones: [Zone]
    public var sounds = Kit.allCases.map(SoundSetting.init)
    public var activeSound = 0
    // Original imported files, keyed by UUID. A JSON export is self-contained.
    public var samples: [String: Data] = [:]
    public var trigger = Trigger.fused
    public var threshold: Float = 0.018
    public var retrigger: Double?
    public var rejectSpeaker: Bool?
    public var useSurfaceAudio: Bool?
    public var ensemble: Bool?
    public var chordResponse: ChordResponse?
    public var lookAhead = 0.0
    public var lag = 0.0
    #if os(macOS)
    public var bleedDelay = 0.047
    #else
    public var bleedDelay = 0.004
    #endif
    public var bleedGain: Float = 0.18
    public var anchor = true

    public init(name: String, zones: [Zone]) {
        self.name = name
        self.zones = zones
    }
    public var sound: SoundSetting { sounds[activeSound] }
    /// Keep saved setups intact until the player chooses an additional kit.
    public mutating func selectOrAddKit(_ kit: Kit) {
        if let index = sounds.firstIndex(where: { $0.kit == kit }) {
            activeSound = index
        } else {
            sounds.append(SoundSetting(kit))
            activeSound = sounds.count - 1
        }
    }

    /// Copies the sound in use, with every pad's mix, and switches to the copy.
    public mutating func duplicateSound() {
        var copy = sound
        copy.id = UUID()
        copy.name = SetupLibrary.freeName(sound.name, in: sounds.map(\.name))
        sounds.append(copy)
        activeSound = sounds.count - 1
    }
    /// Deletes the sound in use and switches to its neighbor. The last one stays.
    public mutating func deleteSound() {
        guard sounds.count > 1 else { return }
        let index = activeSound
        activeSound = 0
        sounds.remove(at: index)
        activeSound = min(index, sounds.count - 1)
        dropUnusedSamples()
    }
    /// Plays the same pad mixes on another kit. A name that only said which kit it was follows.
    public mutating func useKit(_ kit: Kit) {
        guard sound.kit != kit else { return }
        let old = sound.kit.rawValue
        if sound.name == old || (sound.name.hasPrefix(old + " ") && Int(sound.name.dropFirst(old.count + 1)) != nil) {
            sounds[activeSound].name = SetupLibrary.freeName(
                kit.rawValue, in: sounds.indices.filter { $0 != activeSound }.map { sounds[$0].name })
        }
        sounds[activeSound].kit = kit
    }
    /// Imported audio that no pad plays any more would still be saved and exported.
    public mutating func dropUnusedSamples() {
        let used = Set(sounds.flatMap { $0.channels.values.compactMap(\.sample) })
        if samples.contains(where: { !used.contains($0.key) }) { samples = samples.filter { used.contains($0.key) } }
    }

    public func zone(at p: Point) -> Zone? { zones.last { $0.contains(p) } }
    public func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try encoder.encode(self)
    }
    public static func read(_ data: Data) throws -> Setup {
        let s = try JSONDecoder().decode(Setup.self, from: data)
        try s.validate()
        return s
    }
    public func validate() throws {
        guard (0.012...0.18).contains(guardSeconds), version == 1, !zones.isEmpty, !name.isEmpty,
            sounds.indices.contains(activeSound),
            Set(zones.map(\.id)).count == zones.count, Set(sounds.map(\.id)).count == sounds.count,
            (0...0.15).contains(lookAhead), (0...0.5).contains(lag), (0...0.25).contains(bleedDelay),
            (0...2).contains(bleedGain), (0.0001...1).contains(threshold),
            zones.allSatisfy({ zone in
                (zone.guideRMS.map { $0 > 0 && $0 <= 1 } ?? true)
                    && (zone.acoustic?.valid ?? true) && (zone.visual?.valid ?? true) && !zone.id.isEmpty
                    && zone.points.count >= 3
                    && zone.points.allSatisfy { $0 == $0.clipped }
                    && zone.calibration.soft >= 0 && zone.calibration.hard > zone.calibration.soft
                    && zone.calibration.hard <= 1 && zone.calibration.hard >= zone.calibration.soft + 0.001
                    && (0.1...4).contains(zone.calibration.curve)
            }),
            sounds.allSatisfy({ sound in
                sound.channels.values.allSatisfy { mix in
                    (-24...24).contains(mix.tuning) && (0...2).contains(mix.level) && (-1...1).contains(mix.pan)
                        && (0...1).contains(mix.damping ?? 0)
                        && (mix.sample.map { samples[$0] != nil } ?? true)
                }
            })
        else { throw CocoaError(.fileReadCorruptFile) }
    }

    private static func pad(
        _ instrument: Instrument, _ x: Double, _ y: Double,
        _ w: Double, _ h: Double
    ) -> Zone {
        let points = [
            Point(-0.36, -0.5), Point(0.41, -0.5), Point(0.5, -0.28), Point(0.46, 0.38),
            Point(0.28, 0.5), Point(-0.42, 0.5), Point(-0.5, 0.27), Point(-0.48, -0.30),
        ]
        return Zone(
            id: instrument.rawValue, name: instrument.title, instrument: instrument,
            points: points.map { Point(x + $0.x * w, y + $0.y * h).clipped })
    }
    public static var couch: Setup {
        Setup(
            name: "Couch",
            zones: [
                pad(.leftKick, 0.266, 0.688, 0.047, 0.097), pad(.rightKick, 0.33, 0.803, 0.093, 0.103),
                pad(.snare, 0.432, 0.432, 0.124, 0.142), pad(.rackTom, 0.449, 0.196, 0.081, 0.14),
                pad(.floorTom, 0.54, 0.266, 0.095, 0.153), pad(.hiHat, 0.313, 0.201, 0.085, 0.14),
                pad(.ride, 0.574, 0.45, 0.103, 0.12), pad(.crash1, 0.431, 0.074, 0.082, 0.081),
                pad(.crash2, 0.65, 0.21, 0.117, 0.12),
            ])
    }
    /// Five separated areas for a single foot spot and four hand targets.
    /// This is a separate editable setup. The nine-pad kit stays intact.
    public static var starter: Setup {
        Setup(
            name: "Starter",
            zones: [
                pad(.rightKick, 0.303, 0.747, 0.17, 0.244),
                pad(.hiHat, 0.313, 0.201, 0.095, 0.16),
                pad(.rackTom, 0.442, 0.152, 0.104, 0.248),
                pad(.snare, 0.432, 0.432, 0.124, 0.142),
                pad(.floorTom, 0.606, 0.329, 0.21, 0.37),
            ])
    }
    public static var desk: Setup {
        Setup(
            name: "Tabletop",
            zones: [
                pad(.hiHat, 0.17, 0.34, 0.25, 0.27), pad(.rackTom, 0.5, 0.30, 0.27, 0.26),
                pad(.ride, 0.83, 0.34, 0.25, 0.27), pad(.snare, 0.31, 0.69, 0.35, 0.3),
                pad(.rightKick, 0.7, 0.69, 0.35, 0.3),
            ])
    }

    /// A front-facing pair with a gap down the middle of the table.
    public static var tablePair: Setup {
        Setup(name: "Table pair", zones: [
            pad(.hiHat, 0.26, 0.56, 0.44, 0.72),
            pad(.snare, 0.74, 0.56, 0.44, 0.72),
        ])
    }
}

public struct Hit: Codable, Equatable, Sendable {
    public var time: Double
    public var zone: String
    public var velocity: Int
    public init(_ time: Double, _ zone: String, _ velocity: Int) {
        self.time = time
        self.zone = zone
        self.velocity = velocity
    }
}
