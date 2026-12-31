import XCTest

@testable import CouchDrumsCore

final class SceneTests: XCTestCase {
    func testDefaultIgnoresInstrumentNameIDAndOrderWithOrWithoutGuide() throws {
        let take = try Synthetic.scene(2, challenge: true)
        var kit = take.session.setup
        for trained in [false, true] {
            if trained {
                for i in kit.zones.indices {
                    var sample = [Float](repeating: 0, count: SceneMotion.width)
                    sample[i * 32] = 1
                    kit.zones[i].visual = try XCTUnwrap(VisualProfile(examples: [sample]))
                }
            }
            var shuffled = kit
            shuffled.zones.reverse()
            for i in shuffled.zones.indices {
                shuffled.zones[i].name = "Kit \(i)"
                shuffled.zones[i].id = "New \(i)"
                shuffled.zones[i].instrument = i.isMultiple(of: 2) ? .leftKick : .crash2
            }
            let a = MotionTracker(kit)
            let b = MotionTracker(shuffled)
            for i in 0..<180 {
                var f = take.frame(i)
                if trained {
                    // Broad movement exercises the setup-local template branch too.
                    var pixels = f.pixels
                    for j in 0..<9600 { pixels[j] = UInt8(truncatingIfNeeded: i * 21 + j * 13) }
                    f = GrayFrame(width: f.width, height: f.height, pixels: pixels, time: f.time)
                }
                let lag = [0.0, 0.03, 0.05, 0.08][(i / 30) % 4]
                let x = a.process(f, lag: lag)
                let y = b.process(f, lag: lag)
                XCTAssertEqual(x.focus.map { kit.zones[$0].center }, y.focus.map { shuffled.zones[$0].center })
                XCTAssertEqual(
                    x.strikes.map { kit.zones[$0.zone].center }, y.strikes.map { shuffled.zones[$0.zone].center })
                XCTAssertEqual(x.strikes.map(\.velocity), y.strikes.map(\.velocity))
                XCTAssertEqual(x.scene.directContact, y.scene.directContact)
                XCTAssertTrue(a.descriptors.isEmpty)
            }
        }
    }

    func testCalibrationStopsAfterSixAndNeverInfersMotionFromSound() throws {
        var guide = SurfaceGuide()
        let wave = ModalImpacts.render(surface: 1, seed: 233)
        let sound = try XCTUnwrap(SurfaceSignature(samples: wave, rate: 48000))
        var pad = Setup.desk.zones[0]
        for i in 0..<5 {
            guide.observe(time: Double(i), signature: sound, vector: nil)
            guide.observe(time: Double(i) + 0.06, signature: sound, vector: nil)
        }
        guide.apply(to: &pad)
        XCTAssertEqual(guide.count, 5)
        XCTAssertNil(pad.acoustic)
        guide.observe(time: 5, signature: sound, vector: nil)
        guide.observe(time: 6, signature: sound, vector: nil)
        guide.apply(to: &pad)
        XCTAssertEqual(guide.count, 6)
        XCTAssertNotNil(pad.acoustic)
        XCTAssertNil(pad.visual)
        XCTAssertTrue(guide.complete)
    }

    func testSceneProfilesAreLocalCausalAndExcludeCameraOnlyZones() throws {
        var kit = Setup.desk
        let camera = LiveAnalyzer(kit)
        camera.collect(0)
        func feed(_ i: Int) {
            var pixels = [UInt8](repeating: 10, count: 160 * 90)
            if i == 1 { for y in 15..<70 { for x in 6..<60 { pixels[y * 160 + x] = 220 } } }
            let f = GrayFrame(width: 160, height: 90, pixels: pixels, time: Double(i) / 30)
            _ = camera.analyze(f, arrival: f.time + 0.05)
        }
        feed(0)
        feed(1)
        XCTAssertNil(camera.example(at: 0.08))
        let v = try XCTUnwrap(camera.example(at: 0.09))
        XCTAssertEqual(v.count, SceneMotion.width)
        XCTAssertNil(camera.example(at: 0.3))
        let sample = try XCTUnwrap(
            SurfaceSignature(samples: ModalImpacts.render(surface: 2, seed: 1), rate: 48000))
        var guide = SurfaceGuide()
        for i in 0..<6 { guide.observe(time: Double(i), signature: sample, vector: v) }
        guide.apply(to: &kit.zones[1])
        kit.zones[0].visual = VisualProfile(examples: [Array(v.reversed())])
        XCTAssertEqual(try Setup.read(kit.json()), kit)
        func choose(_ setup: Setup) -> [Int] {
            let tracker = MotionTracker(setup)
            let blank = [UInt8](repeating: 10, count: 160 * 90)
            var changed = blank
            for y in 15..<70 { for x in 6..<60 { changed[y * 160 + x] = 220 } }
            _ = tracker.process(GrayFrame(width: 160, height: 90, pixels: blank, time: 0))
            return tracker.process(GrayFrame(width: 160, height: 90, pixels: changed, time: 1.0 / 30)).focus
        }
        XCTAssertEqual(choose(kit), [1])
        kit.zones[1].cameraOnly = true
        XCTAssertFalse(choose(kit).contains(1))
        kit.zones[1].cameraOnly = false
        kit.zones[1].visual = VisualProfile(examples: [[Float](repeating: 1, count: VisualProfile.width)])
        XCTAssertEqual(choose(kit), choose(.desk))
    }

    func testSingleSurfaceTemplateCannotEraseSeparatedContacts() {
        var kit = Setup.desk
        kit.anchor = false
        let sample = [Float](repeating: 1, count: SceneMotion.width)
        for i in kit.zones.indices { kit.zones[i].visual = VisualProfile(examples: [sample]) }
        let tracker = MotionTracker(kit)
        var pixels = [UInt8](repeating: 10, count: 200 * 100)
        func frame(_ t: Double) -> GrayFrame {
            GrayFrame(width: 200, height: 100, pixels: pixels, time: t)
        }
        _ = tracker.process(frame(0))
        // Motion outside the pads makes the foreground too large to isolate.
        for i in 0..<1600 { pixels[i] = 170 }
        for x in [62, 140] { for y in 60...70 { for dx in -4...4 { pixels[200 * y + x + dx] = 225 } } }
        XCTAssertEqual(Set(tracker.process(frame(0.02)).focus), [3, 4])
    }

    // These patches use the same 60 Hz scene vector as LiveAnalyzer. Two
    // disjoint guided pads and one untrained one share a single instrument.
    private func gesture(_ frames: [[Int]]) -> SceneMotion {
        var scene = SceneMotion()
        func frame(_ pads: [Int], _ time: Double) -> GrayFrame {
            var pixels = [UInt8](repeating: 40, count: 160 * 96)
            for pad in pads {
                let x = [27, 80, 133][pad]
                for row in 28..<38 {
                    for col in (x - 4)..<(x + 4) { pixels[row * 160 + col] = 215 }
                }
            }
            return GrayFrame(width: 160, height: 96, pixels: pixels, time: time)
        }
        var previous = frame([], 0)
        for (i, pads) in frames.enumerated() {
            let current = frame(pads, Double(i + 1) / 60)
            scene.advance(current, previous: previous, exposure: 0)
            previous = current
        }
        return scene
    }

    private func partialKit(paused: Bool) throws -> [Zone] {
        var zones = Array(Setup.desk.zones.prefix(3))
        for i in zones.indices {
            zones[i].instrument = .snare
            guard i != 2 else { continue }
            let example = gesture(paused ? [[i], [i]] : [[i]]).vector
            zones[i].visual = try XCTUnwrap(VisualProfile(examples: Array(repeating: example, count: 6)))
        }
        return zones
    }

    func testExpiredTrajectoryLosesWeightAndRequiresIndependentAttack() {
        XCTAssertEqual(SceneMotion.historyWeight(age: 0, locality: 1), 0)
        XCTAssertEqual(SceneMotion.historyWeight(age: 1 / 60, locality: 1), 0.5, accuracy: 0.001)
        XCTAssertEqual(SceneMotion.historyWeight(age: 0.05, locality: 1), 1)
        XCTAssertEqual(SceneMotion.historyWeight(age: 0.104, locality: 1), 0.5, accuracy: 0.001)
        XCTAssertEqual(SceneMotion.historyWeight(age: 0.08, locality: 0), 0)
        func eligible(_ attack: Float, _ approach: Float, locality: Float = 1) -> Bool {
            SceneMotion.supportsPartner(attack: attack, local: approach, locality: locality, freshness: 0.5 * locality)
        }
        XCTAssertFalse(eligible(0, 1))
        XCTAssertFalse(eligible(0.39, 1))
        XCTAssertFalse(eligible(0.46, 0.45))
        XCTAssertTrue(eligible(0.46, 0.6))
        XCTAssertTrue(eligible(0.6, 0))
        XCTAssertFalse(eligible(0.46, 1, locality: 0))
    }

    func testLateFrameCanRankAPausedStrokeButCannotAddItToAChord() throws {
        let zones = try partialKit(paused: true)
        let sources = LocalSource.learn(zones)
        let paused = gesture([[0], [0]])
        // The last difference is zero. Only the earlier movement distinguishes
        // the pads. Neither a missing frame nor a camera gap may supply it.
        XCTAssertEqual(paused.match(zones, fallback: [2]), [2])
        for age in [0.03, 0.05, 0.08] {
            XCTAssertEqual(paused.locate(zones, fallback: [2], sources: sources, lag: age).zones, [0])
            let both = gesture([[0, 1], [0, 1]])
            XCTAssertEqual(both.locate(zones, fallback: [2], sources: sources, lag: age).zones.count, 1)
        }
        var afterGap = paused
        let blank = [UInt8](repeating: 40, count: 160 * 96)
        afterGap.advance(
            GrayFrame(width: 160, height: 96, pixels: blank, time: 1),
            previous: GrayFrame(width: 160, height: 96, pixels: blank, time: 0), exposure: 0)
        XCTAssertEqual(afterGap.locate(zones, fallback: [2], sources: sources, lag: 0.05).zones, [2])
    }

    func testPartialGuideRequiresPositiveEvidenceToOverruleARegionalGuess() throws {
        var zones = try partialKit(paused: false)
        XCTAssertEqual(gesture([[]]).match(zones, fallback: [2]), [2])
        XCTAssertEqual(gesture([[2]]).match(zones, fallback: [2]), [2])
        XCTAssertEqual(gesture([[0]]).match(zones, fallback: [2]), [0])
        XCTAssertEqual(Set(gesture([[0, 1]]).match(zones, fallback: [2])), [0, 1])
        var overlap = zones
        overlap[1].points = zones[0].points
        XCTAssertEqual(gesture([[0, 1]]).match(overlap, fallback: [0]).count, 1)
        zones[0].cameraOnly = true
        XCTAssertEqual(gesture([[0]]).match(zones, fallback: [2]), [2])
    }

    func testChordNeedsFreshLocalEnergyAndIsIndependentOfSurfacePolarity() throws {
        let zones = try partialKit(paused: false)
        let source = try XCTUnwrap(LocalSource.learn(zones).first)
        var sample = gesture([[0]]).vector
        let n = SceneMotion.cells
        let a = source.score(sample, history: 0, locality: 1)
        XCTAssertGreaterThan(a.attack, 0.8)
        for k in (7 * n)..<(8 * n) { sample[k] = -sample[k] }
        let reversed = source.score(sample, history: 0, locality: 1)
        XCTAssertEqual(reversed.attack, a.attack, accuracy: 0.0001)
        let weak = source.score(sample.map { $0 * 0.3 }, history: 0, locality: 1)
        XCTAssertLessThan(weak.attack, 0.4)
        XCTAssertGreaterThan(weak.local, weak.attack)
    }

    func testRoomDetectorRejectsSlowHandlingAndResonanceButRearms() {
        var detector = OnsetDetector()
        func block(_ i: Int, _ pcm: [Float]) -> Onset? {
            pcm.withUnsafeBufferPointer { detector.process($0, time: Double(i) / 1500, rate: 96000) }
        }
        XCTAssertNil(block(0, (0..<64).map { Float($0) * 0.0005 }))
        let silence = [Float](repeating: 0, count: 64)
        for i in 1...120 { XCTAssertNil(block(i, silence)) }
        func impulse(_ level: Float) -> [Float] { [level] + silence.dropLast() }
        XCTAssertNotNil(block(121, impulse(0.75)))
        for i in 122...212 { XCTAssertNil(block(i, silence)) }
        XCTAssertNil(block(213, impulse(0.08)))
        for i in 214...236 { XCTAssertNil(block(i, silence)) }
        XCTAssertNotNil(block(237, impulse(0.62)))
    }
}
