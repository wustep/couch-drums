import XCTest
@testable import CouchDrumsCore

final class SurfaceTrialTests: XCTestCase {
    private let pair = Setup.tablePair
    private var pattern: GuidedPattern { GuidedPattern(pair: pair.zones[1], and: pair.zones[0])! }
    private var input: MicComparison? {
        let times = pattern.prompts.map(\.time)
        return MicComparison(pattern: pattern, usual: times, trial: times)
    }

    private func setup() throws -> Setup {
        var kit = pair
        kit.bleedRejection = false
        for i in 0..<2 {
            let signature = try XCTUnwrap(
                SurfaceSignature(samples: ModalImpacts.render(surface: i, seed: 123), rate: 48000))
            kit.zones[i].acoustic = try XCTUnwrap(SurfaceSignature.learn(Array(repeating: signature, count: 6)))
        }
        return kit
    }

    private func notes(_ errors: Set<Int>) -> [Hit] {
        pattern.prompts.enumerated().map { i, tap in
            guard errors.contains(i) else { return tap }
            return Hit(tap.time, pair.zones.first { $0.id != tap.zone }!.id, 85)
        }
    }

    private func trial(_ errors: Set<Int> = [0, 2, 3]) throws -> SurfaceTrial {
        let baseline = CheckReview(pattern: pattern, responses: notes(errors), elapsed: pattern.duration)
        return try XCTUnwrap(SurfaceTrial(report: baseline, setup: setup()))
    }

    private func decisions(_ camera: Set<Int>, _ assisted: Set<Int>) -> [SurfaceDecision] {
        let ids = pair.zones.map(\.id)
        return zip(notes(camera), notes(assisted)).map { a, b in
            SurfaceDecision(time: a.time, camera: [ids.firstIndex(of: a.zone)!], assisted: [ids.firstIndex(of: b.zone)!])
        }
    }

    func testOfferNeedsTwoErrorsOnACleanFinishedLearnedPair() throws {
        let kit = try setup()
        let valid = try trial([0, 1]).baseline
        for change in 0...6 {
            var other = kit
            switch change {
            case 0: other.useSurfaceAudio = true
            case 1: other.zones[0].acoustic = nil
            case 2: other.zones[1].cameraOnly = true
            case 3: other.ensemble = true
            case 4: other.lookAhead = 0.025
            case 5: other.trigger = .camera
            default: other.zones.append(Setup.starter.zones.last!)
            }
            XCTAssertNil(SurfaceTrial(report: valid, setup: other))
        }
        for taps in [notes([]), notes([1]), Array(notes([0, 1]).dropFirst()),
                     notes([0, 1]) + [Hit(pattern.duration - 1, pair.zones[0].id, 64)]] {
            let review = CheckReview(pattern: pattern, responses: taps, elapsed: pattern.duration)
            XCTAssertNil(SurfaceTrial(report: review, setup: kit))
        }
        let partial = CheckReview(pattern: pattern, responses: notes([0, 1]), elapsed: pattern.duration - 0.01)
        XCTAssertNil(SurfaceTrial(report: partial, setup: kit))
    }

    func testImprovementRequiresTwoSameStrikeFixesAndNoSpoiledChoiceOrWeakerPad() throws {
        func issue(_ camera: Set<Int>, _ assisted: Set<Int>, first: Set<Int> = [0, 2, 3]) throws -> SurfaceTrial.Issue? {
            let check = try trial(first)
            let result = try XCTUnwrap(check.compare(
                pattern: pattern, played: notes(assisted).reversed(), elapsed: pattern.duration, start: 0,
                decisions: decisions(camera, assisted), input: input))
            return check.issue(result)
        }
        XCTAssertNil(try issue([0, 2, 3], []))
        XCTAssertNil(try issue([0, 2, 5], [0]))
        XCTAssertEqual(try issue([], []), .unchanged)
        XCTAssertEqual(try issue([0], []), .oneFix)
        XCTAssertEqual(try issue([0, 2, 3], [5]), .spoiled)
        XCTAssertEqual(try issue([0, 2, 3, 4], [0, 2]), .weakPad)
        XCTAssertEqual(try issue([1, 3, 5], [1], first: [0, 2, 4]), .firstCheck)
        XCTAssertEqual(try issue([0, 1, 2, 3], [0, 1], first: [0, 1]), .firstCheck)
    }

    func testMissingSilentChordStaleOrUnrenderedDecisionIsIneligible() throws {
        let check = try trial()
        let routes = decisions([0, 1], [])
        func compare(_ choices: [SurfaceDecision], _ coverage: MicComparison?) -> PairRouteComparison? {
            check.compare(pattern: pattern, played: pattern.prompts, elapsed: pattern.duration,
                          start: 0, decisions: choices, input: coverage)
        }
        XCTAssertNotNil(compare(routes, input))
        XCTAssertNil(compare(routes, nil))
        XCTAssertNil(compare(Array(routes.dropFirst()), input))
        XCTAssertNil(compare(routes + [routes[0]], input))
        let t = routes[0].time
        for choice in [SurfaceDecision(time: t, camera: [], assisted: [1]),
                       SurfaceDecision(time: t, camera: [0, 1], assisted: [1]),
                       SurfaceDecision(time: t, camera: [0], assisted: []),
                       SurfaceDecision(time: t, camera: [0], assisted: [0, 1]),
                       SurfaceDecision(time: t, camera: [0], assisted: [0]),
                       SurfaceDecision(time: t, camera: [2], assisted: [1]),
                       SurfaceDecision(time: t.nextUp, camera: [0], assisted: [1])] {
            XCTAssertNil(compare([choice] + routes.dropFirst(), input))
        }
        let times = pattern.prompts.map(\.time)
        for invalid in [times + [pattern.duration - 0.00001], Array(times.dropLast()), [0.2] + times] {
            XCTAssertNil(compare(routes, MicComparison(pattern: pattern, usual: invalid, trial: invalid)))
            XCTAssertNil(compare(routes, MicComparison(pattern: pattern, usual: invalid, trial: times)))
        }
    }

    func testSavedRouteComparesBothWaysAndRetainsTies() throws {
        var kit = try setup()
        XCTAssertNil(PairAdjustment(setup: kit, earlierFrames: nil, pattern: pattern))
        kit.useSurfaceAudio = true
        let active = try XCTUnwrap(PairAdjustment(setup: kit, earlierFrames: nil, pattern: pattern))
        XCTAssertEqual(active, .surfaceAudio)
        XCTAssertNil(PairAdjustment(setup: kit, earlierFrames: 1, pattern: pattern))
        for (original, saved) in [([0, 1, 5], [7]), ([], [5, 7]), ([2, 3], [2, 3])] {
            let review = try XCTUnwrap(active.compare(
                setup: kit, pattern: pattern, played: notes(Set(saved)).reversed(), elapsed: pattern.duration,
                start: 0, ordinary: [], decisions: decisions(Set(original), Set(saved)), input: input))
            XCTAssertEqual(review.fixed, Set(original).subtracting(saved).count)
            XCTAssertEqual(review.spoiled, Set(saved).subtracting(original).count)
        }
        kit.zones[0].acoustic = nil
        XCTAssertNil(active.compare(setup: kit, pattern: pattern, played: notes([]), elapsed: pattern.duration,
                                    start: 0, ordinary: [], decisions: decisions([], []), input: input))
        XCTAssertNil(PairAdjustment(setup: kit, earlierFrames: nil, pattern: pattern))
    }

    func testSavedEarlierMotionNeedsCompleteAlignedPairAndMicEvents() throws {
        let review = try XCTUnwrap(PairAdjustment(setup: pair, earlierFrames: 3, pattern: pattern))
        XCTAssertEqual(review, .earlierMotion(3))
        for offset in [0, 4] {
            XCTAssertNil(PairAdjustment(setup: pair, earlierFrames: offset, pattern: pattern))
        }
        for exercise in [GuidedPattern(scrapeCheck: pair.zones[1], and: pair.zones[0])!,
                         GuidedPattern(alternating: pair.zones[1], and: pair.zones[0])!] {
            XCTAssertNil(PairAdjustment(setup: pair, earlierFrames: 3, pattern: exercise))
        }
        let assisted = notes([0, 1, 5])
        func compare(_ mic: MicComparison?, _ elapsed: Double, _ other: [Hit]) -> PairRouteComparison? {
            review.compare(setup: pair, pattern: pattern, played: assisted, elapsed: elapsed, start: 0,
                           ordinary: other, decisions: [], input: mic)
        }
        let other = notes([2, 5, 7])
        let tie = try XCTUnwrap(compare(input, pattern.duration, other))
        XCTAssertEqual(tie.fixed, 2)
        XCTAssertEqual(tie.spoiled, 2)
        XCTAssertEqual(tie.repeats.ordinary, 0)
        XCTAssertEqual(tie.repeats.candidate, 1)
        XCTAssertNil(compare(nil, pattern.duration, other))
        XCTAssertNil(compare(input, pattern.duration - 0.001, other))
        XCTAssertNil(compare(input, pattern.duration, Array(other.dropFirst())))
        let times = pattern.prompts.map(\.time)
        for changed in [times + [pattern.duration - 0.01], times.map { $0 + 0.001 }] {
            let mismatch = MicComparison(pattern: pattern, usual: changed, trial: changed)
            XCTAssertNil(compare(mismatch, pattern.duration, other))
            let offer = try trial()
            XCTAssertNil(offer.compare(pattern: pattern, played: assisted, elapsed: pattern.duration,
                                       start: 0, decisions: decisions([2, 5, 7], [0, 1, 5]), input: mismatch))
        }
    }

    func testSavedTimingCallbackKeepsAudibleChoicesAndRecoversOrdinaryOnBothBuffers() throws {
        var kit = pair
        kit.bleedRejection = false
        let p = pattern, rate = 48000.0, start = 45220.0
        let active = try XCTUnwrap(PairAdjustment(setup: kit, earlierFrames: 2, pattern: p))
        let ids = kit.zones.map(\.id)
        let hits = p.prompts.map { Int(($0.time * rate).rounded()) }
        for q in [64, 32] {
            let audio = DrumAudio()
            XCTAssertTrue(audio.configure(kit))
            audio.captureSurfaces(true)
            XCTAssertFalse(audio.beginPairReview(setup: kit, earlierFrames: 2, pattern: p, start: start))
            audio.captureSurfaces(false)
            XCTAssertTrue(audio.beginPairReview(setup: kit, earlierFrames: 2, pattern: p, start: start))
            var left = [Float](repeating: 0, count: q), right = left
            var pcm = [Float](repeating: 0, count: Int(p.duration * rate) + 1024)
            for i in hits { pcm[i] = 0.5 }
            var coverage: MicComparison?
            var played = [Hit](), ordinary = [Hit]()
            try pcm.withUnsafeBufferPointer { samples in
                for i in stride(from: 0, to: pcm.count, by: q) {
                    let time = start + Double(i) / rate
                    var focus: Focus?
                    if let k = hits.firstIndex(of: i) {
                        let target = try XCTUnwrap(ids.firstIndex(of: p.prompts[k].zone))
                        var history = PairMotionHistory()
                        let activePad = k == 7 ? 1 - target : target
                        for back in (0...3).reversed() {
                            let delivery = time - Double(back) * 0.032
                            history.append(capture: delivery - 0.01, delivery: delivery, side: activePad, reviewing: false)
                        }
                        focus = history.route(Focus([k < 3 ? 1 - target : target]), at: time, framesBack: 2)
                    }
                    audio.simulate(UnsafeBufferPointer(rebasing: samples[i..<(i + q)]), at: time,
                                   scene: focus, left: &left, right: &right)
                    if coverage == nil {
                        switch audio.pollMicComparison() {
                        case .complete(let result): coverage = result
                        case .invalid: throw CocoaError(.fileReadCorruptFile)
                        case .collecting: break
                        }
                    }
                    while let event = audio.poll() {
                        played.append(Hit(event.input - start, ids[event.zone], event.velocity))
                        ordinary.append(Hit(event.input - start, ids[event.originalPairZone ?? event.zone], event.velocity))
                    }
                }
            }
            let review = try XCTUnwrap(active.compare(setup: kit, pattern: p, played: played, elapsed: p.duration,
                                                       start: start, ordinary: ordinary, decisions: [], input: coverage))
            XCTAssertEqual(audio.dropped, 0)
            XCTAssertEqual(review.fixed, 3)
            XCTAssertEqual(review.spoiled, 1)
            XCTAssertEqual(played.map(\.zone), notes([7]).map(\.zone))
        }
    }

    func testRealAudioQueuesCompareAtImpactWithoutPlayingTheCameraAlternative() throws {
        for quantum in [64, 32] {
            try compareAudio(quantum, enabled: false)
            try compareAudio(quantum, enabled: true)
        }
    }

    private func compareAudio(_ quantum: Int, enabled: Bool) throws {
        let check = try trial()
        var kit = try setup()
        if enabled { kit.useSurfaceAudio = true }
        let audio = DrumAudio()
        let p = pattern, start = 89000.0, rate = 48000.0
        XCTAssertTrue(audio.configure(kit))
        XCTAssertFalse(audio.beginSurfaceComparison(setup: kit, pattern: p, start: start))
        audio.captureSurfaces(true)
        if enabled {
            XCTAssertTrue(audio.beginPairReview(setup: kit, earlierFrames: nil, pattern: p, start: start))
        } else {
            XCTAssertTrue(audio.beginSurfaceComparison(setup: kit, pattern: p, start: start))
        }
        var route = kit
        route.useSurfaceAudio = true
        var pcm = [Float](repeating: 0, count: Int(p.duration * rate) + 2048)
        let ids = kit.zones.map(\.id)
        let slots = p.prompts.map { Int(($0.time * rate).rounded()) }
        for (i, tap) in p.prompts.enumerated() {
            let side = try XCTUnwrap(ids.firstIndex(of: tap.zone))
            let wave = ModalImpacts.render(surface: side, seed: 123)
            pcm.replaceSubrange(slots[i]..<(slots[i] + wave.count), with: wave)
        }
        var left = [Float](repeating: 0, count: quantum), right = left
        var decisions = [SurfaceDecision](), played = [Hit]()
        var coverage: MicComparison?
        try pcm.withUnsafeBufferPointer { buffer in
            for i in stride(from: 0, to: pcm.count - quantum, by: quantum) {
                let time = start + Double(i) / rate
                if let k = slots.firstIndex(of: i) {
                    let side = try XCTUnwrap(ids.firstIndex(of: p.prompts[k].zone))
                    audio.focus(Focus([1 - side]), at: time - 0.003)
                    // An arriving picture inside the capture window must be ignored.
                    audio.focus(Focus([side], directContact: true), at: time + 0.002)
                }
                audio.simulate(UnsafeBufferPointer(rebasing: buffer[i..<(i + quantum)]),
                               at: time, scene: nil, left: &left, right: &right)
                audio.processSurfaces(route, now: time, learning: false,
                                      compare: { decisions.append($0) }) { _, _ in XCTFail() }
                if coverage == nil {
                    switch audio.pollMicComparison() {
                    case .complete(let result): coverage = result
                    case .invalid: throw CocoaError(.fileReadCorruptFile)
                    case .collecting: break
                    }
                }
                while let event = audio.poll() {
                    XCTAssertTrue(event.mic)
                    XCTAssertGreaterThan(event.latency, 0.005)
                    played.append(Hit(event.input - start, ids[event.zone], event.velocity))
                }
            }
        }
        XCTAssertEqual(audio.dropped, 0)
        XCTAssertEqual(played.map(\.zone), p.prompts.map(\.zone))
        let comparison = try XCTUnwrap(check.compare(pattern: p, played: played, elapsed: p.duration,
                                                     start: start, decisions: decisions, input: coverage))
        XCTAssertEqual(comparison.fixed, 8)
        XCTAssertEqual(comparison.spoiled, 0)
        XCTAssertNil(check.issue(comparison))
        if enabled {
            let active = try XCTUnwrap(PairAdjustment(setup: kit, earlierFrames: nil, pattern: p))
            XCTAssertEqual(active.compare(setup: kit, pattern: p, played: played, elapsed: p.duration,
                                          start: start, ordinary: [], decisions: decisions, input: coverage), comparison)
        }
        XCTAssertEqual(kit.useSurfaceAudio == true, enabled)
    }
}
