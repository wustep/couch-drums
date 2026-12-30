import AppKit
import CouchDrumsCore
import SwiftUI

/// Offscreen snapshots of the shared views. No AV session, simulator or user
/// library is touched. Draw a real 32-hit excerpt from the local label data.
@main
struct Render {
    @MainActor static func main() throws {
        let labels = URL(fileURLWithPath: "eval/labels/couch-drums-labels.json")
        let hits = try JSONDecoder().decode([Hit].self, from: Data(contentsOf: labels))
        let studio = Studio(previewSetup: .couch)
        guard
            let end = hits.indices.first(where: {
                $0 >= 32 && hits[$0].zone == "snare" && hits[$0].velocity >= 115
            })
        else { throw CocoaError(.fileReadCorruptFile) }
        studio.history = hits[...end].suffix(32).compactMap { hit in
            guard let zone = studio.setup.zones.first(where: { $0.id == hit.zone }) else { return nil }
            return Studio.Flash(
                zone: zone.id, name: zone.name, velocity: hit.velocity, time: hit.time,
                instrument: zone.instrument)
        }
        for phone in [false, true] {
            studio.latency =
                phone ? nil : CommandLine.arguments.dropFirst().first.flatMap(Double.init).map { $0 / 1000 }
            let canvas = Console(studio: studio, compact: phone)
                .frame(width: phone ? 393 : 1120, height: phone ? 759 : 790)
                .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: canvas)
            renderer.scale = 2
            guard let image = renderer.cgImage,
                let png = NSBitmapImageRep(cgImage: image)
                    .representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            let url = URL(fileURLWithPath: "build/screenshots/r2-\(phone ? "ios" : "mac").png")
            try png.write(to: url)
            print(url.path)
        }
    }
}
