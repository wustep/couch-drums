import CouchDrumsCore
import Foundation

/// No PCM is decoded. Export only causal regional motion and binary contacts.
/// The temporal windows are assembled from this time series by train.py.
private struct TrainingData: Encodable {
    var boundary: Double
    var strikes: Int
    var frames: [[[Double]]] = []
    var targets: [[Int]] = []
}

func exportTraining(_ data: Replay, boundary: Double, path: String) throws {
    let session = data.session
    guard data.mic.isEmpty, session.labels.allSatisfy({ $0.time < boundary }),
        session.frameTimes.allSatisfy({ $0 < boundary })
    else { throw BenchError.invalid }
    let labels = Dictionary(grouping: session.labels, by: { Int(($0.time * 60).rounded()) })
    let tracker = MotionTracker(session.setup)
    tracker.model = .temporal
    var output = TrainingData(boundary: boundary, strikes: session.labels.count)
    for i in session.frameTimes.indices {
        _ = tracker.process(data.frame(i))
        if i == 0 { continue }
        output.frames.append(tracker.descriptors)
        output.targets.append(
            tracker.zones.map { zone in
                labels[i]?.contains { $0.zone == zone.id } == true ? 1 : 0
            })
    }
    guard output.targets.flatMap({ $0 }).reduce(0, +) == session.labels.count else { throw BenchError.invalid }
    try JSONEncoder().encode(output).write(to: URL(fileURLWithPath: path), options: .atomic)
    print("Dev only ·", output.frames.count, "frame differences ·", output.strikes, "strikes · cut", boundary)
}
