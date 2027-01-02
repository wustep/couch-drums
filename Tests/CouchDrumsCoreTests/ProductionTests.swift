import DrumDSP
import XCTest

@testable import CouchDrumsCore

final class ProductionTests: XCTestCase {
    func testPersistLocalPreferencesAndRecoverInvalidValues() throws {
        var p = StudioPreferences()
        p.cameraID = "Continuity"
        p.inputUID = "desk-mic"
        p.outputUID = "speakers"
        p.mirrored = true
        p.overlays = false
        p.master = 0.7
        p.bpm = 257
        p.countIn = true
        for q in StudioPreferences.buffers {
            p.buffer = q
            XCTAssertEqual(StudioPreferences.restore(try JSONEncoder().encode(p)), p)
        }
        let original = p
        p.bpm = 0
        XCTAssertEqual(StudioPreferences.restore(try JSONEncoder().encode(p)), StudioPreferences())
        XCTAssertEqual(StudioPreferences.restore(Data([0, 255])), StudioPreferences())
        XCTAssertFalse(p.routeDiffers(from: original))
        p.outputUID = ""
        XCTAssertTrue(p.routeDiffers(from: original))
        p.bpm = 100
        p.buffer = 512
        XCTAssertEqual(StudioPreferences.restore(try JSONEncoder().encode(p)), StudioPreferences())
    }

    func testOldSetupsAndResetPreserveUserContent() throws {
        var setup = try Setup.read(Setup.desk.json())
        XCTAssertEqual(setup.guardSeconds, 0.016)
        XCTAssertTrue(setup.bleedRejection)
        setup.guardSeconds = 0.128
        setup.bleedRejection = false
        setup.zones[0].cameraOnly = true
        setup.zones[1].calibration.curve = 2
        setup.sensitivity = 0.73
        XCTAssertEqual(setup.sensitivity, 0.73, accuracy: 0.00001)
        setup.sounds[0].name = "My kit"
        let custom = try Setup.read(setup.json())
        XCTAssertFalse(custom.bleedRejection)
        XCTAssertEqual(custom.guardSeconds, 0.128)
        setup.resetControls()
        XCTAssertEqual(setup.sounds, custom.sounds)
        XCTAssertEqual(setup.zones.map(\.points), custom.zones.map(\.points))
        XCTAssertEqual(setup.zones[1].calibration, Calibration())
        XCTAssertTrue(setup.bleedRejection)
        setup.retrigger = 4
        XCTAssertThrowsError(try setup.validate())
    }

    func testPermissionsMicFallbackAndDeviceRemoval() {
        for trigger in Trigger.allCases {
            for mic in [true, false] {
                XCTAssertEqual(CapturePlan.resolve(video: false, mic: mic, requested: trigger), .pads)
                XCTAssertEqual(
                    CapturePlan.resolve(video: true, mic: mic, requested: trigger),
                    mic && trigger == .fused ? .fused : .camera)
            }
        }
        let available = [SoundDevice(id: "a", title: "Mic", object: 17)]
        XCTAssertEqual(SoundDevice.resolve(uid: "", available: available, system: 21), 21)
        XCTAssertEqual(SoundDevice.resolve(uid: "a", available: available, system: 21), 17)
        XCTAssertNil(SoundDevice.resolve(uid: "a", available: [], system: 21))
        XCTAssertNil(SoundDevice.resolve(uid: "", available: available, system: 0))
    }

    func testQuickCalibrationAndRetriggerGuard() throws {
        var taps = PadCalibration()
        XCTAssertNil(taps.observe(.nan))
        for f: Float in [0.05, 0.07, 0.7] { XCTAssertNil(taps.observe(f)) }
        let curve = try XCTUnwrap(taps.observe(0.6))
        XCTAssertEqual(curve.soft, 0.0275, accuracy: 0.0001)
        XCTAssertEqual(curve.hard, 0.756, accuracy: 0.0001)
        XCTAssertNil(taps.observe(0.9))
        for guardTime in [0.02, 0.12] {
            var detector = OnsetDetector(refractory: guardTime)
            let samples = [Float](repeating: 0.35, count: 32)
            func trigger(_ t: Double) -> Bool {
                samples.withUnsafeBufferPointer { detector.process($0, time: t, rate: 48000) != nil }
            }
            XCTAssertTrue(trigger(1.0))
            XCTAssertEqual(trigger(1.06), guardTime < 0.06)
            XCTAssertTrue(trigger(1.19))
        }
    }

    func testReleaseDecisionsAndBlindExperimentalModel() throws {
        XCTAssertEqual(VisionModel.selected, .automatic)
        let lags = [0, 0.03, 0.05, 0.08]
        XCTAssertEqual(
            lags.map { VisionModel.round4.resolved(horizon: $0) },
            [.conservative, .temporal, .temporal, .conservative])
        for model in VisionModel.allCases where model != .round4 {
            XCTAssertTrue(lags.allSatisfy { model.resolved(horizon: $0) == model })
        }
        let x = Array(repeating: 0.0, count: 1 + 24 * MotionWeights.offsets.count)
        for i in MotionWeights.horizons.indices {
            let p = ContactForest.probability(x, horizon: i)
            XCTAssertTrue(p > 0 && p < 1)
        }
        let raw = [Array(0..<16).map(Double.init)]
        let prepared = try XCTUnwrap(ContactForest.features(raw).first)
        XCTAssertEqual(prepared.count, 24)
        XCTAssertEqual(prepared[7], 6)
        XCTAssertEqual(prepared[9], 0)
        XCTAssertEqual(prepared.suffix(8), ArraySlice(raw[0].suffix(8)))
    }

    func testLatencyRequiresEveryTermAndNeverAddsSafetyTwice() throws {
        XCTAssertNil(RoundTrip(input: nil, output: 0.012, scheduling: 0.004))
        XCTAssertNil(RoundTrip(input: 0.03, output: .nan, scheduling: 0.004))
        XCTAssertNil(RoundTrip(input: 0.03, output: 0.012, scheduling: -1))
        let estimate = try XCTUnwrap(
            RoundTrip(input: 1465.0 / 48000, output: 750.0 / 48000, scheduling: 0.003144583))
        XCTAssertEqual(estimate.total, 0.0492904163, accuracy: 1e-8)
    }

    func testAllPadsStayVisibleAndMirrorIsReversible() {
        let points = Setup.couch.zones.flatMap(\.points)
        for mirror in [true, false] {
            let fit = CameraViewport(
                width: 365, height: 480, aspect: 1534.0 / 718, zones: Setup.couch.zones, mirrored: mirror,
                editing: false)
            for p in points {
                let q = p.reflected(mirror)
                let x = (q.x - 0.5) * fit.width + fit.offset
                XCTAssertLessThan(abs(x), fit.visibleWidth / 2)
                XCTAssertEqual(q.reflected(mirror).x, p.x, accuracy: 1e-9)
            }
            let edit = CameraViewport(
                width: 365, height: 480, aspect: 2, zones: Setup.couch.zones, mirrored: mirror, editing: true)
            XCTAssertEqual(edit.width, 365)
            XCTAssertEqual(edit.offset, 0)
        }
    }

    func testMetronomeUsesSampleClockAndCountsExactlyFour() {
        let dsp = cd_create()
        defer { cd_destroy(dsp) }
        for rate in [44100, 48000] {
            cd_prepare(dsp, Double(rate), Double(rate))
            cd_controls(dsp, 1, 0.042, 120, 0.5)
            cd_countIn(dsp, 4, false)
            var starts = [Int]()
            var previous = -1000
            for base in stride(from: 0, to: rate * 3, by: 127) {
                var l = [Float](repeating: 0, count: 127)
                var r = l
                cd_output(dsp, &l, &r, 127, Double(base) / Double(rate))
                XCTAssertEqual(l, r)
                for i in l.indices where abs(l[i]) > 0.0001 {
                    if base + i - previous > 1000 { starts.append(base + i) }
                    previous = base + i
                }
            }
            XCTAssertEqual(starts, [1, rate / 2 + 1, rate + 1, 3 * rate / 2 + 1])
            XCTAssertEqual(cd_remaining(dsp), 0)
            XCTAssertEqual(cd_dropped(dsp), 0)
        }
    }

    func testContinuousClickCancellationMasterAndStop() {
        let dsp = cd_create()
        defer { cd_destroy(dsp) }
        func render() -> Float {
            var l = [Float](repeating: 0, count: 24000)
            var r = l
            cd_output(dsp, &l, &r, 24000, 1)
            return l.map(abs).max() ?? 0
        }
        cd_controls(dsp, 1, 0.042, 120, 1)
        cd_countIn(dsp, 1, true)
        let loud = render()
        XCTAssertGreaterThan(loud, 0.2)
        XCTAssertGreaterThan(render(), 0.2)
        XCTAssertEqual(cd_remaining(dsp), 0)
        cd_countIn(dsp, 4, false)
        _ = render()
        XCTAssertEqual(cd_remaining(dsp), 4)
        cd_countIn(dsp, 0, false)
        cd_controls(dsp, 0, 0.042, 120, 1)
        XCTAssertEqual(render(), 0)
        XCTAssertEqual(cd_remaining(dsp), 0)
        cd_controls(dsp, 1, 0.042, 0, 1)
        XCTAssertEqual(render(), 0)
    }
}

extension ProductionTests {
    func testFastCountInPromptsDoNotDuplicateASingleTap() {
        let pattern = GuidedPattern(.couch, tempo: 300)
        XCTAssertEqual(pattern.prompts[0].time, 0.2, accuracy: 1e-9)
        XCTAssertEqual(pattern.prompts[8].time, 1.8, accuracy: 1e-9)
        var samples = Array(repeating: Float.zero, count: 5500)
        samples[1801] = 0.7
        XCTAssertEqual(pattern.labels(mic: samples, rate: 1000).map(\.zone), ["hiHat"])
    }
    func testStoppedClockAndRouteRestartDiscardStaleCommands() {
        let dsp = cd_create()
        defer { cd_destroy(dsp) }
        cd_countIn(dsp, 4, false)
        var l = Array(repeating: Float.zero, count: 128)
        var r = l
        cd_output(dsp, &l, &r, 128, 1)
        XCTAssertEqual(cd_remaining(dsp), 4)
        cd_controls(dsp, 1, 0.04, 120, 0.5)
        cd_output(dsp, &l, &r, 128, 1.003)
        XCTAssertGreaterThan(l.max() ?? 0, 0.01)
        let pad = CDRoute(zone: 1, sample: 0, level: 1, pan: 0, tuning: 0, soft: 0, hard: 1, curve: 1, damping: 0)
        XCTAssertTrue(cd_play(dsp, pad, 127, 1.006))
        cd_prepare(dsp, 48000, 44100)
        cd_controls(dsp, 1, 0.04, 0, 0.5)
        cd_output(dsp, &l, &r, 128, 2)
        var event = CDEvent()
        XCTAssertFalse(cd_poll(dsp, &event))
        XCTAssertEqual(cd_remaining(dsp), 0)
        XCTAssertEqual(l.max(), 0)
    }
}

extension ProductionTests {
    func testWatchdogCoversColdStartLostFramesAndManualStop() {
        var camera = FrameWatchdog()
        XCTAssertFalse(camera.stalled(at: 100))
        camera.start(at: 100)
        XCTAssertFalse(camera.stalled(at: 105))
        XCTAssertTrue(camera.stalled(at: 111))
        camera.received(at: 112)
        XCTAssertFalse(camera.stalled(at: 112.01))
        XCTAssertTrue(camera.stalled(at: 114.1))
        camera.stop()
        XCTAssertFalse(camera.stalled(at: 1000))
        XCTAssertEqual(WalkthroughStep.outlines.next, .speaker)
        XCTAssertEqual(WalkthroughStep.speaker.next, .learn)
        XCTAssertEqual(WalkthroughStep.learn.next, .ready)
        XCTAssertNil(WalkthroughStep.ready.next)
        XCTAssertEqual(WalkthroughStep.total, 3)
    }
    func testASpeakerCheckFollowsThePlayerToAnUncheckedLayout() {
        var checked = Setup.couch
        checked.bleedDelay = 0.031
        checked.bleedGain = 0.6
        checked.lag = 0.2
        var fresh = Setup.tablePair
        let before = fresh
        fresh.adoptSpeaker(from: checked)
        XCTAssertEqual(fresh.bleedDelay, 0.031)
        XCTAssertEqual(fresh.bleedGain, 0.6)
        // Camera lag stays automatic.
        XCTAssertEqual(fresh.lag, 0)
        fresh.bleedDelay = before.bleedDelay
        fresh.bleedGain = before.bleedGain
        XCTAssertEqual(fresh, before)
        // A layout with its own result keeps it, even if only one part differs.
        var tuned = Setup.tablePair
        tuned.bleedGain = 0.3
        let own = tuned
        tuned.adoptSpeaker(from: checked)
        XCTAssertEqual(tuned, own)
    }
}
