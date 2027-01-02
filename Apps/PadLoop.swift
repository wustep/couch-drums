import CouchDrumsCore
import SwiftUI

struct LoopButton: View {
    @ObservedObject var studio: Studio
    let narrow: Bool

    var body: some View {
        Button {
            studio.toggleLoop()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "repeat")
                if !narrow { Text("Loop") }
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 11).frame(height: 28)
            .background(.white.opacity(0.075), in: Capsule())
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(PressStyle()).fixedSize()
            .accessibilityLabel("Loop one bar")
            .accessibilityHint("Play a pad to start four beats at \(studio.preferences.bpm) beats per minute.")
            .help("Repeat one bar at \(studio.preferences.bpm) BPM. Recording starts with the first hit.")
    }
}

struct PadLoopStrip: View {
    @ObservedObject var studio: Studio
    let compact: Bool

    var body: some View {
        let (title, detail, tint) = labels
        HStack(spacing: compact ? 10 : 20) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold()).foregroundStyle(tint)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1).monospacedDigit().accessibilityElement(children: .combine)
            .frame(minWidth: compact ? 106 : 154, alignment: .leading)
            .layoutPriority(1)
            LoopMeter(studio: studio, tint: tint)
            Button {
                studio.toggleLoop()
            } label: {
                HStack {
                    Image(systemName: studio.padLoop == .armed ? "xmark" : "stop.fill")
                    if !compact { Text(studio.padLoop == .armed ? "Cancel" : "Clear loop") }
                }
                .font(.subheadline.bold())
                .padding(.horizontal, compact ? 0 : 12)
                .frame(minWidth: 44, minHeight: 44)
                .background(.white.opacity(0.08), in: Capsule())
            }.buttonStyle(PressStyle())
                .accessibilityLabel(studio.padLoop == .armed ? "Cancel loop" : "Stop and clear loop")
                .help("Stop and clear this loop")
        }
        .padding(.leading, 14).padding(.trailing, 5).padding(.vertical, 5)
        .background(Color.shell, in: RoundedRectangle(cornerRadius: 14))
    }

    private var labels: (String, String, Color) {
        let bpm = "\(studio.preferences.bpm) BPM"
        switch studio.padLoop {
        case .idle, .armed: return ("Tap to start", "1 bar · " + bpm, .ember)
        case .recording(let count, let full), .playing(let count, let full):
            let detail = full ? "First 128 hits only" : "\(count) \(count == 1 ? "hit" : "hits") · " + bpm
            if case .recording = studio.padLoop { return ("Recording", detail, .ember) }
            if case .saved = studio.padStatus { return ("Loop saved", detail, .mint) }
            if case .retry = studio.padStatus { return ("MIDI unsaved", detail, .ember) }
            return ("Looping", detail, .mint)
        }
    }
}

/// This view samples the render clock. Pausing UI updates cannot move a note.
private struct LoopMeter: View {
    @ObservedObject var studio: Studio
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        Group {
            if studio.padLoop == .armed {
                bar(0)
            } else if studio.preview {
                bar(studio.loopProgress)
            } else {
                TimelineView(.animation(minimumInterval: reduce ? 1.0 / 12 : 1.0 / 30)) { _ in
                    bar(studio.loopProgress)
                }
            }
        }.frame(height: 24).accessibilityHidden(true)
    }

    private func bar(_ position: Double) -> some View {
        Canvas { context, size in
            let stride = size.width / 16
            for i in 0..<16 {
                let strong = i.isMultiple(of: 4)
                let height = size.height * (strong ? 1 : 0.6)
                let rect = CGRect(
                    x: CGFloat(i) * stride, y: (size.height - height) / 2,
                    width: max(1, stride - min(4, stride * 0.32)), height: height)
                let path = Path(roundedRect: rect, cornerRadius: min(3, stride * 0.3))
                let lit = position * 16 > Double(i)
                context.fill(path, with: .color(lit ? tint : .white.opacity(strong ? 0.35 : 0.13)))
            }
        }
    }
}
