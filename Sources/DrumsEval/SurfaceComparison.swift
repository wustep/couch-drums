import CouchDrumsCore
import Foundation

/// Replay the optional control-queue classifier against the *same* onsets
/// and camera deadlines as vision. Never feed labels or later video to it.
func compareSurfaces(
    _ trial: Trial, take: Replay, sounds: [SurfaceSignature?], visual: Score, span: Range<Double>,
    ms: Int, prefix: String = ""
) throws {
    let env = ProcessInfo.processInfo.environment
    guard env["COUCH_COMPARE_SURFACE"] == "1" else { return }
    var setup = take.session.setup
    guard let root = env["COUCH_TRACE"], setup.lookAhead == 0, setup.learnedSurfaces == 0,
        setup.trigger == .fused, setup.zones.allSatisfy({ !$0.cameraOnly }),
        setup.zones.count == sounds.count, trial.onsets.count == trial.proposals.count
    else { throw BenchError.invalid }
    for i in setup.zones.indices { setup.zones[i].acoustic = sounds[i] }
    let ready = setup.learnedSurfaces >= 2
    setup.useSurfaceAudio = ready
    let rate = take.session.rate
    let window = Int((0.005 * rate).rounded())
    var notes = [Hit]()
    var changed = 0, truncated = 0, onsets = 0, singles = 0
    for (time, focus) in zip(trial.onsets, trial.proposals) where span.contains(time) {
        onsets += 1
        if focus.zones.count == 1 { singles += 1 }
        // A pending live impact cannot finish without its final samples.
        if ready && Int((time * rate).rounded()) + window > take.mic.count {
            truncated += 1
            continue
        }
        let sample = ready ? SceneRun.signature(take, at: time) : nil
        let routes = setup.surfaceRoutes(focus: focus, signature: sample)
        if routes != focus.zones {
            guard ready, focus.zones.count <= 1 else { throw BenchError.invalid }
            changed += 1
        }
        // No amplitude inference. Hash only timing and pad assignment.
        for i in routes { notes.append(Hit(time, setup.zones[i].id, 0)) }
    }
    let refs = visual.pairs.map { $0.reference }
    let score = Score(reference: refs, predicted: notes)
    let wait = ready ? Double(window) / rate : 0
    let played = Score(reference: refs, predicted: notes.map { Hit($0.time + wait, $0.zone, 0) })
    var fixed = 0, spoiled = 0
    for (a, b) in zip(visual.pairs, score.pairs) {
        guard a.reference == b.reference else { throw BenchError.invalid }
        let before = a.reference.zone == a.prediction?.zone
        let after = b.reference.zone == b.prediction?.zone
        if !before && after { fixed += 1 }
        if before && !after { spoiled += 1 }
    }
    guard score.correctZone == visual.correctZone + fixed - spoiled else { throw BenchError.invalid }
    let counts = [
        "lag_ms": ms, "profiles": setup.learnedSurfaces, "pads": setup.zones.count,
        "active": ready ? 1 : 0, "triggers": onsets, "singles": singles, "truncated": truncated,
        "rerouted": changed, "expected": score.expected, "chords": score.chords().total,
        "vision": visual.correctZone, "emitted": score.detected, "matched": score.matched,
        "correct": score.correctZone, "complete": score.chords().complete, "fixed": fixed, "spoiled": spoiled,
        "delayed_correct": played.correctZone, "delayed_matched": played.matched,
    ]
    let path = URL(fileURLWithPath: root).appendingPathComponent(prefix + "surface-\(ms)")
    try JSONEncoder().encode(counts).write(to: path.appendingPathExtension("json"))
    try JSONEncoder().encode(notes).write(to: path.appendingPathExtension("notes.json"))
}
