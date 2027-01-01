import DrumDSP
import XCTest

@testable import CouchDrumsCore

final class IsolationTests: XCTestCase {
    func testSplitKeepsChordsAndExtrasOnOneSide() throws {
        let refs = [Hit(0, "a", 12), Hit(1, "b", 20), Hit(1, "a", 30), Hit(1.04, "c", 55), Hit(2, "a", 10)]
        let split = try ChronologicalSplit(reference: refs.reversed())
        XCTAssertEqual(split.boundary, 1.02, accuracy: 1e-10)
        let hits = [refs[2], refs[1], Hit(split.boundary, "a", 55), Hit(7, "a", 2)]
        let dev = split.score(.dev, reference: refs, predicted: hits)
        XCTAssertEqual(dev.expected, 3)
        XCTAssertEqual(dev.chords().complete, 1)
        XCTAssertEqual(dev.detected, 2)
        let test = split.score(.validation, reference: refs, predicted: hits)
        XCTAssertEqual(test.expected, 2)
        XCTAssertEqual(test.matched, 1)
        XCTAssertEqual(test.correctZone, 0)
        XCTAssertEqual(test.extras.count, 1)
        XCTAssertEqual(test.detected + dev.detected, hits.count)
        let spanning = try ChronologicalSplit(reference: [refs[0], refs[1], refs[2], refs[4]])
        XCTAssertEqual(spanning.select([refs[1], refs[2]], .dev).count, 2)
        XCTAssertThrowsError(try ChronologicalSplit(reference: [refs[1], refs[2]]))
    }

    func testFixtureSplitCountsAndBoundary() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("eval/labels/couch-drums-labels.json")
        let labels = try JSONDecoder().decode([Hit].self, from: Data(contentsOf: url))
        let split = try ChronologicalSplit(reference: labels)
        XCTAssertEqual(split.select(labels, .dev).count, 314)
        XCTAssertEqual(split.select(labels, .validation).count, 210)
        XCTAssertEqual(split.boundary, 38.766667, accuracy: 0.000001)
    }

    func testSpectrumLevelAndLabelsCannotChooseADifferentZone() throws {
        // At every trigger the two waveforms cross threshold on the same
        // sample. Their spectrum, level and even the replay annotations differ.
        var replay = try Synthetic.scene(1, challenge: true)
        let samples = replay.mic.count
        let moments = Set(replay.session.labels.map { Int($0.time * replay.session.rate) })
        replay.speaker = []
        replay.session.labels = []
        func play(_ sharp: Bool, _ model: VisionModel) throws -> [Hit] {
            var data = replay
            if sharp { data.session.labels = [Hit(0.1, "unrelated", 17)] }
            data.mic = Array(repeating: 0, count: samples)
            for start in moments {
                for i in 0..<32 { data.mic[start + i] = sharp ? (i.isMultiple(of: 2) ? 0.8 : -0.8) : 0.12 }
            }
            var evaluation = Evaluation(delay: 0.05)
            evaluation.model = model
            return try evaluation.run(data).hits
        }
        for model in VisionModel.allCases {
            let low = try play(false, model)
            let high = try play(true, model)
            XCTAssertGreaterThan(low.count, 35)
            XCTAssertEqual(low.map(\.time), high.map(\.time))
            XCTAssertEqual(low.map(\.zone), high.map(\.zone))
            XCTAssertNotEqual(low.map(\.velocity), high.map(\.velocity))
        }
    }

    func testLiveChordSurvivesDifferentTimbresAndSoftFloors() {
        let dsp = cd_create()
        defer { cd_destroy(dsp) }
        func route(_ i: Int32, _ soft: Float) -> CDRoute {
            CDRoute(zone: i, sample: 2, level: 0.1, pan: 0, tuning: 0, soft: soft, hard: 1, curve: 1, damping: 0)
        }
        XCTAssertTrue(cd_scene(dsp, CDChord(a: route(2, 0), b: route(8, 0.4), c: route(-1, 0))))
        for k in 0...3 {
            var x = (0..<32).map { i -> Float in k == 1 ? (i.isMultiple(of: 2) ? 0.9 : -0.9) : 0.1 }
            let time = 1 + Double(k) * 0.15
            cd_input(dsp, &x, 32, time)
            var y = x
            cd_output(dsp, &x, &y, 32, time + 0.003)
            var hit = CDEvent()
            var selected: [Int32] = []
            while cd_poll(dsp, &hit) { selected.append(hit.zone) }
            XCTAssertEqual(selected, [2, 8])
        }
    }

    func testProjectionDisablesPredictionAtEveryAge() throws {
        let replay = try Synthetic.scene(1)
        let frames = replay.session.frameTimes.indices.prefix(100)
        for model in VisionModel.allCases {
            let a = MotionTracker(replay.session.setup)
            let b = MotionTracker(replay.session.setup)
            a.model = model
            b.model = model
            b.predict = false
            for i in frames {
                let frame = replay.frame(i)
                XCTAssertEqual(a.process(frame).scene, b.process(frame, lag: 0.08).scene)
            }
        }
    }
}
