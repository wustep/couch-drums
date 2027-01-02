import AppKit
import CouchDrumsCore
import SwiftUI

/// The same stage, controls and canvas as the apps. No camera permissions,
/// audio devices, preferences or user recordings are touched by this process.
@main
struct Render {
    /// Exercise the real controller and silent DSP command queue. Do not
    /// wait for a render or poll between the last pad and Finish.
    @MainActor static func verifyPadTake() throws {
        let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        var setup = Setup.couch
        setup.sounds[setup.activeSound].channels[setup.zones[0].id] = Mix(.floorTom)
        let studio = Studio(previewSetup: setup, padDirectory: temp)
        studio.tap(0)
        studio.togglePadRecording()
        studio.tap(0, velocity: 0)
        studio.tap(-1)
        precondition(studio.padStatus == .recording(0) && studio.lockMix && studio.lockSettings)
        studio.select(0)
        precondition(studio.panel == nil && !studio.busy && !studio.live)
        studio.tap(0, velocity: 87)
        studio.togglePadRecording()
        guard case .saved(1, let url) = studio.padStatus else { throw CocoaError(.fileWriteUnknown) }
        var reference = MIDIClip(bpm: studio.preferences.bpm)
        reference.append(note: Instrument.floorTom.note, velocity: 87, time: 0)
        let matches = try Data(contentsOf: url) == reference.data()
        precondition(matches && !studio.lockMix && !studio.lockSettings)
        studio.dismissResult()
        precondition(studio.padStatus == .idle)
        print("MIDI controller · immediate Finish, remap and velocity verified")
    }


    @MainActor static func verifyLiveMIDI() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        var setup = Setup.tablePair
        setup.trigger = .camera
        setup.sounds[0].channels[setup.zones[0].id] = Mix(.floorTom)
        let studio = Studio(previewSetup: setup, padDirectory: dir)
        studio.live = true
        studio.videoReady = true
        studio.tap(0, velocity: 25)  // still queued at arm time
        studio.togglePadRecording()
        precondition(studio.showMIDI && studio.lockSettings && studio.lockMix && !studio.canRecord)
        studio.beginTake()
        studio.beginCheck()
        studio.toggleLive()
        studio.toggleLoop()
        studio.pair()
        precondition(studio.live && !studio.sensor && !studio.looping && !studio.busy && studio.previewRecording == nil)
        studio.tap(0, velocity: 87)
        precondition(studio.padStatus == .recording(0))
        studio.togglePadRecording()
        studio.tap(1, velocity: 41)
        studio.previewMIDIRender(submitFrame: false)
        precondition(studio.finishingMIDI && studio.padStatus == .recording(1))
        studio.previewMIDIRender()
        guard case .saved(1, let url) = studio.padStatus else { throw CocoaError(.fileWriteUnknown) }
        var reference = MIDIClip(bpm: studio.preferences.bpm)
        reference.append(note: Instrument.floorTom.note, velocity: 87, time: 0)
        let matches = try Data(contentsOf: url) == reference.data()
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        precondition(matches, "Saved MIDI differs from the expected assigned note and velocity")
        precondition(files.map { $0.resolvingSymlinksInPath().path } == [url.resolvingSymlinksInPath().path],
                     "Live MIDI must write only one file")
        precondition(studio.live && studio.showMIDI && studio.midiIssue == nil, "Expected a complete live result")
        precondition(!studio.finishingMIDI && !studio.lockMix && !studio.lockSettings)
        studio.calibratePad()
        precondition(studio.isCalibrating && !studio.showMIDI)
        studio.cancelCalibration()
        precondition(studio.showMIDI)
        studio.togglePadRecording()
        studio.tap(1)
        studio.previewMIDIRender(pollEvents: false)
        studio.stopLive()
        guard case .saved(1, let salvage) = studio.padStatus else { throw CocoaError(.fileWriteUnknown) }
        precondition(studio.showMIDI && !studio.live && salvage.lastPathComponent.hasPrefix("Live-partial-"))
        precondition(studio.midiIssue == .interrupted)
        studio.dismissResult()
        precondition(!studio.showMIDI && studio.midiIssue == nil)
        print("Live MIDI · final drain, single capture, remap, interruption and MIDI-only output verified")
    }

    @MainActor static func verifySetups() throws {
        let studio = Studio(previewSetup: .couch)
        let first = studio.setup.id
        func names() -> [String] { studio.library.map(\.name) }
        // The last setup stays, whatever asks.
        studio.delete(first)
        precondition(names() == ["Couch"] && studio.setup.id == first)
        studio.add(.starter)
        studio.add(.starter)
        precondition(names() == ["Couch", "Starter", "Starter 2"] && studio.setup.name == "Starter 2")
        // A copy keeps its pads and sounds, and changing it leaves the first one alone.
        studio.setup.threshold = 0.03
        studio.add(studio.setup)
        precondition(studio.setup.name == "Starter 3" && studio.setup.threshold == 0.03)
        studio.rename(studio.setup.id, to: "  Kitchen ")
        studio.rename(first, to: "Sofa")
        studio.rename(first, to: "   ")
        precondition(names() == ["Sofa", "Starter", "Starter 2", "Kitchen"] && studio.setup.name == "Kitchen")
        // Deleting another setup leaves the one in use alone. Deleting this one moves on.
        studio.delete(first)
        precondition(names() == ["Starter", "Starter 2", "Kitchen"] && studio.setup.name == "Kitchen")
        studio.delete(studio.setup.id)
        precondition(names() == ["Starter", "Starter 2"] && studio.setup.name == "Starter 2")
        precondition(Set(studio.library.map(\.id)).count == 2)
        // The tick on the speaker check goes when the values it measured do.
        studio.previewEcho((delay: 0.021, gain: 0.3))
        precondition(studio.speakerChecked && studio.setup.bleedDelay == 0.021)
        studio.add(.desk)
        precondition(studio.speakerChecked && studio.setup.bleedDelay == 0.021)
        var older = Setup.desk
        older.bleedDelay = 0.09
        studio.add(older)
        precondition(!studio.speakerChecked && studio.setup.bleedDelay == 0.09)
        // A failed check says so, even with Settings over the setup card.
        studio.tutorial = .speaker
        studio.previewEcho(nil)
        precondition(studio.noEcho && studio.message == nil)
        studio.panel = .settings
        studio.previewEcho(nil)
        precondition(studio.noEcho && studio.message != nil)
        print("Setups · add, copy, rename, delete and the last one verified")
    }

    @MainActor static func verifyDamping() throws {
        var kit = Setup.tablePair
        let first = kit.zones[0].id
        var mix = Mix(.ride)
        mix.tuning = 3.5
        mix.pan = -0.25
        kit.sounds[0].channels[first] = mix
        let studio = Studio(previewSetup: kit)
        let controls = SoundSheet(studio: studio)
        precondition(controls.dampingLabel == "Off")
        controls.dampingPercent.wrappedValue = 65
        let restored = try Setup.read(studio.setup.json())
        precondition(restored.sound.channels[first]?.damping == 0.65 && controls.dampingLabel == "65%")
        studio.selected = 1
        precondition(controls.dampingLabel == "Off")
        studio.selected = 0
        studio.setup.activeSound = 1
        precondition(controls.dampingLabel == "Off")
        studio.setup.activeSound = 0
        precondition(controls.dampingLabel == "65%")
        controls.dampingPercent.wrappedValue = 0
        precondition(studio.setup == kit)
        print("Damping · per-pad and per-setting storage, JSON and natural decay verified")
    }

    @MainActor static func verifyPairCheck() throws {
        let setup = Setup.couch
        let studio = Studio(previewSetup: setup)
        let a = setup.zones[0], b = setup.zones[1]
        studio.beginPair(a.id, b.id)
        precondition(!studio.checking)
        studio.live = true
        studio.videoReady = true
        studio.beginPair(a.id, a.id)
        precondition(!studio.checking)
        studio.beginPair(a.id, b.id)
        precondition(studio.checking && studio.checkedPair && studio.promptZone == 0)
        studio.finishTake()
        let pattern = GuidedPattern(pair: a, and: b)!
        studio.reviewCheck(pattern, responses: [], elapsed: pattern.duration)
        precondition(studio.checkReview?.rows.count == 2)
        studio.relearn(b.id)
        precondition(studio.learningZone == 1 && studio.returningToCheck)
        studio.learningZone = nil
        studio.reviewZone = 1
        studio.continueGuide()
        precondition(studio.checking && studio.checkedPair && !studio.returningToCheck)
        studio.finishTake()
        studio.reviewZone = 1
        studio.guideWarning = .init(target: b.id, rival: "missing", finding: .conflict(4), reviewed: 6)
        studio.checkGuidePair()
        precondition(!studio.checking && studio.reviewZone == 1)
        studio.guideWarning = .init(target: b.id, rival: a.id, finding: .conflict(4), reviewed: 6)
        studio.checkGuidePair()
        precondition(studio.checking && studio.checkedPair && studio.promptZone == 1)
        precondition(studio.reviewZone == nil && studio.guideWarning == nil)
        studio.finishTake()
        studio.setup.zones = [a, b]
        studio.reviewZone = 1
        studio.guideWarning = .init(target: b.id, rival: a.id, finding: .weak(3), reviewed: 6)
        precondition(studio.guideWarning?.message(other: a.name) == "Camera chose this pad for 3 of 6 taps.")
        studio.checkGuidePair()
        precondition(studio.checking && studio.checkedPair && studio.promptZone == 1)
        precondition(studio.reviewZone == nil && studio.guideWarning == nil)
        studio.finishTake()
        print("Pair controller · availability, first cue and return after relearning verified")
    }

    @MainActor static func sensitivityCheck(_ studio: Studio, lower: Bool, repeatTrial: Bool, tied: Bool = false,
                                            shifted: Int = 0) {
        let a = studio.setup.zones[0], b = studio.setup.zones[1]
        let pair = GuidedPattern(pair: a, and: b)!
        let original = studio.setup.threshold
        studio.beginPair(a.id, b.id)
        var notes = Array(pair.prompts.dropLast(lower ? 0 : 2))
        if lower { notes.append(Hit(pair.duration - 1, a.id, 60)) }
        studio.finishCheck(responses: notes, elapsed: pair.duration)
        precondition(studio.sensitivityOffer?.direction == (lower ? .less : .more))
        guard repeatTrial else { return }
        studio.trySensitivity()
        precondition(studio.checking && studio.activeThreshold == (lower ? original * 2 : original / 2))
        precondition(studio.setup.threshold == original)
        var played = pair.prompts
        for i in 5..<5 + shifted { played[i].time += lower ? 0.08 : -0.012 }
        studio.previewMicComparison(usual: (tied ? pair.prompts : notes).map(\.time), trial: played.map(\.time))
        studio.finishCheck(responses: played, elapsed: pair.duration)
        precondition(studio.activeThreshold == original && studio.canSaveTrial == (!tied && shifted == 0))
        precondition(studio.panel == .checkResults)
    }

    @MainActor static func scrapeRun(_ studio: Studio, repeatTrial: Bool, late: Bool = false) {
        let a = studio.setup.zones[0], b = studio.setup.zones[1]
        let pattern = GuidedPattern(scrapeCheck: a, and: b)!
        let slide = pattern.slideStart!
        let baseline = pattern.prompts + [Hit(slide + 0.5, a.id, 40), Hit(slide + 1, b.id, 50)]
        let taps = pattern.prompts.map(\.time)
        studio.beginScrapeCheck(a.id, b.id)
        precondition(studio.checkingScrapes && !studio.recordingPair && studio.previewRecording == nil)
        studio.previewPrompt(at: pattern.prompts[0].time)
        precondition(studio.tapPrompt && studio.prompt.hasPrefix("Tap softly"))
        studio.previewPrompt(at: pattern.prompts[5].time)
        precondition(studio.tapPrompt && studio.prompt.hasPrefix("Tap ·"))
        studio.previewPrompt(at: slide - 0.25)
        precondition(studio.prompt == "Rest · 1s left" && studio.promptZone == nil)
        studio.previewPrompt(at: slide)
        precondition(studio.prompt == "Slide gently · 3s" && studio.promptZone == nil)
        studio.previewMicComparison(usual: baseline.map(\.time), trial: baseline.map(\.time))
        studio.finishCheck(responses: baseline, elapsed: pattern.duration)
        precondition(studio.sensitivityOffer?.direction == .less && studio.panel == .checkResults)
        precondition(studio.timingOffer == nil && studio.surfaceCard == nil)
        guard repeatTrial else { return }
        studio.trySensitivity()
        var candidate = taps
        if late { candidate[0] += 0.050 }
        studio.previewMicComparison(usual: baseline.map(\.time), trial: candidate)
        studio.finishCheck(responses: pattern.prompts, elapsed: pattern.duration)
        precondition(studio.canSaveTrial != late)
        precondition(!late || studio.sensitivityIssue == .microphone(.differentAttack))
        if late {
            precondition(studio.sensitivityTimingReview == nil)
            studio.saveSensitivity(confirming: studio.micComparison!.shiftedAttack!)
            precondition(!studio.savedTrial)
        }
    }

    @MainActor static func verifyScrapes() {
        let studio = Studio(previewSetup: .tablePair)
        studio.live = true
        studio.videoReady = true
        let original = studio.setup.threshold
        let first = studio.setup.zones[0], second = studio.setup.zones[1]
        let p = GuidedPattern(scrapeCheck: first, and: second)!
        studio.beginScrapeCheck(first.id, second.id)
        studio.finishCheck(responses: p.prompts + [Hit(11, first.id, 60)], elapsed: p.duration)
        precondition(studio.checkReview == nil && studio.sensitivityOffer == nil && studio.message != nil)
        studio.message = nil
        studio.beginScrapeCheck(first.id, second.id)
        studio.finishCheck(responses: p.prompts, elapsed: p.slideStart! + 0.2)
        precondition(studio.checkReview == nil && studio.message == nil)
        scrapeRun(studio, repeatTrial: false)
        studio.trySensitivity()
        studio.finishTake()
        precondition(studio.sensitivityOffer?.direction == .less && !studio.canSaveTrial)
        scrapeRun(studio, repeatTrial: true, late: true)
        studio.saveSensitivity()
        precondition(studio.setup.threshold == original)
        scrapeRun(studio, repeatTrial: true)
        studio.saveSensitivity()
        precondition(studio.setup.threshold == original * 2 && studio.savedTrial)
        studio.repeatCheck()
        precondition(studio.checkingScrapes && studio.micTrial == nil)
        studio.finishTake()
        timingCheck(studio, repeatTrial: true)
        studio.useEarlierMotion()
        precondition(studio.activeFrameOffset == 3)
        scrapeRun(studio, repeatTrial: true)
        studio.saveSensitivity()
        precondition(studio.activeFrameOffset == 3 && studio.setup.threshold == original * 4)
        studio.setup.zones[0].cameraOnly = true
        precondition(studio.earlierFrames == nil)
        studio.beginScrapeCheck(first.id, second.id)
        precondition(!studio.checking && !studio.supportsScrapeCheck && studio.lastTake == nil)
        print("Scrape check · quiet rest, slide, interruption, rebound, cancel, explicit save and retry verified")
    }

    @MainActor static func verifySensitivity() {
        let studio = Studio(previewSetup: .starter)
        studio.live = true
        studio.videoReady = true
        let original = studio.setup.threshold
        sensitivityCheck(studio, lower: false, repeatTrial: false)
        studio.trySensitivity()
        precondition(studio.checking && studio.activeThreshold == original / 2)
        studio.finishTake()
        precondition(studio.sensitivityOffer != nil && studio.activeThreshold == original)
        let pattern = GuidedPattern(pair: studio.setup.zones[0], and: studio.setup.zones[1])!
        for lower in [false, true] {
            sensitivityCheck(studio, lower: lower, repeatTrial: true, tied: true)
            precondition(studio.sensitivityIssue == .microphone(lower ? .sameExtras : .sameCoverage))
            studio.saveSensitivity()
            precondition(studio.setup.threshold == original && !studio.savedTrial)
            sensitivityCheck(studio, lower: lower, repeatTrial: true, shifted: 1)
            precondition(studio.micComparison?.shiftedCount == 1)
            precondition(studio.sensitivityIssue == .microphone(.differentAttack))
            precondition(studio.micComparison?.shiftedAttack?.zone == pattern.prompts[5].zone)
            precondition(studio.micComparison?.shiftedAttack?.repetition == 4)
            studio.saveSensitivity()
            precondition(studio.setup.threshold == original && !studio.savedTrial)
            let shift = studio.sensitivityTimingReview!
            studio.setup.lookAhead = 0.01
            studio.setup.lookAhead = 0
            studio.saveSensitivity(confirming: shift)
            precondition(studio.setup.threshold == original && !studio.savedTrial)
            let confirm = Studio(previewSetup: .starter)
            confirm.live = true
            confirm.videoReady = true
            sensitivityCheck(confirm, lower: lower, repeatTrial: true, shifted: 1)
            // Trying again keeps the same trial and saves nothing.
            confirm.repeatSensitivity()
            precondition(confirm.checking && confirm.activeThreshold == (lower ? original * 2 : original / 2))
            precondition(confirm.setup.threshold == original && !confirm.savedTrial)
            confirm.finishTake()
            sensitivityCheck(confirm, lower: lower, repeatTrial: true, shifted: 1)
            confirm.saveSensitivity(confirming: confirm.sensitivityTimingReview!)
            precondition(confirm.savedTrial && confirm.setup.threshold == (lower ? original * 2 : original / 2))
            precondition(confirm.sensitivityTimingReview == nil)
        }
        sensitivityCheck(studio, lower: false, repeatTrial: false)
        studio.trySensitivity()
        studio.finishCheck(responses: pattern.prompts, elapsed: pattern.duration)
        precondition(!studio.canSaveTrial && studio.sensitivityIssue == .incomplete)
        sensitivityCheck(studio, lower: false, repeatTrial: true)
        studio.setup.lookAhead = 0.01
        studio.setup.lookAhead = 0
        precondition(studio.sensitivityCard == nil)
        studio.saveSensitivity()
        precondition(studio.setup.threshold == original && !studio.savedTrial)
        sensitivityCheck(studio, lower: true, repeatTrial: true)
        studio.saveSensitivity()
        studio.saveSensitivity()
        precondition(studio.savedTrial && studio.setup.threshold == original * 2 && !studio.canSaveTrial)
        studio.repeatCheck()
        precondition(studio.checking && studio.micTrial == nil && studio.activeThreshold == original * 2)
        studio.finishTake()
        print("Sensitivity · early and late timing review, consent, ties, missing audio, cancellation and stale trials verified")
    }

    @MainActor static func surfaceStudio() throws -> Studio {
        var setup = Setup.tablePair
        for i in 0..<2 {
            let wave = ModalImpacts.render(surface: i, seed: 123)
            guard let sound = SurfaceSignature(samples: wave, rate: 48000),
                let profile = SurfaceSignature.learn(Array(repeating: sound, count: 6))
            else { throw CocoaError(.fileReadCorruptFile) }
            setup.zones[i].acoustic = profile
        }
        let studio = Studio(previewSetup: setup)
        studio.live = true
        studio.videoReady = true
        return studio
    }

    @MainActor static func surfaceCheck(_ studio: Studio, repeatTrial: Bool, spoil: Bool = false) {
        let a = studio.setup.zones[0], b = studio.setup.zones[1]
        let pattern = GuidedPattern(pair: b, and: a)!
        var camera = pattern.prompts
        for i in [0, 1, 5] { camera[i].zone = camera[i].zone == a.id ? b.id : a.id }
        studio.beginPair(b.id, a.id)
        studio.finishCheck(responses: camera, elapsed: pattern.duration)
        precondition(studio.surfaceOffer != nil && studio.panel == .checkResults)
        guard repeatTrial else { return }
        studio.trySurfaceAudio()
        precondition(studio.tryingSurfaceAudio && studio.setup.useSurfaceAudio != true)
        var assisted = pattern.prompts
        if spoil { assisted[7].zone = b.id }
        let played = studio.previewSurfaceComparison(camera: camera, assisted: assisted)
        studio.finishCheck(responses: played, elapsed: pattern.duration)
        precondition(studio.surfaceComparison?.fixed == 3 && studio.canUseSurfaceAudio != spoil)
        precondition(studio.surfaceComparison?.spoiled == (spoil ? 1 : 0))
        precondition(!studio.tryingSurfaceAudio && studio.setup.useSurfaceAudio != true)
        precondition(studio.panel == .checkResults && studio.sensitivityOffer == nil && studio.timingOffer == nil)
    }

    @MainActor static func recheckAdjustment(_ studio: Studio, surface: Bool, mixed: Bool = false,
                                               missing: Bool = false) {
        let a = studio.setup.zones[0], b = studio.setup.zones[1]
        let pattern = GuidedPattern(pair: b, and: a)!
        func notes(_ wrong: Set<Int>) -> [Hit] {
            var taps = pattern.prompts
            for i in wrong { taps[i].zone = taps[i].zone == a.id ? b.id : a.id }
            return taps
        }
        if surface {
            studio.setup.useSurfaceAudio = true
        } else if studio.earlierFrames == nil {
            timingCheck(studio, repeatTrial: true)
            studio.useEarlierMotion()
        }
        let setup = studio.setup
        studio.beginPair(b.id, a.id)
        precondition(studio.checking && !studio.tryingSurfaceAudio)
        let camera = notes([1, 2, 5])
        var active = notes(mixed ? [5, 7] : [])
        if missing { active.remove(at: 3) }
        if surface {
            let played = studio.previewSurfaceComparison(camera: camera, assisted: active)
            studio.finishCheck(responses: played, elapsed: pattern.duration)
        } else {
            studio.previewMicComparison(usual: active.map(\.time), trial: active.map(\.time))
            studio.finishCheck(responses: active, elapsed: pattern.duration, ordinary: camera)
        }
        precondition(studio.setup == setup && studio.panel == .checkResults)
        precondition(studio.adjustmentReview == (surface ? .surfaceAudio : .earlierMotion(3)))
        precondition(studio.surfaceCard == nil && studio.timingOffer == nil && studio.sensitivityOffer == nil)
        if missing {
            precondition(studio.adjustmentComparison == nil)
        } else {
            precondition(studio.adjustmentComparison?.fixed == (mixed ? 2 : 3))
            precondition(studio.adjustmentComparison?.spoiled == (mixed ? 1 : 0))
            precondition(studio.adjustmentComparison?.candidate == studio.checkReview)
        }
    }

    @MainActor static func verifyAdjustmentReview() throws {
        for surface in [false, true] {
            let studio = try surfaceStudio()
            recheckAdjustment(studio, surface: surface, missing: true)
            studio.turnOffReviewedAdjustment()
            precondition(surface ? studio.setup.useSurfaceAudio == true : studio.activeFrameOffset == 3)
            recheckAdjustment(studio, surface: surface)
            studio.panel = nil
            precondition(surface ? studio.setup.useSurfaceAudio == true : studio.activeFrameOffset == 3)
            studio.repeatCheck()
            studio.finishCheck(responses: [], elapsed: 10)
            precondition(studio.checkReview == nil && studio.adjustmentComparison == nil && studio.message != nil)
            studio.message = nil
            recheckAdjustment(studio, surface: surface, mixed: true)
            studio.resetPairTiming()
            precondition(studio.adjustmentReview == nil && studio.adjustmentComparison == nil)
            studio.turnOffReviewedAdjustment()
            precondition(studio.setup.useSurfaceAudio == (surface ? true : nil))
            recheckAdjustment(studio, surface: surface, mixed: true)
            studio.turnOffReviewedAdjustment()
            precondition(studio.panel == nil && studio.activeFrameOffset == nil && studio.setup.useSurfaceAudio != true)
            precondition(studio.adjustmentReview == nil && studio.adjustmentComparison == nil)
            precondition(studio.checkReview == nil && studio.setup.learnedSurfaces == 2)
            studio.turnOffReviewedAdjustment()
        }
        print("Pair recheck · saved surface, session timing, misses, interrupted rest, stale and explicit turn-off verified")
    }

    @MainActor static func verifySurfaceTrial() throws {
        let studio = try surfaceStudio()
        let original = studio.setup
        surfaceCheck(studio, repeatTrial: false)
        studio.latency = 0.004
        studio.bufferInterval = 0.005
        studio.trySurfaceAudio()
        precondition(studio.latency == nil && studio.bufferInterval == nil)
        studio.latency = 0.011
        studio.bufferInterval = 0.012
        studio.finishTake()
        precondition(studio.latency == nil && studio.bufferInterval == nil)
        precondition(!studio.tryingSurfaceAudio && studio.setup == original && studio.surfaceOffer != nil)
        studio.trySurfaceAudio()
        studio.resetPairTiming()
        precondition(!studio.tryingSurfaceAudio)
        studio.finishTake()
        precondition(studio.setup == original && studio.surfaceCard == nil)
        surfaceCheck(studio, repeatTrial: true, spoil: true)
        studio.useSurfaceAudio()
        precondition(studio.setup == original)
        studio.repeatCheck()
        precondition(studio.checking && !studio.tryingSurfaceAudio)
        studio.finishTake()
        surfaceCheck(studio, repeatTrial: true)
        studio.setup.lookAhead = 0.01
        studio.setup.lookAhead = 0
        studio.useSurfaceAudio()
        precondition(studio.setup == original && studio.surfaceCard == nil)
        surfaceCheck(studio, repeatTrial: true)
        studio.useSurfaceAudio()
        precondition(studio.setup.useSurfaceAudio == true && studio.panel == nil && studio.surfaceCard == nil)
        precondition(studio.checkResult == nil && !studio.canUseSurfaceAudio)
        print("Surface audio · cancel, rotation, spoils, default repeat, stale settings and explicit save verified")
    }

    /// Move the intended side three frames before each strike, followed by
    /// the opposite side. Only synthetic luma enters this controller check.
    @MainActor static func timingCheck(_ studio: Studio, repeatTrial: Bool) {
        let pads = studio.setup.zones
        let pattern = GuidedPattern(pair: pads[0], and: pads[1])!
        let reversed = pattern.prompts.map { Hit($0.time, $0.zone == pads[0].id ? pads[1].id : pads[0].id, 71) }
        func frames(trial: Bool) -> Focus {
            let tracker = MotionTracker(studio.setup)
            var pixels = [UInt8](repeating: 30, count: 160 * 96)
            var last: Focus?
            for cue in pattern.prompts {
                let requested = cue.zone == pads[0].id ? 0 : 1
                for back in (0...4).reversed() {
                    let time = cue.time - 0.003 - Double(back) * 0.04
                    let side = back == 3 ? requested : 1 - requested
                    let left = 30 + side * 78
                    for y in 33..<63 {
                        for x in left..<(left + 24) { pixels[y * 160 + x] ^= 192 }
                    }
                    let frame = GrayFrame(width: 160, height: 96, pixels: pixels, time: time)
                    let motion = tracker.process(frame)
                    let choice = studio.previewPairFocus(motion, at: time)
                    if back == 0 {
                        precondition(motion.pairSide == side)
                        if trial { precondition(choice.zones == [requested]) }
                        else { precondition(choice == motion.scene) }
                    }
                    last = motion.scene
                }
            }
            return last!
        }
        studio.beginPair(pads[0].id, pads[1].id)
        _ = frames(trial: false)
        studio.finishCheck(responses: reversed, elapsed: pattern.duration)
        precondition(studio.timingOffer?.framesBack == 3 && studio.panel == .checkResults)
        precondition(studio.sensitivityOffer == nil && studio.activeFrameOffset == nil)
        guard repeatTrial else { return }
        studio.tryEarlierMotion()
        precondition(studio.activeFrameOffset == 3 && studio.earlierFrames == nil)
        let beforeCancel = frames(trial: true)
        precondition(studio.previewCameraFocus != beforeCancel)
        studio.finishCheck(responses: [], elapsed: 0)
        precondition(studio.activeFrameOffset == nil && studio.previewCameraFocus == beforeCancel)
        studio.tryEarlierMotion()
        let raw = frames(trial: true)
        studio.finishCheck(responses: pattern.prompts, elapsed: pattern.duration, ordinary: reversed)
        precondition(studio.activeFrameOffset == nil && studio.previewCameraFocus == raw)
        precondition(studio.canUseEarlierMotion && studio.panel == .checkResults && studio.timingComparison?.fixed == 8)
    }

    @MainActor static func verifyTiming() throws {
        let setup = Setup.tablePair
        try setup.validate()
        let studio = Studio(previewSetup: setup)
        studio.live = true
        studio.videoReady = true
        timingCheck(studio, repeatTrial: false)
        studio.tryEarlierMotion()
        studio.finishTake()
        precondition(studio.activeFrameOffset == nil && studio.timingOffer != nil)
        studio.tryEarlierMotion()
        let pattern = GuidedPattern(pair: setup.zones[0], and: setup.zones[1])!
        studio.finishCheck(responses: Array(pattern.prompts.dropLast()), elapsed: pattern.duration)
        precondition(!studio.canUseEarlierMotion && studio.activeFrameOffset == nil)
        // A perfect repeat without a single changed decision proves nothing
        // about the timing correction, even after an entirely reversed check.
        timingCheck(studio, repeatTrial: false)
        studio.tryEarlierMotion()
        studio.finishCheck(responses: pattern.prompts, elapsed: pattern.duration, ordinary: pattern.prompts)
        precondition(studio.timingComparison?.fixed == 0 && !studio.canUseEarlierMotion)
        studio.useEarlierMotion()
        precondition(studio.earlierFrames == nil)
        // An apparent improvement on both pads can be entirely due to
        // switching hands. The two repeats need independent support.
        timingCheck(studio, repeatTrial: false)
        studio.tryEarlierMotion()
        var ordinary = pattern.prompts
        for i in ordinary.indices where ![5, 7].contains(i) {
            ordinary[i].zone = pattern.prompts[i].zone == setup.zones[0].id ? setup.zones[1].id : setup.zones[0].id
        }
        studio.finishCheck(responses: pattern.prompts, elapsed: pattern.duration, ordinary: ordinary)
        precondition(studio.timingComparison?.helpedBoth == true && !studio.canUseEarlierMotion)
        studio.useEarlierMotion()
        precondition(studio.earlierFrames == nil)
        timingCheck(studio, repeatTrial: true)
        studio.setup.lookAhead = 0.01
        studio.setup.lookAhead = 0
        studio.useEarlierMotion()
        precondition(studio.earlierFrames == nil)
        timingCheck(studio, repeatTrial: true)
        studio.useEarlierMotion()
        studio.dismissResult()
        precondition(studio.activeFrameOffset == 3 && studio.setup == setup)
        studio.resetPairTiming()
        precondition(studio.activeFrameOffset == nil)
        timingCheck(studio, repeatTrial: true)
        studio.useEarlierMotion()
        studio.stopLive()
        precondition(studio.earlierFrames == nil && studio.setup == setup)
        print("Camera timing · causal frame, repeat, restore, expiry and session-only use verified")
    }

    @MainActor static func verifyLoopControls() {
        let studio = Studio(previewSetup: .couch)
        studio.toggleLoop()
        precondition(studio.padLoop == .armed && !studio.busy && studio.lockMix && studio.lockSettings)
        studio.togglePadRecording()
        studio.select(0)
        precondition(!studio.recordingPads && studio.panel == nil && !studio.metronome)
        precondition(!studio.canSaveLoop)
        studio.saveLoop()
        studio.tap(0)
        studio.padLoop = .recording(1, full: false)
        precondition(!studio.canSaveLoop)
        studio.padLoop = .playing(1, full: false)
        precondition(studio.canSaveLoop)
        // No output callback ran in the preview. A stale playing status
        // must not let an earlier bar reach the file system.
        studio.saveLoop()
        precondition(studio.looping && studio.padStatus == .idle && studio.message != nil)
        studio.padStatus = .saved(1, URL(fileURLWithPath: "/preview.mid"))
        precondition(!studio.canSaveLoop)
        studio.toggleLoop()
        precondition(!studio.looping && !studio.lockMix)
        studio.togglePadRecording()
        studio.toggleLoop()
        precondition(studio.recordingPads && !studio.looping)
        studio.togglePadRecording()
        print("Pad loop · arming, control locks, export eligibility, stale playback and clearing verified")
    }

    /// Drive six simulated contact windows through the real guide and review.
    @MainActor static func verifyLearnedPair() throws -> [Zone] {
        let setup = Setup.tablePair
        let studio = Studio(previewSetup: setup)
        studio.live = true
        studio.videoReady = true
        let pattern = GuidedPattern(pair: setup.zones[0], and: setup.zones[1])!
        studio.reviewCheck(pattern, responses: pattern.prompts, elapsed: pattern.duration)
        precondition(studio.checkResult?.correct == 8)
        studio.startSurfaceGuide()
        studio.cancelCalibration()
        precondition(studio.checkResult?.correct == 8)

        func complete(_ pad: Int, start: Double, visible: Int = 6, on other: Studio? = nil) {
            let studio = other ?? studio
            precondition(studio.learningZone == pad)
            for j in 0..<6 {
                let t = start + Double(j) * 0.45
                let blank = [UInt8](repeating: 24, count: 160 * 96)
                var pixels = blank
                for y in 34..<58 {
                    for x in 24..<56 { pixels[160 * y + 80 * pad + x] = 210 }
                }
                let wave = ModalImpacts.render(surface: pad * 2, seed: UInt32(j))
                let tap = SurfaceSignature(samples: wave, rate: 48_000)!
                if j < visible {
                    studio.previewGuideFrame(GrayFrame(width: 160, height: 96, pixels: blank, time: t - 0.04))
                    studio.previewGuideFrame(GrayFrame(width: 160, height: 96, pixels: pixels, time: t), tap: tap)
                } else {
                    let other = ModalImpacts.render(surface: 3, seed: UInt32(j))
                    studio.previewGuideTap(at: t, signature: SurfaceSignature(samples: other, rate: 48_000)!)
                }
                precondition(studio.guideMotionTaps == min(visible, j + 1))
            }
            precondition(studio.guideTaps == 6 && studio.reviewZone == pad && studio.setup.zones[pad].visual?.isScene == true)
            precondition(studio.keptPreviousGuide == (visible < 3))
        }

        studio.startSurfaceGuide()
        complete(0, start: 1)
        precondition(studio.checkResult == nil && studio.guidePair == nil)
        studio.continueGuide()
        complete(1, start: 4)
        let learned = studio.setup.zones
        precondition(studio.guideWarning == nil && studio.guidePair?.target == learned[1].id)
        precondition(studio.upcomingPad == nil, "The last pad waits for the player")

        // The same taps without touching the device.
        let free = Studio(previewSetup: setup)
        free.live = true
        free.videoReady = true
        free.startSurfaceGuide()
        complete(0, start: 1, on: free)
        precondition(free.upcomingPad == 1 && free.guideTarget == 1 && free.reviewZone == 0)
        free.previewGuideAdvance(after: Studio.guidePause - 0.5)
        precondition(free.learningZone == nil && free.upcomingPad == 1)
        free.panel = .settings
        free.previewGuideAdvance(after: Studio.guidePause + 1)
        precondition(free.learningZone == nil && free.upcomingPad == 1, "An open sheet holds the guide")
        free.panel = nil
        free.previewGuideAdvance(after: 2 * Studio.guidePause + 2)
        precondition(free.learningZone == 1 && free.upcomingPad == nil && free.guideTaps == 0)
        complete(1, start: 4, on: free)
        precondition(free.upcomingPad == nil && free.setup.zones == learned, "Same result as pressing Next")
        free.previewGuideAdvance(after: 60)
        precondition(free.reviewZone == 1)
        free.cancelCalibration()
        // Retry during the pause stays on the pad. Cancel ends the guide.
        free.startSurfaceGuide()
        complete(0, start: 7, on: free)
        precondition(free.upcomingPad == 1)
        free.continueGuide(retry: true)
        precondition(free.learningZone == 0 && free.upcomingPad == nil && free.guideRun == [0, 1])
        complete(0, start: 10, visible: 2, on: free)
        precondition(free.upcomingPad == nil && free.keptPreviousGuide, "A rejected guide waits")
        free.cancelCalibration()
        free.previewGuideAdvance(after: 60)
        precondition(free.learningZone == nil && free.reviewZone == nil)
        // One pad opened by itself doesn't lead to another.
        free.selected = 0
        free.learnSurface()
        complete(0, start: 13, on: free)
        precondition(free.upcomingPad == nil)
        free.cancelCalibration()
        print("Hands-free guide · pause, open sheet, retry, rejected pad, last pad, single pad and same result verified")
        studio.cameraFallback = true
        studio.checkGuidePair()
        precondition(!studio.checking && studio.reviewZone == 1)
        studio.cameraFallback = false
        studio.continueGuide()
        precondition(!studio.busy && studio.checkResult == nil)
        studio.selected = 1
        studio.learnSurface()
        complete(1, start: 7)
        studio.checkGuidePair()
        precondition(studio.checking && studio.checkedPair && studio.promptZone == 1 && !studio.isCalibrating)
        let reverse = GuidedPattern(pair: learned[1], and: learned[0])!
        studio.finishCheck(responses: reverse.prompts, elapsed: reverse.duration)
        precondition(studio.checkResult?.correct == 8)
        let saved = studio.setup
        studio.selected = 0
        studio.learnSurface()
        complete(0, start: 10, visible: 2)
        precondition(studio.checkResult?.correct == 8 && studio.guideWarning == nil && studio.guidePair == nil)
        studio.checkGuidePair()
        precondition(!studio.checking && studio.setup == saved)
        studio.continueGuide(retry: true)
        precondition(!studio.keptPreviousGuide && studio.guideTaps == 0 && studio.guideMotionTaps == 0)
        studio.cancelCalibration()
        precondition(studio.checkResult?.correct == 8 && studio.setup == saved)
        studio.relearn(learned[0].id)
        complete(0, start: 13, visible: 0)
        precondition(studio.returningToCheck && studio.setup == saved)
        studio.continueGuide(retry: true)
        precondition(studio.returningToCheck && !studio.keptPreviousGuide && studio.guideMotionTaps == 0)
        complete(0, start: 16)
        precondition(studio.guidePair == nil && studio.returningToCheck)
        studio.continueGuide()
        precondition(studio.checking && studio.checkedPair && studio.promptZone == 1)
        studio.finishCheck(responses: reverse.prompts, elapsed: reverse.duration)
        precondition(studio.checkResult?.correct == 8)
        studio.forgetSurface()
        precondition(studio.checkResult == nil && studio.setup.learnedPartner(for: learned[1].id) == nil)
        print("Guide controller · preserved guide on camera loss, retry, Check pair, Check again and forget verified")
        return learned
    }

    /// Learn both pads while the last picture often shows the wrong hand and an
    /// earlier one is always right. The guide should offer the comparison.
    @MainActor static func guideTimingStudio() -> Studio {
        let studio = Studio(previewSetup: .tablePair)
        studio.live = true
        studio.videoReady = true
        studio.startSurfaceGuide()
        for pad in 0..<2 {
            precondition(studio.learningZone == pad && studio.guideTimingOffer == nil)
            var pixels = [UInt8](repeating: 30, count: 160 * 96)
            func move(_ side: Int, _ rows: Range<Int>, by amount: UInt8) {
                for y in rows { for x in (10 + 77 * side)..<(73 + 77 * side) { pixels[160 * y + x] ^= amount } }
            }
            for n in 0..<6 {
                let tap = 1 + Double(pad * 6 + n) * 0.5
                for back in (0...5).reversed() {
                    if back == 3 { move(pad, 70..<72, by: 32) }
                    if back == 0 { move(n < 3 ? 1 - pad : pad, 30..<54, by: 96) }
                    studio.previewGuideFrame(GrayFrame(width: 160, height: 96, pixels: pixels,
                                                       time: tap - 0.002 - Double(back) * 0.04))
                }
                let wave = ModalImpacts.render(surface: pad * 2, seed: UInt32(n))
                studio.previewGuideTap(at: tap, signature: SurfaceSignature(samples: wave, rate: 48_000)!)
            }
            precondition(studio.reviewZone == pad)
            if pad == 0 { studio.continueGuide() }
        }
        return studio
    }

    @MainActor static func verifyGuideTiming() {
        let studio = guideTimingStudio()
        precondition(studio.guideTimingOffer?.framesBack == 3 && studio.guidePair != nil)
        let learned = studio.setup
        // Stopping before the first cue must leave nothing behind.
        studio.tryGuideTiming()
        precondition(studio.checking && studio.activeFrameOffset == 3 && studio.earlierFrames == nil)
        precondition(studio.reviewZone == nil && studio.guideTimingOffer == nil && studio.promptZone == 1)
        studio.finishCheck(responses: [], elapsed: 0)
        precondition(!studio.checking && studio.activeFrameOffset == nil && studio.timingTrial == nil)
        precondition(studio.checkReview == nil && studio.setup == learned)

        let pads = learned.zones
        let pattern = GuidedPattern(pair: pads[1], and: pads[0])!
        let wrong = pattern.prompts.map { Hit($0.time, $0.zone == pads[0].id ? pads[1].id : pads[0].id, 70) }
        for helps in [false, true] {
            let again = guideTimingStudio()
            again.tryGuideTiming()
            again.finishCheck(responses: pattern.prompts, elapsed: pattern.duration,
                              ordinary: helps ? wrong : pattern.prompts)
            precondition(again.panel == .checkResults && again.canUseEarlierMotion == helps)
            again.useEarlierMotion()
            precondition((again.earlierFrames == 3) == helps)
        }
        // A camera restart, rotation or setup change withdraws the offer.
        let restarted = guideTimingStudio()
        restarted.resetPairTiming()
        precondition(restarted.guideTimingOffer == nil && restarted.reviewZone == 1)
        restarted.tryGuideTiming()
        precondition(!restarted.checking)
        let moved = guideTimingStudio()
        moved.setup.zones[0].points[0].x += 0.01
        precondition(moved.guideTimingOffer == nil)
        // So does leaving the guide.
        let edited = guideTimingStudio()
        edited.cancelCalibration()
        edited.tryGuideTiming()
        precondition(!edited.checking)
        print("Guide timing · offer, cancel, same-tap rejection and explicit use verified")
    }

    @MainActor static func verifyGuideHelp() {
        let studio = Studio(previewSetup: .tablePair)
        studio.live = true
        studio.videoReady = true
        let original = studio.setup
        studio.hearSofterTaps()
        precondition(studio.setup == original, "Only a stuck guide can change the setting")
        studio.startSurfaceGuide()
        let pad = studio.learningZone!
        studio.previewGuideSilence(5)
        precondition(studio.guideAdvice == nil)
        studio.hearSofterTaps()
        precondition(studio.setup == original)
        studio.previewGuideSilence(7)
        precondition(studio.guideAdvice == .softer)
        studio.hearSofterTaps()
        precondition(studio.setup.threshold == original.threshold / 2 && studio.guideAdvice == .listening)
        precondition(studio.learningZone == pad, "The guide carries on")
        studio.previewGuideSilence(7)
        precondition(studio.guideAdvice == .closer)
        studio.hearSofterTaps()
        precondition(studio.setup.threshold == original.threshold / 2, "One tested step only")
        studio.continueGuide()
        precondition(studio.guideAdvice == nil && studio.learningZone != nil && studio.learningZone != pad)
        studio.cancelCalibration()
        precondition(studio.guideAdvice == nil && studio.learningZone == nil)
        print("Guide help · patience, one step, carrying on, next pad and cancel verified")
    }

    @MainActor static func verifyMicStops() {
        let studio = Studio(previewSetup: .tablePair)
        func goLive() {
            studio.live = true
            studio.videoReady = true
            studio.message = nil
        }
        goLive()
        let now = studio.previewNow
        studio.previewHeardThrough = -.infinity
        studio.previewPoll(micStarted: now)
        precondition(studio.live, "A mic gets time to start")
        studio.previewPoll(micStarted: now - 11)
        precondition(!studio.live && studio.message?.hasPrefix("The mic stopped") == true)
        goLive()
        studio.previewHeardThrough = now
        studio.previewPoll(micStarted: now - 11)
        precondition(studio.live && studio.message == nil, "New sound keeps play going")
        studio.previewHeardThrough = -.infinity
        studio.previewPoll(micStarted: now - 11)
        precondition(!studio.live, "Resetting the mic clock is not sound")
        goLive()
        studio.previewHeardThrough = nil
        studio.previewPoll(micStarted: now - 11)
        precondition(studio.live, "Camera-only play has no mic to lose")

        // A rest the mic did not hear is not a quiet rest.
        let pair = studio.setup.zones
        let pattern = GuidedPattern(pair: pair[0], and: pair[1])!
        for (lost, kept) in [(0.1, true), (1.5, false)] {
            studio.message = nil
            studio.beginPair(pair[0].id, pair[1].id)
            studio.previewHeardThrough = studio.previewCheckStart + pattern.duration - lost
            studio.finishCheck(responses: pattern.prompts, elapsed: pattern.duration)
            precondition((studio.checkReview != nil) == kept && (studio.message == nil) == kept)
            precondition(!studio.checking)
        }
        print("Mic · start-up, stopped input, camera-only play and unheard rest verified")
    }

    @MainActor static func verifyFastCheck() {
        let studio = Studio(previewSetup: .tablePair)
        let pads = studio.setup.zones.map(\.id)
        studio.beginFastCheck(pads[0], pads[1])
        precondition(studio.fastCheck == nil, "Needs a live mic")
        studio.live = true
        studio.videoReady = true

        // A good slow check offers it. A poor one does not.
        let pattern = GuidedPattern(pair: studio.setup.zones[0], and: studio.setup.zones[1])!
        for wrong in [0, 1, 2] {
            studio.beginPair(pads[0], pads[1])
            let replies = pattern.prompts.enumerated().map { i, cue in
                Hit(cue.time, i < wrong ? pads.first { $0 != cue.zone }! : cue.zone, 70)
            }
            studio.finishCheck(responses: replies, elapsed: pattern.duration)
            precondition((studio.fastPair != nil) == (wrong < 2))
        }
        studio.beginPair(pads[0], pads[1])
        studio.finishCheck(responses: pattern.prompts, elapsed: pattern.duration)
        let pair = studio.fastPair!
        studio.beginFastCheck(pair.0, pair.1)
        precondition(studio.fastChecking && studio.busy && studio.lockSettings && !studio.canRecord)
        precondition(studio.panel == nil && studio.checkReview == nil)
        studio.previewFastNotes([0, 1, 0, 1, 0, 1, 0], gap: 0.1, from: 1)
        precondition(studio.fastCheck?.current == 0 && studio.fastCheck?.phrases[0].miscount == 7)
        studio.previewFastNotes([0, 1, 0, 1, 1, 1, 0, 1], gap: 0.1, from: 5)
        studio.previewFastNotes([0, 0, 1, 1, 0, 0, 1, 1], gap: 0.1, from: 10)
        precondition(!studio.fastChecking && !studio.busy && studio.fastCheck?.right == 15)
        studio.repeatFastCheck()
        precondition(studio.fastChecking && studio.fastCheck?.pads == pads)
        studio.stopLive()
        precondition(studio.fastCheck == nil)
        studio.live = true
        studio.videoReady = true
        studio.beginFastCheck(pads[0], pads[1])
        studio.endFastCheck()
        precondition(studio.fastCheck == nil && studio.canRecord)
        studio.beginFastCheck(pads[0], pads[1])
        studio.setup.zones[0].points[0].x += 0.01
        precondition(studio.fastCheck == nil, "A moved outline is a different setup")
        print("Fast check · offer, lock, retry, score, repeat, cancel and stale setup verified")
    }

    /// Move all carries what the pads learned, loses nothing on the way, and the card opens it.
    @MainActor static func verifyMoveAll(learned visual: VisualProfile) {
        let studio = Studio(previewSetup: .couch)
        studio.live = true
        studio.videoReady = true
        for i in studio.setup.zones.indices { studio.setup.zones[i].visual = visual }
        studio.previewCameraMoved(true)
        precondition(studio.showingCameraMoved)
        studio.fixOutlines()
        precondition(studio.editing && studio.movingAll && !studio.showingCameraMoved)
        let before = studio.setup.zones
        studio.moveAll(by: Point(0.02, -0.01))
        studio.moveAll(by: Point(0.05, -0.02))
        precondition(zip(studio.setup.zones, before).allSatisfy { $0.visual == $1.visual && $0.points != $1.points })
        studio.endMoveAll()
        precondition(studio.setup.zones == before.shifted(by: Point(0.05, -0.02)))
        precondition(studio.setup.zones[0].visual != nil && studio.setup.zones[0].visual != visual)
        // Nothing wears off, even when the pads leave the picture on the way.
        studio.moveAll(by: Point(-0.9, 0.1))
        studio.endMoveAll()
        studio.endMoveAll()
        studio.setup.zones[0].name = "Kick"
        studio.moveAll(by: Point(0.85, -0.08))
        studio.endMoveAll()
        precondition(studio.setup.zones[0].name == "Kick")
        studio.setup.zones[0].name = before[0].name
        precondition(studio.setup.zones == before)
        // Done in the middle of a drag keeps the pads and what they learned together.
        studio.moveAll(by: Point(0.04, 0))
        studio.toggleEditing()
        precondition(!studio.editing && !studio.movingAll && !studio.showingCameraMoved)
        precondition(studio.setup.zones == before.shifted(by: Point(0.04, 0)))
        studio.toggleEditing()
        precondition(studio.editing && !studio.movingAll)
        studio.moveAll(by: Point(0.1, 0))
        precondition(studio.setup.zones == before.shifted(by: Point(0.04, 0)))
        studio.toggleEditing()
        print("Move all · card, drag, far and back, rename, Done mid-drag and single pads verified")
    }

    @MainActor static func verifySetupCoach(learned visual: VisualProfile) {
        let studio = Studio(previewSetup: .couch)
        precondition(!studio.staysAwake)
        studio.live = true
        precondition(studio.staysAwake)
        studio.stopLive()
        precondition(!studio.staysAwake)
        studio.live = true
        studio.videoReady = true
        studio.firstRun = true
        studio.finishIntro(live: true, kit: .pair)
        precondition(studio.setup.name == "Table pair" && !studio.firstRun && studio.panel == nil)
        precondition(studio.coachStep == .outlines && studio.editing)
        // The Zones button and the card's Done both finish this step.
        studio.toggleEditing()
        precondition(studio.coachStep == .speaker && !studio.editing)
        // Reopening the outlines later keeps the player's place.
        studio.toggleEditing()
        precondition(studio.editing && studio.coachStep == nil)
        studio.toggleEditing()
        precondition(studio.coachStep == .speaker)
        // Claps started from Settings show their own prompt, then setup returns.
        studio.calibrate()
        precondition(studio.calibrating && studio.coachStep == nil)
        studio.cancelCalibration()
        precondition(!studio.calibrating && studio.coachStep == .speaker)
        // No click heard: the card says so, keeps the old values and lets the player go on.
        let quiet = studio.setup
        precondition(studio.previewListening)
        studio.testEcho()
        precondition(studio.testingEcho && !studio.previewListening)
        studio.previewEcho(nil)
        precondition(studio.previewListening)
        precondition(studio.noEcho && studio.coachStep == .speaker && studio.message == nil && studio.setup == quiet)
        studio.advanceSetup()
        precondition(studio.coachStep == .learn && !studio.noEcho)
        // A heard click saves its delay and strength, and setup moves on.
        studio.tutorial = .speaker
        studio.previewEcho(nil)
        studio.previewEcho((delay: 0.021, gain: 0.3))
        precondition(studio.coachStep == .learn && !studio.noEcho && studio.setup.bleedDelay == 0.021)
        precondition(abs(studio.setup.bleedGain - 0.465) < 0.001)
        studio.setup.bleedDelay = quiet.bleedDelay
        studio.setup.bleedGain = quiet.bleedGain
        // From Settings there is no card, so a silent result is a message.
        studio.tutorial = nil
        studio.previewEcho(nil)
        precondition(!studio.noEcho && studio.message?.hasPrefix("No click heard") == true)
        studio.message = nil
        studio.tutorial = .learn
        // Skipping every pad still returns to setup, which says what is missing.
        studio.startSurfaceGuide()
        precondition(studio.learningZone == 0 && studio.coachStep == nil)
        studio.continueGuide()
        precondition(studio.learningZone == 1)
        studio.continueGuide()
        precondition(studio.learningZone == nil && studio.coachStep == .ready)
        // Learn can resume from there. Cancel leaves setup.
        studio.startSurfaceGuide()
        precondition(studio.learningZone == 0)
        studio.cancelCalibration()
        precondition(studio.coachStep == nil)
        // Learning outside setup does not open the setup card.
        studio.startSurfaceGuide()
        studio.continueGuide()
        studio.continueGuide()
        precondition(studio.coachStep == nil && studio.learningZone == nil)

        // A new layout takes the speaker result but not the camera lag.
        let device = Studio(previewSetup: .couch)
        device.setup.bleedDelay = 0.031
        device.setup.bleedGain = 0.6
        device.setup.lag = 0.2
        device.choose(.tablePair)
        precondition(device.setup.bleedDelay == 0.031 && device.setup.bleedGain == 0.6 && device.setup.lag == 0)
        var own = Setup.desk
        own.bleedGain = 0.3
        device.choose(own)
        precondition(device.setup == own, "A layout keeps its own result")
        precondition(device.cameraTimed, "Assume frame times until the camera shows otherwise")
        device.previewDelivery(waiting: false, timestamps: false)
        precondition(!device.cameraTimed)
        device.previewDelivery(waiting: false)
        precondition(device.cameraTimed)

        // Resuming visits only the pads that are left, and returns to setup.
        let partial = Studio(previewSetup: .couch)
        partial.live = true
        partial.videoReady = true
        let left = [2, 4, 7]
        for i in partial.setup.zones.indices where !left.contains(i) { partial.setup.zones[i].visual = visual }
        partial.tutorial = .ready
        precondition(partial.unlearnedPads == left && partial.padsToLearn == left)
        partial.startSurfaceGuide()
        for i in left {
            precondition(partial.learningZone == i && partial.guideRun == left)
            partial.continueGuide()
        }
        precondition(partial.learningZone == nil && partial.coachStep == .ready)
        // One pad opened by itself still counts every pad, and so does a full repeat.
        partial.selected = 4
        partial.learnSurface()
        precondition(partial.guideRun == partial.guideZones)
        partial.cancelCalibration()
        for i in left { partial.setup.zones[i].visual = visual }
        partial.startSurfaceGuide()
        precondition(partial.learningZone == 0 && partial.guideRun == partial.guideZones)
        partial.cancelCalibration()

        // Quick start later keeps the setup in use.
        studio.finishIntro(live: true, kit: .couch)
        precondition(studio.setup.name == "Table pair" && studio.coachStep == .outlines && studio.editing)
        studio.stopLive()
        precondition(!studio.editing && studio.tutorial == nil)
        print("Setup coach · kit choice, outlines, skips, finish, resuming, cancel and stop verified")
    }

    @MainActor static func verifyPairRecording() throws -> (PlaytestMetadata, PlaytestMetadata) {
        let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let studio = Studio(previewSetup: .tablePair, padDirectory: temp)
        studio.live = true
        studio.videoReady = true
        studio.preferences.countIn = true
        studio.recordPair("snare", "snare")
        studio.recordPair("snare", "missing")
        studio.beginPair("snare", "hiHat")
        precondition(studio.checking && studio.previewRecording == nil)
        studio.finishTake()
        precondition(!FileManager.default.fileExists(atPath: temp.path))
        studio.recordPair("snare", "hiHat")
        let take = studio.previewRecording!
        precondition(studio.guiding && studio.recordingPair && !studio.checking && !studio.countingIn)
        precondition(take.pattern.duration == 9.9 && studio.promptZone == 1)
        studio.beginPair("hiHat", "snare")
        precondition(studio.previewRecording === take && !studio.checking)
        let gray = GrayFrame(width: 4, height: 4, pixels: Array(0..<16), time: take.start + 0.1)
        try take.append(gray)
        [Float](repeating: 0, count: 115200).withUnsafeBufferPointer { take.append(time: take.start, pcm: $0) }
        studio.finishTake()
        let partial = studio.savedPair!
        precondition(partial.score.prompts == 1 && partial.pair?.complete == false && !studio.recordingPair)
        precondition(!studio.busy && studio.savedLabels == 0)
        let saved = try Session.read(studio.lastTake!)
        precondition(saved.source == "pair" && saved.playtest?.freePlayStart == nil)
        studio.beginTake()
        precondition(studio.countingIn && !studio.recordingPair && studio.savedPair == nil)
        studio.finishTake()
        studio.preferences.countIn = false
        studio.beginTake()
        precondition(studio.previewRecording?.pattern.freePlayStart != nil && !studio.recordingPair)
        studio.finishTake()
        precondition(!studio.guiding && studio.message != nil)
        studio.beginPair("snare", "hiHat")
        precondition(studio.checking && !studio.guiding && studio.previewRecording == nil)
        studio.finishTake()
        let url = temp.appending(path: "Generated.drumsession")
        _ = try Synthetic.recordPair(at: url, quantum: 32, skipping: [3])
        let full = try Session.read(url).playtest!
        precondition(full.pair?.complete == true && full.score.correct == 7 && full.score.prompts == 8)
        print("Pair recording · check privacy, invalid pads, count-in, partial save and recovery verified")
        return (full, partial)
    }

    /// Returns a full take and one where only the first phrase was heard.
    @MainActor static func verifyPhraseRecording() throws -> (PlaytestMetadata, PlaytestMetadata) {
        let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let studio = Studio(previewSetup: .tablePair, padDirectory: temp)
        studio.recordPhrases("snare", "hiHat")
        precondition(studio.previewRecording == nil, "Needs a live mic")
        studio.live = true
        studio.videoReady = true
        studio.recordPhrases("snare", "snare")
        studio.recordPhrases("snare", "missing")
        precondition(studio.previewRecording == nil && !FileManager.default.fileExists(atPath: temp.path))

        func start() throws -> SessionRecorder {
            studio.recordPhrases("snare", "hiHat")
            let take = studio.previewRecording!
            precondition(studio.guiding && studio.recordingPhrases && !studio.recordingPair && studio.fastCheck == nil)
            try take.append(GrayFrame(width: 4, height: 4, pixels: Array(0..<16), time: take.start + 0.1))
            [Float](repeating: 0, count: 48000 * 25).withUnsafeBufferPointer { take.append(time: take.start, pcm: $0) }
            studio.previewRecording(at: take.pattern.freePlayStart! + 0.01)
            precondition(studio.freePlaying && studio.fastChecking && studio.fastCheck?.pads == ["snare", "hiHat"])
            return take
        }
        // Ending the last phrase saves the take with no extra button.
        var take = try start()
        let free = take.start + take.pattern.freePlayStart!
        studio.previewFastNotes([0, 1, 1, 1, 0, 1, 0, 1], gap: 0.12, from: free + 1)
        precondition(studio.guiding && studio.fastCheck?.current == 1)
        studio.previewFastNotes([0, 0, 1, 1, 0, 1, 1, 1], gap: 0.12, from: free + 4, ending: false)
        studio.previewPhraseEnd(at: free + 6)
        precondition(!studio.guiding && !studio.busy && studio.fastCheck == nil)
        let full = studio.savedPhrases!
        precondition(full.phrases?.map(\.right) == [7, 7] && full.score.prompts == 12)
        let onDisk = try Session.read(studio.lastTake!)
        precondition(onDisk.playtest?.phrases == full.phrases)
        // Finish and a stopped session both keep the phrases that had ended.
        var partial: PlaytestMetadata?
        for stop in [false, true] {
            take = try start()
            studio.previewFastNotes([0, 1, 0, 1, 0, 1, 0, 1], gap: 0.12, from: take.start + take.pattern.freePlayStart! + 1)
            studio.previewFastNotes([0, 0, 1], gap: 0.12, from: take.start + take.pattern.freePlayStart! + 4, ending: false)
            if stop { studio.stopLive() } else { studio.endFastCheck() }
            precondition(!studio.guiding && studio.fastCheck == nil)
            let saved = try Session.read(studio.lastTake!)
            precondition(saved.playtest?.phrases?.map(\.right) == [8])
            partial = saved.playtest
            studio.live = true
            studio.videoReady = true
        }
        // The ordinary recording is unchanged.
        studio.preferences.countIn = false
        studio.beginTake()
        precondition(!studio.recordingPhrases && studio.savedPhrases == nil)
        studio.previewRecording(at: studio.previewRecording!.pattern.freePlayStart! + 0.01)
        precondition(studio.freePlaying && studio.fastCheck == nil)
        studio.finishTake()
        print("Phrase recording · invalid pads, automatic save, partial save, stop and ordinary take verified")
        return (full, partial!)
    }

    @MainActor static func main() throws {
        let pairTakes = try verifyPairRecording()
        let phraseTakes = try verifyPhraseRecording()
        let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        verifyLoopControls()
        try verifyTiming()
        verifySensitivity()
        verifyScrapes()
        try verifySurfaceTrial()
        try verifyAdjustmentReview()
        try verifyPadTake()
        try verifyLiveMIDI()
        try verifyDamping()
        try verifySetups()
        try verifyPairCheck()
        let learnedPair = try verifyLearnedPair()
        verifyGuideTiming()
        verifyMoveAll(learned: learnedPair[0].visual!)
        verifySetupCoach(learned: learnedPair[0].visual!)
        verifyGuideHelp()
        verifyFastCheck()
        verifyMicStops()
        let timingOffer = guideTimingStudio().guideTimingOffer
        let labels = URL(fileURLWithPath: "eval/labels/couch-drums-labels.json")
        let hits = try JSONDecoder().decode([Hit].self, from: Data(contentsOf: labels))
        guard
            let frame = NSImage(contentsOfFile: "build/screenshots/camera.png")?.cgImage(
                forProposedRect: nil, context: nil, hints: nil)
        else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let time = 971.0 / 60
        for (phone, starter) in [(false, false), (true, false), (false, true), (true, true)] {
            // Keep the lower-right caption outside the preview and convert the original
            // points to this exact crop. No edits to the pipeline or the saved template.
            var setup = starter ? Setup.starter : Setup.couch
            for i in setup.zones.indices {
                setup.zones[i].points = setup.zones[i].points.map {
                    Point($0.x * 1534 / Double(frame.width), $0.y * 718 / Double(frame.height))
                }
            }
            let studio = Studio(previewSetup: setup, padDirectory: temp)
            studio.live = true
            studio.videoReady = true
            studio.previewImage = frame
            studio.aspect = Double(frame.width) / Double(frame.height)
            studio.snapshotTime = time + 0.006
            studio.cameraLabel = "Camera · 60 fps target"
            studio.history = hits.prefix { $0.time <= time + 0.001 }.suffix(32).compactMap { hit in
                guard let zone = studio.setup.zones.first(where: { $0.id == hit.zone }) else { return nil }
                return Studio.Flash(
                    zone: zone.id, name: zone.name, velocity: hit.velocity, time: hit.time,
                    instrument: zone.instrument)
            }
            if phone {
                studio.preferences.buffer = 64
                studio.setup.bleedDelay = 0.004
            } else {
                // Measured 32-frame trial in eval/r6/audio.txt. No fabricated phone numbers.
                studio.inputName = "MacBook Pro Microphone"
                studio.outputName = "MacBook Pro Speakers"
                studio.sessionInput = (26 + 1439) / 48000.0
                studio.sessionOutput = (60 + 690) / 48000.0
                studio.latency = (CommandLine.arguments.dropFirst().first.flatMap(Double.init) ?? 3.585667) / 1000
                studio.acousticPeak = 0.047397542
            }
            let setupsStudio = Studio(previewSetup: .couch)
            setupsStudio.add(.starter)
            setupsStudio.add(.tablePair)
            setupsStudio.rename(setupsStudio.setup.id, to: "Kitchen table")
            var tuned = Setup.couch
            tuned.sounds[0].channels[tuned.zones[2].id] = {
                var mix = Mix(.snare)
                mix.pan = -0.3
                mix.tuning = 2.5
                mix.damping = 0.65
                return mix
            }()
            let soundStudio = Studio(previewSetup: tuned)
            soundStudio.selected = 2
            // Whole settings pages, including what normally scrolls.
            let longPages = StudioSettings.Page.allCases.map { "long-" + $0.rawValue.lowercased() }
                + ["audio", "camera", "playing"].map { "long-" + $0 + "-advanced" }
                + ["audio", "playing", "practice"].map { "long-" + $0 + "-stopped" }
                + ["audio", "playing", "practice"].map { "long-" + $0 + "-no-mic" }
            for view
                in (starter ? ["starter"] : phone
                ? ["outlines", "small-outlines", "wide-outlines", "move-all", "small-move-all", "wide-move-all", "moved", "small-moved", "wide-moved", "small-live", "wide-live", "live", "guide-next", "small-guide-next", "wide-guide-next", "guide-quiet", "guide-softer", "small-guide-quiet", "small-guide-closer", "wide-guide-quiet", "phrase-tap", "phrase-play", "phrase-saved", "small-phrase-play", "small-phrase-saved", "small-phrase-partial", "wide-phrase-play", "wide-phrase-saved", "fast-start", "fast-retry", "fast-result", "small-fast-start", "small-fast-result", "wide-fast-result", "fast-offer", "welcome", "small-welcome", "first-welcome", "small-first-welcome", "wide-first-welcome", "coach-place", "small-coach-place", "wide-coach-place", "coach-speaker", "small-coach-speaker", "wide-coach-speaker", "coach-silent", "small-coach-silent", "wide-coach-silent", "resume-guide", "coach-learn", "small-coach-learn", "coach-ready", "small-coach-ready", "wide-coach-ready", "coach-partial", "small-coach-partial", "small-mic-shift", "small-mic-shifts", "wide-mic-shift", "small-live-midi", "wide-live-midi", "small-live-midi-saved", "small-relearn-guide-review", "small-retake-guide-review", "wide-retake-guide-review", "small-guide-gap", "wide-guide-gap", "small-surface-recheck", "small-timing-recheck", "wide-surface-recheck", "small-surface-missing", "small-scrape-offer", "small-scrape-compare", "small-scrape-rebound", "wide-scrape-compare", "small-scrape-cue", "small-pair-options", "small-pair-take", "small-pair-saved", "small-pair-partial", "wide-pair-take", "wide-pair-saved", "small-camera", "camera-lag", "camera-unknown", "small-camera-wait", "wide-camera", "camera", "small-camera-unknown", "check", "result", "pair-review", "mic-offer", "mic-comparison", "small-mic-offer", "small-mic-comparison", "small-mic-tie", "wide-mic-tie", "timing-offer", "small-timing-offer", "timing-comparison", "small-timing-comparison", "small-surface-offer", "small-surface-comparison", "small-surface-spoiled", "wide-surface-spoiled", "small-pair-ready", "small-pair-tap", "wide-pair-ready", "wide-pair-tap", "pair-rest", "small-scrape-soft", "record", "free", "saved", "practice", "guide", "small-guide-review", "wide-guide-review", "small-weak-guide-review", "wide-weak-guide-review", "small-pair-guide-review", "wide-pair-guide-review", "small-conflict-guide-review", "small-fix-guide-review", "conflict-guide-review", "fix-guide-review", "wide-conflict-guide-review", "wide-fix-guide-review", "ensemble", "pads", "felt", "center", "wide-pads", "small-result", "beats", "wide-beats", "small-beats", "midi", "wide-midi", "small-midi", "loop", "wide-loop", "small-loop", "small-playing-loop", "small-saved-loop", "small-retry-loop", "wide-saved-loop", "saved-midi", "landscape", "settings", "connect", "paired", "setups", "small-setups", "wide-setups", "sounds", "small-sounds", "wide-sounds", "sounds-editing"] + longPages + longPages.map { "small-" + $0 }
                : ["outlines", "move-all", "moved", "live", "guide-next", "guide-quiet", "guide-softer", "guide-closer", "phrase-tap", "phrase-play", "phrase-saved", "phrase-partial", "fast-start", "fast-retry", "fast-result", "fast-missed", "fast-offer", "welcome", "first-welcome", "coach-partial", "coach-place", "coach-speaker", "coach-silent", "resume-guide", "coach-learn", "coach-ready", "mic-shift", "live-midi", "live-midi-saved", "retake-guide-review", "guide-gap", "surface-recheck", "timing-recheck", "scrape-offer", "scrape-compare", "scrape-rebound", "pair-options", "pair-take", "pair-saved", "camera", "camera-lag", "check", "result", "pair-review", "mic-offer", "mic-comparison", "mic-tie", "timing-offer", "timing-comparison", "surface-offer", "surface-comparison", "surface-spoiled", "pair-ready", "pair-tap", "pair-rest", "scrape-soft", "record", "free", "saved", "practice", "guide", "guide-review", "weak-guide-review", "pair-guide-review", "conflict-guide-review", "fix-guide-review", "ensemble", "pads", "felt", "center", "beats", "midi", "loop", "saved-loop", "retry-loop", "saved-midi", "settings", "connect", "paired", "setups", "sounds"] + longPages)
            {
                if let only = ProcessInfo.processInfo.environment["RENDER_ONLY"],
                    !only.split(separator: ",").contains(where: { $0 == view }) { continue }
                let weak = view.hasSuffix("weak-guide-review")
                let fix = view.hasSuffix("fix-guide-review")
                let mixed = fix || view.hasSuffix("conflict-guide-review")
                let kept = view.hasSuffix("retake-guide-review")
                let gap = view.hasSuffix("guide-gap")
                let neutral = view.hasSuffix("pair-guide-review") || kept
                let previousZones = studio.setup.zones
                if weak || neutral || mixed {
                    let pair = setup.zones.filter { $0.id == "snare" || $0.id == "hiHat" }
                    if neutral || mixed {
                        studio.setup.zones = learnedPair.map { learned in
                            var pad = pair.first { $0.id == learned.id }!
                            pad.visual = learned.visual
                            return pad
                        }
                    } else {
                        studio.setup.zones = pair
                    }
                }
                defer { if studio.setup.zones != previousZones { studio.setup.zones = previousZones } }
                let moving = view.hasSuffix("guide-next")
                let help = ["guide-quiet", "guide-softer", "guide-closer"].first { view.hasSuffix($0) }
                studio.learningZone = view == "guide" || gap || help != nil ? setup.zones.firstIndex { $0.id == "snare" } : nil
                let reviewing = view.hasSuffix("guide-review") || moving
                studio.reviewZone = reviewing ? studio.setup.zones.firstIndex { $0.id == "snare" } : nil
                // The longest header: a long name, Retry and the way back to the check.
                let relearning = view.hasSuffix("relearn-guide-review")
                if relearning { studio.reviewZone = studio.setup.zones.firstIndex { $0.id == "floorTom" } }
                studio.previewReturning(to: relearning ? GuidedPattern(playtest: setup, quick: true) : nil)
                defer { studio.previewReturning(to: nil) }
                studio.guideWarning = reviewing && !neutral && !moving && !relearning ? .init(
                    target: "snare", rival: "hiHat",
                    finding: weak ? .weak(2) : .conflict(5), reviewed: 6) : nil
                studio.guideTaps = reviewing ? 6 : gap ? 4 : view == "guide" || help != nil ? 3 : 0
                studio.previewTimingOffer(fix ? timingOffer : nil)
                studio.previewGuideCoverage(kept ? 2 : gap ? 1 : studio.guideTaps, kept: kept)
                studio.previewUpcoming(moving ? setup.zones.firstIndex { $0.id == "floorTom" } : nil)
                studio.previewGuideAdvice(help.map { $0 == "guide-quiet" ? .softer : $0 == "guide-softer" ? .listening : .closer })
                let connect = view == "connect" || view == "paired"
                let longPage = StudioSettings.Page.allCases.first { view.contains("long-" + $0.rawValue.lowercased()) }
                studio.previewPairOptions = view.hasSuffix("pair-options")
                let settings = ["settings", "practice", "ensemble"].contains(view) || connect
                    || view.contains("camera") || studio.previewPairOptions || longPage != nil
                studio.setup.ensemble = view == "ensemble" ? true : nil
                let page: StudioSettings.Page = longPage ?? (connect ? .connect : view == "practice" || studio.previewPairOptions ? .practice
                    : view == "ensemble" ? .playing : view.contains("camera") ? .camera : .audio)
                // Synthetic responses are only used to lay out preview states.
                let demo = GuidedPattern(playtest: setup, quick: true)
                var replies = Array(demo.prompts.dropLast(2))
                replies[3].zone = demo.prompts[0].zone
                replies.append(Hit(replies[1].time + 0.08, replies[1].zone, 60))
                studio.checking = view == "check"
                studio.progress = studio.checking
                    ? PromptScore(pattern: demo, responses: replies, elapsed: demo.prompts[7].time) : nil
                studio.dismissResult()
                if view.hasSuffix("result") {
                    studio.reviewCheck(demo, responses: replies, elapsed: demo.duration)
                } else if view == "pair-review",
                    let first = setup.zones.first(where: { $0.instrument == .snare }),
                    let second = setup.zones.first(where: { $0.instrument == .hiHat }),
                    let pair = GuidedPattern(pair: first, and: second)
                {
                    var attempts = Array(pair.prompts.dropLast())
                    attempts[3].zone = first.id
                    attempts.append(Hit(pair.duration - 1, first.id, 80))
                    studio.reviewCheck(pair, responses: attempts, elapsed: pair.duration)
                }
                studio.previewCameraMoved(view.hasSuffix("moved"))
                studio.guiding = view == "record" || view == "free"
                studio.freePlaying = view == "free"
                studio.savedLabels = view == "saved" ? 51 : nil
                studio.lastTake = view == "saved" ? URL(fileURLWithPath: "/preview.drumsession") : nil
                studio.promptZone = view == "record" || studio.checking
                    ? setup.zones.firstIndex { $0.id == demo.prompts[7].zone } : nil
                if let i = studio.promptZone {
                    studio.prompt = "Tap · \(setup.zones[i].name) · \(studio.checking ? "2/2" : "2/6")"
                } else { studio.prompt = studio.freePlaying ? "Free play · 24s left" : "" }
                if connect {
                    studio.sensor = !phone || view == "paired"
                    studio.pairingCode = phone ? "" : "0123456789ABCDEF0123456789ABCDEF"
                    studio.linkStatus = view == "paired" ? "Paired" : "Waiting for iPhone"
                }
                let loop = view.hasSuffix("loop")
                studio.padLoop = view == "small-loop" ? .recording(7, full: false)
                    : loop ? .playing(12, full: false) : .idle
                let liveMIDI = view.contains("live-midi")
                let midi = view.hasSuffix("midi") && !liveMIDI
                studio.padStatus = view.hasSuffix("saved-loop") ? .saved(12, URL(fileURLWithPath: "/preview.mid"))
                    : view.hasSuffix("retry-loop") ? .retry(12)
                    : view == "saved-midi" || view.hasSuffix("live-midi-saved") ? .saved(36, URL(fileURLWithPath: "/preview.mid"))
                    : midi || liveMIDI ? .recording(36) : .idle
                let beats = ["beats", "wide-beats", "small-beats", "small-midi", "wide-midi", "small-loop", "wide-loop", "small-playing-loop",
                             "small-saved-loop", "small-retry-loop", "wide-saved-loop"].contains(view)
                studio.metronome = beats
                studio.preferences.beatGrid = beats ? .eighth : .quarter
                if beats {
                    studio.beatGuide = BeatGuide()
                    for (i, drift) in [-0.04, 0.024, 0.011, -0.024, 0.032, 0.06, -0.012, -0.018].enumerated() {
                        let t = Double(i + 1) * 30 / Double(studio.preferences.bpm) + drift
                        studio.beatGuide.observe(time: t, origin: 0, bpm: studio.preferences.bpm, grid: .eighth)
                    }
                }
                let manual = loop || midi || beats || ["pads", "felt", "center", "wide-pads"].contains(view)
                studio.setup.activeSound = view == "felt" ? (studio.setup.sounds.firstIndex { $0.kit == .felt } ?? 0) : 0
                studio.videoReady = !manual
                studio.live = !manual
                if !manual {
                    studio.previewDelivery(waiting: view.hasSuffix("camera-wait"),
                                           timestamps: !view.hasSuffix("camera-unknown"))
                }
                studio.preferences.padResponse = !manual ? .fixed : view == "center" ? .center : .height
                let wide = view == "landscape" || view.hasPrefix("wide-")
                let phraseTake = view.hasSuffix("phrase-tap") || view.hasSuffix("phrase-play")
                if phraseTake {
                    studio.recordPhrases("hiHat", "snare")
                    let pattern = studio.previewRecording!.pattern
                    if view.hasSuffix("phrase-play") {
                        studio.previewRecording(at: pattern.freePlayStart! + 0.01)
                        studio.previewFastNotes([0, 1, 0], gap: 0.1, from: 1, ending: false)
                    } else {
                        studio.previewRecording(at: pattern.prompts[2].time)
                    }
                } else if view.hasSuffix("phrase-saved") || view.hasSuffix("phrase-partial") {
                    studio.previewRecordedPhrases(view.hasSuffix("phrase-saved") ? phraseTakes.0 : phraseTakes.1)
                }
                let pairTake = view.hasSuffix("pair-take")
                if pairTake {
                    studio.recordPair("snare", "hiHat")
                    precondition(studio.recordingPair)
                } else if view.hasSuffix("pair-saved") || view.hasSuffix("pair-partial") {
                    studio.previewRecordedPair(view.hasSuffix("pair-saved") ? pairTakes.0 : pairTakes.1)
                }
                let pairCue = view.hasSuffix("pair-ready") || view.hasSuffix("pair-tap") || view.hasSuffix("pair-rest")
                if pairCue {
                    let first = setup.zones.first { $0.id == "snare" }!
                    let second = setup.zones.first { $0.id == "hiHat" }!
                    let pair = GuidedPattern(pair: first, and: second)!
                    studio.beginPair(first.id, second.id)
                    let tap = view.hasSuffix("pair-tap")
                    studio.previewPrompt(at: pair.prompts[5].time - (tap ? 0 : 0.25))
                    precondition(studio.tapPrompt == tap && studio.prompt.hasSuffix("4/4"))
                    precondition(studio.promptZone.map { setup.zones[$0].id } == first.id && studio.restPrompt == nil)
                    if view.hasSuffix("pair-rest") {
                        studio.previewPrompt(at: pair.restStart! + 0.5)
                        precondition(studio.promptZone == nil && studio.restPrompt == "Rest · 2s left")
                    }
                }
                let soft = view.hasSuffix("scrape-soft")
                let scrapeCue = view.hasSuffix("scrape-cue") || soft
                if scrapeCue {
                    studio.beginScrapeCheck("snare", "hiHat")
                    studio.previewPrompt(at: soft ? 1.5 : 10.5)
                    precondition(studio.tapPrompt == soft && (studio.restPrompt == nil) == soft)
                }
                let scrapeReview = view.contains("scrape-") && !scrapeCue
                if scrapeReview {
                    scrapeRun(studio, repeatTrial: !view.hasSuffix("offer"), late: view.hasSuffix("rebound"))
                }
                let micReview = view.contains("mic-")
                if micReview {
                    sensitivityCheck(studio, lower: view.hasPrefix("small-"),
                                     repeatTrial: !view.hasSuffix("offer"), tied: view.hasSuffix("tie"),
                                     shifted: view.hasSuffix("shift") ? 1 : view.hasSuffix("shifts") ? 3 : 0)
                }
                let timingReview = view.contains("timing-")
                let surfaceReview = view.contains("surface-")
                let fast = view.contains("fast-")
                let fastOffer = view.hasSuffix("fast-offer")
                if fast && !fastOffer {
                    studio.beginFastCheck("hiHat", "snare")
                    if view.hasSuffix("start") {
                        studio.previewFastNotes([0, 1, 0], gap: 0.1, from: 1, ending: false)
                    } else if view.hasSuffix("missed") {
                        for t in [1.0, 5, 10, 15] { studio.previewFastNotes([0, 1, 0, 1, 0, 1], gap: 0.1, from: t) }
                    } else {
                        studio.previewFastNotes([0, 1, 0, 1, 0, 1, 0], gap: 0.1, from: 1)
                        if view.hasSuffix("result") {
                            studio.previewFastNotes([0, 1, 1, 1, 0, 1, 0, 1], gap: 0.13, from: 5)
                            studio.previewFastNotes([0, 0, 1, 1, 0, 1, 1, 0], gap: 0.13, from: 10)
                        }
                    }
                } else if fastOffer {
                    let first = setup.zones.first { $0.id == "snare" }!, second = setup.zones.first { $0.id == "hiHat" }!
                    let pair = GuidedPattern(pair: first, and: second)!
                    studio.beginPair(first.id, second.id)
                    studio.finishCheck(responses: pair.prompts, elapsed: pair.duration)
                }
                let sheet = fastOffer || micReview || scrapeReview || timingReview || surfaceReview || view == "pair-review"
                let reviewStudio = surfaceReview ? try surfaceStudio() : timingReview ? Studio(previewSetup: .tablePair) : studio
                if view.hasSuffix("-recheck") || view.hasSuffix("surface-missing") {
                    reviewStudio.live = true
                    reviewStudio.videoReady = true
                    recheckAdjustment(reviewStudio, surface: surfaceReview, mixed: surfaceReview,
                                      missing: view.hasSuffix("-missing"))
                } else if surfaceReview {
                    surfaceCheck(reviewStudio, repeatTrial: !view.hasSuffix("offer"), spoil: view.hasSuffix("spoiled"))
                } else if timingReview {
                    reviewStudio.live = true
                    reviewStudio.videoReady = true
                    timingCheck(reviewStudio, repeatTrial: view.hasSuffix("comparison"))
                }
                // A delay left over from the old clap step.
                let leftover = view.hasSuffix("camera-lag")
                if leftover { studio.setup.lag = 0.201 }
                defer { if leftover { studio.setup.lag = 0 } }
                let coached = view.contains("coach-")
                studio.tutorial = !coached ? nil : view.hasSuffix("place") ? .outlines
                    : view.hasSuffix("speaker") || view.hasSuffix("silent") ? .speaker : view.hasSuffix("learn") ? .learn : .ready
                if view.hasSuffix("coach-silent") { studio.previewEcho(nil) }
                defer { if view.hasSuffix("coach-silent") { studio.advanceSetup() } }
                studio.firstRun = view.hasSuffix("first-welcome")
                studio.editing = view.hasSuffix("coach-place") || view.hasSuffix("outlines") || view.hasSuffix("move-all")
                studio.movingAll = view.hasSuffix("move-all")
                if view.hasSuffix("coach-ready") || view.hasSuffix("coach-partial") {
                    for i in setup.zones.indices.dropFirst(view.hasSuffix("partial") ? 3 : 0) {
                        studio.setup.zones[i].visual = learnedPair[0].visual
                    }
                }
                // Three pads are left. Start learning, then move on once.
                let resume = view.hasSuffix("resume-guide")
                if resume {
                    for i in setup.zones.indices where ![2, 4, 7].contains(i) {
                        studio.setup.zones[i].visual = learnedPair[0].visual
                    }
                    studio.startSurfaceGuide()
                    studio.continueGuide()
                }
                defer { if resume { studio.cancelCalibration() } }
                if view.hasSuffix("first-welcome") || view.hasSuffix("-stopped") { studio.live = false }
                if longPage != nil { studio.sensor = false; studio.linkStatus = "" }
                let trigger = studio.setup.trigger
                if view.hasSuffix("-no-mic") { studio.setup.trigger = .camera }
                defer { if studio.setup.trigger != trigger { studio.setup.trigger = trigger } }
                let welcome = view.hasSuffix("welcome")
                let setups = view.hasSuffix("setups")
                let sounds = view.contains("sounds")
                soundStudio.editing = view.hasSuffix("sounds-editing")
                let canvas = Group {
                    if setups {
                        SetupsSheet(studio: setupsStudio, compact: phone)
                    } else if sounds {
                        SoundSheet(studio: soundStudio, compact: phone)
                    } else if welcome {
                        Welcome(studio: studio, compact: phone)
                    } else if sheet, let report = reviewStudio.checkReview {
                        CheckResults(studio: reviewStudio, report: report, compact: phone)
                    } else if settings {
                        StudioSettings(studio: studio, compact: phone, initialPage: page, showAdvanced: view.hasSuffix("-advanced"),
                                       height: longPage == nil ? 708 : 1700)
                    } else {
                        Console(studio: studio, compact: phone)
                    }
                }
                // What an iPhone leaves inside its safe areas: 393 by 852 upright and on its
                // side, and the zoomed 320 by 568 screen.
                .frame(
                    width: view.hasPrefix("small-") ? 320 : wide ? 734 : phone ? 393 : welcome || setups || sounds ? nil : sheet ? 490 : settings ? 770 : 1120,
                    height: longPage != nil ? 1700 : view.hasPrefix("small-") ? 548 : wide ? 372 : phone ? 759 : welcome || setups || sounds ? nil : sheet ? 570 : settings ? 708 : 790
                )
                .background(Color.console).environment(\.colorScheme, .dark).tint(.ember)
                PhoneText.on = phone
                defer { PhoneText.on = false }
                let renderer = ImageRenderer(content: canvas.phoneDefaults(phone))
                renderer.scale = 2
                guard let image = renderer.cgImage,
                    let png = NSBitmapImageRep(cgImage: image)
                        .representation(using: .png, properties: [:])
                else { throw CocoaError(.fileWriteUnknown) }
                let url = URL(
                    fileURLWithPath:
                        "build/screenshots/r10-\(phone ? PhoneText.large ? "iosxl" : "ios" : "mac")-\(view).png")
                try png.write(to: url)
                if pairCue || pairTake || phraseTake || scrapeCue { studio.finishTake() }
                studio.endFastCheck()
                if pairTake || phraseTake { studio.message = nil }
                print(url.path)
            }
        }
    }
}
