import CouchDrumsCore
import Foundation

/// Optional aggregate diagnostics. Never emit vectors, images or event times.
/// Keep stdout compatible with the historical replay tools.
private func report(_ kind: String, _ fields: [Int]) {
    let line = kind + "," + fields.map(String.init).joined(separator: ",") + "\n"
    FileHandle.standardError.write(Data(line.utf8))
}

/// Both reviews use the calibration prefix only. Simulate a first pass in
/// setup order and a repeat with the other pads already learned.
func reportGuide(_ guides: [SurfaceGuide], setup: Setup, lag: Double) {
    guard ProcessInfo.processInfo.environment["COUCH_GUIDE_REVIEW"] == "1" else { return }
    var first = setup
    for i in guides.indices { first.zones[i].visual = nil }
    for i in guides.indices {
        first.zones[i].visual = setup.zones[i].visual
        for (kind, context) in [("first", first), ("repeat", setup)] {
            let review = guides[i].review(in: context, index: i)
            let other = setup.zones.firstIndex { $0.id == review?.conflict }
            let count = other.flatMap { review?.wrong[setup.zones[$0].id] } ?? 0
            report(kind, [Int((lag * 1000).rounded()), i, guides[i].count, review?.total ?? 0,
                          review?.correct ?? 0, review?.uncertain ?? 0, other ?? -1, count])
        }
    }
}

/// Count suffix assignments with the canonical scorer, including missing
/// onsets as a separate column. Extra emissions belong to no reference.
func reportAssignments(_ score: Score, zones: [Zone], ms: Int) {
    guard ProcessInfo.processInfo.environment["COUCH_GUIDE_REVIEW"] == "1" else { return }
    for (i, pad) in zones.enumerated() {
        let targets = score.pairs.filter { $0.reference.zone == pad.id }
        let counts = zones.map { other in targets.filter { $0.prediction?.zone == other.id }.count }
        report("play", [ms, i, targets.count] + counts)
    }
}
