import AppKit
import CouchDrumsCore
import SwiftUI

/// The same stage, controls and canvas as the apps. No camera permissions,
/// audio devices, preferences or recordings are touched by this process.
@main
struct Render {
    @MainActor static func main() throws {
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
            let studio = Studio(previewSetup: setup)
            studio.live = true
            studio.videoReady = true
            studio.previewImage = frame
            studio.aspect = Double(frame.width) / Double(frame.height)
            studio.snapshotTime = time + 0.006
            studio.cameraLabel = "Camera · 60 fps"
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
            for view
                in (starter ? ["starter"] : phone
                ? ["live", "guide", "landscape", "settings", "connect", "paired"]
                : ["live", "guide", "settings", "connect", "paired"])
            {
                studio.learningZone = view == "guide" ? setup.zones.firstIndex { $0.id == "snare" } : nil
                studio.guideTaps = view == "guide" ? 3 : 0
                let connect = view == "connect" || view == "paired"
                let settings = view == "settings" || connect
                if connect {
                    studio.sensor = !phone || view == "paired"
                    studio.pairingCode = phone ? "" : "0123456789ABCDEF0123456789ABCDEF"
                    studio.linkStatus = view == "paired" ? "Paired" : "Waiting for iPhone"
                }
                let wide = view == "landscape"
                let canvas = Group {
                    if settings {
                        StudioSettings(studio: studio, compact: phone, showConnect: connect)
                    } else {
                        Console(studio: studio, compact: phone)
                    }
                }
                .frame(
                    width: wide ? 844 : phone ? 393 : settings ? 770 : 1120,
                    height: wide ? 390 : phone ? 789 : settings ? 708 : 790
                )
                .background(Color.console).environment(\.colorScheme, .dark).tint(.ember)
                let renderer = ImageRenderer(content: canvas)
                renderer.scale = 2
                guard let image = renderer.cgImage,
                    let png = NSBitmapImageRep(cgImage: image)
                        .representation(using: .png, properties: [:])
                else { throw CocoaError(.fileWriteUnknown) }
                let url = URL(
                    fileURLWithPath:
                        "build/screenshots/r9-\(phone ? "ios" : "mac")-\(view).png")
                try png.write(to: url)
                print(url.path)
            }
        }
    }
}
