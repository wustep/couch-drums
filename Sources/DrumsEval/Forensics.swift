import CouchDrumsCore
import Foundation
import Vision

/// Capture the original Round 4 choices before any scorer/model changes.
func audit(_ data: Replay, split: ChronologicalSplit, output: URL) throws {
    let ref = split.select(data.session.labels, .validation)
    let groups = Dictionary(grouping: ref, by: \.time)
    let times = groups.keys.sorted().map { Hit($0, "", 0) }
    var first: [Double]?
    let tracker = MotionTracker(data.session.setup)
    tracker.model = .round4
    var polygons: [String: [Zone]] = [:]
    for i in data.session.frameTimes.indices {
        _ = tracker.process(data.frame(i))
        if [2346, 2367, 2456, 2478, 2500, 3048, 3239].contains(i) { polygons[String(i)] = tracker.zones }
    }
    try JSONEncoder().encode(polygons).write(to: output.deletingPathExtension().appendingPathExtension("json"))
    for lag in [0, 30, 50, 80] {
        var pipeline = Evaluation(delay: Double(lag) / 1000)
        pipeline.model = .round4
        let replay = try pipeline.run(data)
        if let first {
            guard first == replay.onsets else { throw BenchError.invalid }
        } else {
            first = replay.onsets
        }
        let onsets = split.select(replay.onsets.map { Hit($0, "", 0) }, .validation)
        let found = Score(reference: times, predicted: onsets)
        let notes = split.select(replay.hits, .validation)
        let counts = Dictionary(grouping: notes, by: \.time)
        let sizes = (0...3).map { n in onsets.filter { (counts[$0.time]?.count ?? 0) == n }.count }
        let score = Score(reference: ref, predicted: notes)
        print(
            lag, "ms · raw mic", onsets.count, "groups", found.matched, "/", times.count, "F1", found.f1,
            "0/1/2/3 voices", sizes, "notes", notes.count, "matched", score.matched, "correct", score.correctZone)
        if lag == 0 {
            var csv = "frame,expected,observed,onset_s,frame_at_onset,error_ms\n"
            for pair in found.pairs {
                let t = pair.reference.time
                let names = groups[t]!.map(\.zone).joined(separator: "+")
                let hit = pair.prediction
                let actual = hit.flatMap { counts[$0.time] }?.map(\.zone).joined(separator: "+") ?? "-"
                let instant =
                    hit.map { String(format: "%.8f,%d,%.3f", $0.time, Int($0.time * 60), 1000 * ($0.time - t)) }
                    ?? ",,"
                csv += "\(Int((t*60).rounded())),\(names),\(actual),\(instant)\n"
            }
            try csv.write(to: output, atomically: true, encoding: .utf8)
            print("Signed threshold offset", summarize(found.errors))
            print("Absolute threshold offset", summarize(found.errors.map(abs)))
        }
    }
}

/// Test the actual pretrained landmark models on dev camera frames only.
func landmarkCheck(_ data: Replay) throws {
    guard data.mic.isEmpty, data.session.labels.count == 314 else { throw BenchError.invalid }
    let body = VNDetectHumanBodyPoseRequest()
    let hands = PoseTracker()
    let joints: [VNHumanBodyPoseObservation.JointName] = [.leftWrist, .rightWrist, .leftAnkle, .rightAnkle]
    var counts = Array(repeating: 0, count: 4)
    var wrists = 0
    var feet = 0
    var handFrames = 0
    var costs = [[Double](), [Double]()]
    var hits = 0
    var present = 0
    let labels = Dictionary(grouping: data.session.labels, by: { Int(($0.time * 60).rounded()) })
    for i in labels.keys.sorted() {
        try autoreleasepool {
            let frame = data.frame(i)
            guard let image = frame.image else { throw BenchError.invalid }
            let start = ProcessInfo.processInfo.systemUptime
            try VNImageRequestHandler(cgImage: image).perform([body])
            let next = ProcessInfo.processInfo.systemUptime
            let tips = try hands.tips(in: frame)
            costs[0].append(next - start)
            costs[1].append(ProcessInfo.processInfo.systemUptime - next)
            let pose = body.results?.first
            var points = [Point]()
            var w = 0
            var f = 0
            for (k, joint) in joints.enumerated() {
                guard let p = try pose?.recognizedPoint(joint), p.confidence > 0.3 else { continue }
                counts[k] += 1
                if k < 2 { w += 1 } else { f += 1 }
                points.append(Point(p.location.x, 1 - p.location.y))
            }
            if w == 2 { wrists += 1 }
            if f == 2 { feet += 1 }
            if !tips.isEmpty { handFrames += 1 }
            for label in labels[i] ?? [] {
                let zone = data.session.setup.zones.first { $0.id == label.zone }!
                if (tips + points).contains(where: zone.contains) { hits += 1 }
                present += 1
            }
        }
    }
    print(
        "Apple Vision on", labels.count, "dev groups. Both wrists", wrists, "both ankles", feet,
        "individual counts", counts, "hand tip frames", handFrames)
    print("Reference pad contains a joint or tip", hits, "/", present)
    print("Body", summarize(costs[0]), "Hand", summarize(costs[1]))
}

func exportFields(_ data: Replay, to url: URL) throws {
    let meta = data.session
    guard data.mic.isEmpty, meta.labels.count == 314, meta.frameTimes.count == 2326 else {
        throw BenchError.invalid
    }
    let tracker = MotionTracker(meta.setup)
    tracker.model = .regional
    var previous = data.frame(0)
    var bytes = Data()
    for i in meta.frameTimes.indices {
        let frame = data.frame(i)
        _ = tracker.process(frame)
        if i > 0 {
            for pad in LimbFields.extract(frame, previous: previous, zones: tracker.zones) {
                pad.withUnsafeBytes { bytes.append(contentsOf: $0) }
            }
        }
        previous = frame
    }
    try bytes.write(to: url, options: .atomic)
}
