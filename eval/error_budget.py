"""Partition native default-camera targets in 5326d00. Run from the repo root.

Only the archived evaluator gets the reporter. Event data travel through a pipe
to this process, and only counts and median intervals go into the ledger.
"""
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
from statistics import median
import subprocess
from tempfile import TemporaryDirectory

from guide_review import parse
from round13 import PRIVATE, input_digest, read, write
from stroke_replay import FOLDERS, controls

REVISION = "5326d00ebeb61cd116c421dd63c0ac43a0d61100"
OUT = Path("build/astra47")
GAPS = ("under250", "250to500", "over500")
BUCKETS = ["first"] + [f"{side}_{gap}" for side in ("same", "switch") for gap in GAPS]
MISSES = ("near", "blocked", "recovered", "unmatched")

# Reproduce the mic state including the learned floor and the approach visible
# at each block start. A disposable copy forgets only that a hit just fired.
# In this revision until controls both the hard guard and the rebound checks.
# Never feed a probe back into the state. Verify every actual crossing.
REPORTER = r"""
import DrumDSP

private func blockedCrossings(_ take: Replay, trial: Trial, quantum: Int) throws -> [[Double]] {
    let setup = take.session.setup
    let rate = take.session.rate
    let frames = take.session.frameTimes
    guard take.speaker.isEmpty, setup.lookAhead == 0, setup.threshold == 0.018,
          setup.guardSeconds == 0.016 else { throw BenchError.invalid }
    let motion = MotionTracker(setup)
    var state = CDDetector()
    state.strikeFloor = setup.strikeFloor
    state.refractory = setup.guardSeconds
    var frame = 0
    var actual = [Double]()
    var blocked = [[Double]]()
    take.mic.withUnsafeBufferPointer { pcm in
        for start in stride(from: 0, to: pcm.count, by: quantum) {
            let time = Double(start) / rate
            while frame < frames.count && frames[frame] <= time {
                if motion.process(take.frame(frame)).approach { state.approach = frames[frame] }
                frame += 1
            }
            let samples = pcm.baseAddress!.advanced(by: start)
            let n = Int32(min(quantum, pcm.count - start))
            var probe = state
            let event = cd_detect(&state, samples, n, time, rate, setup.threshold, 0, .infinity)
            if event.peak > 0 {
                actual.append(event.time)
            } else if probe.until > 0 {
                let until = probe.until
                probe.until = 0
                let test = cd_detect(&probe, samples, n, time, rate, setup.threshold, 0, .infinity)
                if test.peak > 0 { blocked.append([test.time, test.time < until ? 1 : 0]) }
            }
        }
    }
    guard actual == trial.onsets else { throw BenchError.invalid }
    return blocked
}

private func errorReport(_ take: Replay, _ pipeline: Evaluation, _ trial: Trial,
                         _ span: Range<Double>, _ score: Score, _ onset: Score,
                         _ prompts: [(Int, Double)]) throws -> [String: Any] {
    let frames = take.session.frameTimes
    let zones = take.session.setup.zones
    guard zones.count == 2, frames.count == trial.pairSides.count, pipeline.delay == 0,
          score.expected == onset.expected, score.detected == onset.detected,
          score.matched == onset.matched else { throw BenchError.invalid }
    var sensitive = take
    guard let level = SensitivityTrial.Direction.more.threshold(from: take.session.setup.threshold),
          level == 0.009 else { throw BenchError.invalid }
    sensitive.session.setup.threshold = level
    let high = try pipeline.run(sensitive).onsets.filter(span.contains)
    let alternate = Score(reference: onset.pairs.map(\.reference), predicted: high.map { Hit($0, "", 0) })
    var history = PairMotionHistory()
    var frame = 0
    var outcomes = [[Int]]()
    for (i, pair) in score.pairs.enumerated() {
        guard pair.reference.time == onset.pairs[i].reference.time,
              pair.prediction?.time == onset.pairs[i].prediction?.time,
              alternate.pairs[i].reference == onset.pairs[i].reference else { throw BenchError.invalid }
        guard let hit = pair.prediction else {
            outcomes.append([0, alternate.pairs[i].prediction == nil ? 0 : 1])
            continue
        }
        while frame < frames.count && frames[frame] <= hit.time {
            history.append(capture: frames[frame], delivery: frames[frame],
                           side: trial.pairSides[frame], reviewing: true)
            frame += 1
        }
        let votes = (0...3).map { k -> Int in
            guard let pad = history.side(at: hit.time, framesBack: k) else { return 0 }
            return zones[pad].id == pair.reference.zone ? 1 : -1
        }
        outcomes.append([hit.zone == pair.reference.zone ? 1 : -1] + votes)
    }
    let blocked = try blockedCrossings(take, trial: trial, quantum: pipeline.quantum)
    return ["outcomes": outcomes, "extras": onset.extras.map(\.time),
            "blocked": blocked.filter { span.contains($0[0]) }, "guide": prompts.map { $0.1 }]
}
"""


def build(root):
    archive = subprocess.check_output(["git", "archive", REVISION, "Package.swift", "Sources",
                                       "Tests", "eval/Info.plist"])
    subprocess.run(["tar", "-xf", "-"], input=archive, cwd=root, check=True)
    source = root/"Sources/DrumsEval/MultiLimb.swift"
    code = source.read_text()
    marker = "        let line = try JSONSerialization.data(withJSONObject: result, options: .sortedKeys)"
    hook = """        if ms == 0 {
            result["budget"] = try errorReport(take, pipeline, trial, span, score, onset, prompts)
        }
"""
    if code.count(marker) != 1:
        raise ValueError("Missing native result reporter")
    source.write_text(code.replace(marker, hook + marker) + REPORTER)
    subprocess.run(["swift", "build", "-c", "release", "--product", "couch-drums-eval"],
                   cwd=root, check=True)
    return root/".build/release/couch-drums-eval"


def missed(times, report):
    """Reserve all canonical matches first. One unused crossing can explain at most one miss."""
    outcomes = report["outcomes"]
    missing = [i for i, event in enumerate(outcomes) if event[0] == 0]
    near = sorted((abs(t-times[i]), i, t) for i in missing for t in report["extras"]
                  if .035 < abs(t-times[i]) <= .080)
    categories, used = {}, set()
    for _, i, t in near:
        if i not in categories and t not in used:
            categories[i] = "near"
            used.add(t)

    # Multiple rejected blocks can be the tail of one real trigger. Assign
    # each probe to its nearest target, including already heard neighbours.
    probes = {}
    for t, hard in report["blocked"]:
        i = min(range(len(times)), key=lambda j: abs(t-times[j]))
        distance = abs(t-times[i])
        if i in missing and distance <= .035:
            probes[i] = min(probes.get(i, (float("inf"), 0)), (distance, hard))
    for i in missing:
        if i not in categories:
            categories[i] = "blocked" if i in probes else "recovered" if outcomes[i][1] else "unmatched"
    totals = {name: sum(kind == name for kind in categories.values()) for name in MISSES}
    totals["blocked_hard"] = sum(probes[i][1] for i in categories if categories[i] == "blocked")
    return totals


def spacing(times):
    return [round((b-a)*1000, 6) for a, b in zip(times, times[1:])]


def summarize(labels, report):
    labels = sorted(labels, key=lambda mark: mark["time"])
    times = [mark["time"] for mark in labels]
    if len(set(times)) != len(times) or len(report["outcomes"]) != len(times):
        raise ValueError("Expected exactly one outcome per single-note target")
    gaps = spacing(times)
    guide = spacing(report["guide"])
    counts = {f"{bucket}_{result}": 0 for bucket in BUCKETS for result in ("correct", "wrong")}
    right, wrong = 0, 0
    fixes, losses = [0]*4, [0]*4
    for i, (outcome, *votes) in enumerate(report["outcomes"]):
        if outcome == 0:
            continue
        bucket = "first"
        if i:
            side = "same" if labels[i]["zone"] == labels[i-1]["zone"] else "switch"
            gap = gaps[i-1]
            band = GAPS[0] if gap < 250 else GAPS[1] if gap <= 500 else GAPS[2]
            bucket = f"{side}_{band}"
        correct = outcome == 1
        counts[bucket + ("_correct" if correct else "_wrong")] += 1
        right += correct
        wrong += not correct
        for k, vote in enumerate(votes):
            fixes[k] += not correct and vote == 1
            losses[k] += correct and vote == -1
    # A tie prefers the freshest view. This looks at the answers for the
    # whole excerpt, never picks per target and never changes a prediction.
    best = fixes.index(max(fixes))
    return dict(targets=len(labels), correct=right, wrong=wrong, **missed(times, report), **counts,
                **{f"vote_{k}": n for k, n in enumerate(fixes)},
                **{f"loss_{k}": n for k, n in enumerate(losses)},
                best_offset=best, ceiling=fixes[best], best_losses=losses[best],
                guide_median_ms=round(median(guide)), play_median_ms=round(median(gaps)),
                guide_under250=sum(g < 250 for g in guide), play_under250=sum(g < 250 for g in gaps))


def replay(exe, ref):
    name, q = ref["scene"], ref["quantum"]
    folder = FOLDERS.get(name, PRIVATE/name)
    if input_digest(folder) != ref["input_sha256"]:
        raise ValueError(f"Changed input for {name}")
    env = {k: v for k, v in os.environ.items() if not k.startswith("COUCH_")}
    env["COUCH_GUIDE_REVIEW"] = "1"
    proc = subprocess.run([exe, "multi-limb", folder, "--quantum", q], env=env, text=True,
                          check=True, capture_output=True)
    trial, = [r for r in map(json.loads, proc.stdout.splitlines()) if r["lag_ms"] == 0]
    review = parse(proc.stderr)
    accepted, tested, right, *_ = map(sum, zip(*(review["repeat", 0, i] for i in (0, 1))))
    labels = json.loads((folder/"scene.json").read_bytes())["labels"]
    result = summarize(labels, trial["budget"])
    if (trial["scene"] != name or trial["accepted"] != ref["accepted_after"]
            or accepted != len(trial["budget"]["guide"]) or input_digest(folder) != ref["input_sha256"]
            or result["targets"] != trial["expected"] or result["targets"] != int(ref["targets"])
            or result["correct"] != trial["correct"] or result["correct"] != int(ref["after"])
            or result["correct"] + result["wrong"] != trial["matched"]
            or trial["detected"] - trial["matched"] != int(ref["extra_after"])
            or result["targets"] != trial["matched"] + sum(result[k] for k in MISSES)):
        raise ValueError(f"Unpaired {name} at {q} frames")
    return dict(scene=name, quantum=q, **result, guide_accepted=accepted, guide_tested=tested, guide_right=right)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    subprocess.run(["git", "check-ignore", "-q", str(OUT/"budget.csv")], check=True)
    refs = read(Path("eval/r46/paired.csv"))
    with TemporaryDirectory(dir=OUT.resolve()) as scratch, ThreadPoolExecutor(3) as pool:
        exe = build(Path(scratch))
        rows = []
        for q in (64, 32):
            fingerprints = controls(q)[1]
            batch = [r for r in refs if r["route"] == "camera" and int(r["quantum"]) == q
                     and r["scene"] in fingerprints]
            if len(batch) != 9 or {r["scene"]: r["input_sha256"] for r in batch} != fingerprints:
                raise ValueError("Missing or changed Round 46 references")
            rows.extend(pool.map(lambda r: replay(exe, r), batch))
            write(OUT/("budget64.csv" if q == 64 else "budget.csv"), rows)
            print(f"Completed all nine recordings at {q} frames", flush=True)


if __name__ == "__main__":
    main()
