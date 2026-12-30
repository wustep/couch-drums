import CouchDrumsCore
import Foundation

func surfaceCheck() throws {
    let materials = ModalImpacts.names
    var zones = Array(Setup.desk.zones.prefix(materials.count))
    func sample(_ i: Int, _ seed: Int) throws -> SurfaceSignature {
        let samples = ModalImpacts.render(surface: i, seed: UInt32(seed))
        guard let signature = SurfaceSignature(samples: samples, rate: 48000) else { throw BenchError.invalid }
        return signature
    }
    for i in zones.indices {
        zones[i].acoustic = SurfaceSignature.learn(try (0..<6).map { try sample(i, $0) })
    }
    var total = 0
    var skipped = 0
    print("Synthetic modal surfaces · 48 kHz · 6 training strikes per surface · 100 unseen strikes per surface")
    for i in zones.indices {
        var counts = [Int](repeating: 0, count: materials.count + 1)
        for seed in 100..<200 {
            let label = try sample(i, seed).classify(zones)
            counts[label ?? materials.count] += 1
        }
        total += counts[i]
        skipped += counts.last!
        print(materials[i], "→", counts, "(wood, book, foam, metal, abstain)")
    }
    print("Correct", total, "/ 400 · abstained", skipped, "· macro", Double(total) / 400, "· single impacts only")
}
