import CouchDrumsCore
import SwiftUI

extension BeatGrid {
    var label: String {
        switch self {
        case .quarter: "Quarter"
        case .eighth: "Eighth"
        case .sixteenth: "Sixteenth"
        }
    }
    var fraction: String { "1/\(rawValue * 4)" }
}

struct BeatStrip: View {
    @ObservedObject var studio: Studio
    let compact: Bool
    var narrow = false

    var body: some View {
        Group {
            if narrow {
                VStack(spacing: 1) {
                    HStack { pulse; Spacer(minLength: 4); gridMenu }
                    feedback
                }.padding(.bottom, 9)
            } else {
                HStack(spacing: compact ? 10 : 24) {
                    pulse
                    feedback
                    gridMenu
                }
            }
        }
        .padding(.leading, compact ? 9 : 14).padding(.trailing, 5)
        .background(Color.shell, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder private var pulse: some View {
        if studio.preview {
            BeatLights(position: studio.beatPosition(), divisions: studio.preferences.beatGrid.rawValue, compact: compact)
        } else {
            BeatClock(studio: studio, compact: compact)
        }
    }

    private var gridMenu: some View {
        let grid = studio.preferences.beatGrid
        let badge = HStack(spacing: 5) {
            if !compact { Text("\(studio.preferences.bpm) BPM").foregroundStyle(.secondary) }
            Text(grid.fraction).foregroundStyle(.white)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.ember)
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
        .padding(.horizontal, 9).frame(height: 29).background(.black.opacity(0.2), in: Capsule())
        .frame(minWidth: 44, minHeight: 46).contentShape(Rectangle())
        return Group {
            if studio.preview {
                badge
            } else {
                Menu {
                    Picker("Timing grid", selection: $studio.preferences.beatGrid) {
                        ForEach(BeatGrid.allCases, id: \.self) { value in
                            Text("\(value.label) notes").tag(value)
                        }
                    }
                } label: { badge }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            }
        }
        .fixedSize().accessibilityLabel("Timing grid")
        .accessibilityValue("\(grid.label) notes at \(studio.preferences.bpm) beats per minute")
        .help("Measure taps against the nearest subdivision. The click stays on the beat.")
    }

    private var feedback: some View {
        let offsets = studio.beatGuide.offsets
        let last = offsets.last.map { Int(($0 * 1000).rounded()) }
        let summary: String
        if let last {
            summary = last == 0 ? "On beat" : "\(abs(last)) ms " + (last < 0 ? "early" : "late")
        } else {
            summary = compact ? "\(studio.preferences.bpm) BPM" : "Play along"
        }
        let error = offsets.reduce(0) { $0 + abs($1) } / Double(max(1, offsets.count))
        // A consistent central range keeps small errors legible at slow tempos.
        // At very fast grids the full width is at most half a cell each way.
        let half = min(0.10, 30.0 / Double(studio.preferences.bpm * studio.preferences.beatGrid.rawValue))
        return VStack(spacing: 2) {
            HStack(spacing: 6) {
                Text(summary).foregroundStyle(last == nil ? Color.secondary : .white)
                if !compact && offsets.count > 1 {
                    Spacer(minLength: 8)
                    Text("\(Int((error * 1000).rounded())) ms avg. error · \(offsets.count) hits")
                        .fontWeight(.regular).foregroundStyle(.secondary)
                }
            }.font(.system(size: compact ? 12 : 13, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            Canvas { context, size in
                let y = size.height / 2, mid = size.width / 2
                let rule = CGRect(x: 0, y: y - 0.5, width: size.width, height: 1)
                context.fill(Path(rule), with: .color(.white.opacity(0.16)))
                for tick in -2...2 {
                    let x = mid + Double(tick) * (mid - 4) / 2
                    let rect = CGRect(x: x - 0.75, y: tick == 0 ? 0 : 3, width: 1.5, height: tick == 0 ? 12 : 6)
                    context.fill(Path(rect), with: .color(tick == 0 ? .mint : .white.opacity(0.2)))
                }
                for (i, offset) in offsets.enumerated() {
                    let x = mid + (mid - 4) * min(1, max(-1, offset / half))
                    let latest = i == offsets.count - 1
                    let d = latest ? 7.0 : 4.0
                    let dot = CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)
                    let opacity = 0.2 + 0.5 * Double(i) / Double(offsets.count)
                    context.fill(Path(ellipseIn: dot), with: .color(latest ? .ember : .white.opacity(opacity)))
                }
            }.frame(height: 12).accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct BeatClock: View {
    @ObservedObject var studio: Studio
    let compact: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        // Only these four lights refresh between hits. The actual grid comes
        // from the output sample clock, never from the UI timer or wall time.
        TimelineView(.animation(minimumInterval: reduce ? 1.0 / 15 : 1.0 / 30, paused: studio.panel != nil)) { _ in
            BeatLights(position: studio.beatPosition(), divisions: studio.preferences.beatGrid.rawValue, compact: compact)
        }
    }
}

private struct BeatLights: View {
    let position: Double?
    let divisions: Int
    let compact: Bool

    var body: some View {
        let beat = position.map { Int($0) }
        let step = position.map { Int($0 * Double(divisions)) % divisions }
        return HStack(spacing: 4) {
            ForEach(0..<4, id: \.self) { i in
                let active = i == beat
                let ink: Color = i == 0 ? .ember : .mint
                VStack(spacing: 3) {
                    Text("\(i + 1)").font(.system(size: compact ? 12 : 14, weight: .bold, design: .rounded))
                        .foregroundStyle(active ? .black : .white.opacity(0.68))
                    if divisions > 1 {
                        HStack(spacing: 2) {
                            ForEach(0..<divisions, id: \.self) { n in
                                Capsule().fill(active ? .black.opacity(n == step ? 1 : 0.24) : .white.opacity(0.15))
                                    .frame(height: 3)
                            }
                        }.padding(.horizontal, 3)
                    }
                }
                .frame(width: compact ? 23 : 37, height: 30)
                .background(active ? ink : .black.opacity(0.22), in: RoundedRectangle(cornerRadius: 7))
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Metronome")
        .accessibilityValue(beat.map { "Beat \($0 + 1) of four" } ?? "Starting")
    }
}
