import CouchDrumsCore
import Foundation

func printMatrix(_ score: Score) {
    let names = Set(
        score.pairs.map(\.reference.zone) + score.pairs.compactMap { $0.prediction?.zone }
            + score.extras.map(\.zone))
    let standard = Instrument.allCases.map(\.rawValue).filter(names.contains)
    let zones = standard + names.subtracting(standard).sorted()
    func counts(_ hits: [Hit]) -> String {
        let totals = Dictionary(grouping: hits, by: \.zone)
        return zones.map { String(format: "%4d", totals[$0]?.count ?? 0) }.joined()
    }
    print("Reference ↓   " + zones.indices.map { String(format: "%4d", $0 + 1) }.joined() + " miss")
    for (i, name) in zones.enumerated() {
        let row = score.pairs.filter { $0.reference.zone == name }
        let hits = row.compactMap(\.prediction)
        let title = "\(i+1) \(name)".padding(toLength: 14, withPad: " ", startingAt: 0)
        print(title + counts(hits) + String(format: "%5d", row.count - hits.count))
    }
    print("Extra         " + counts(score.extras))
    let groups = Dictionary(grouping: score.pairs, by: \.reference.time).values
    for n in Set(groups.map(\.count)).sorted() {
        let rows = groups.filter { $0.count == n }
        let correct = rows.map { hits in hits.filter { $0.prediction?.zone == $0.reference.zone }.count }
        let matched = rows.map { $0.compactMap(\.prediction).count }.reduce(0, +)
        print(
            "Size \(n) · \(rows.count) groups · \(matched) matched, \(correct.reduce(0,+)) right zone, \(correct.filter { $0 == n }.count) complete"
        )
    }
}
