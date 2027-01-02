import CouchDrumsCore
import SwiftUI

/// A small two-row sequencer. Cells show what to play, then where each note went.
struct FastCheckCard: View {
    @ObservedObject var studio: Studio
    let check: FastCheck
    let compact: Bool

    // The standard text styles are small on a Mac across the room.
    private var detail: Font { compact ? .subheadline : .system(size: 15) }
    private var small: Font { compact ? .caption : .system(size: 14) }

    private func name(_ i: Int) -> String { studio.checkName(check.pads[i]) }
    private var phrase: FastCheck.Phrase { check.phrases[min(check.current, check.phrases.count - 1)] }
    private func title(_ i: Int) -> String { i == 0 ? "Taking turns" : "Doubles" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if check.finished { result } else { playing }
        }.padding(.horizontal, 14).padding(.vertical, 8)
            .background(Color.shell, in: RoundedRectangle(cornerRadius: 14))
    }

    private var playing: some View {
        Group {
            ViewThatFits(in: .horizontal) {
                header(count: true)
                header(count: false)
            }.frame(minHeight: compact ? 40 : 32)
            grid(check.current)
            Text(phrase.miscount.map { "Heard \($0) of 8. Play all eight again." } ?? "Play these eight taps fast.")
                .font(detail).foregroundStyle(phrase.miscount == nil ? .white.opacity(0.82) : Color.ember)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func header(count: Bool) -> some View {
        let place = "\(check.current + 1) of \(check.phrases.count)"
        return HStack(spacing: 10) {
            Text(title(check.current)).font(compact ? .headline : .system(size: 18, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityLabel(count ? title(check.current) : "\(title(check.current)), \(place)")
            if count { Text(place).font(small.monospacedDigit()).foregroundStyle(.secondary).fixedSize() }
            Spacer(minLength: 0)
            // A recording already has its own Finish button and indicator.
            if !studio.recordingPhrases {
                Button("Cancel") { studio.endFastCheck() }.buttonStyle(.bordered).fixedSize()
            }
        }
    }

    private var result: some View {
        Group {
            HStack(spacing: 10) {
                if check.total > 0 {
                    Text("\(check.right)/\(check.total)").font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit().foregroundStyle(check.right == check.total ? Color.mint : .white).fixedSize()
                        .accessibilityLabel("\(check.right) of \(check.total) on the right pad")
                    ViewThatFits {
                        Text("on the right pad").fixedSize()
                        Text("right").fixedSize()
                        Color.clear.frame(width: 0, height: 0)
                    }.font(detail).foregroundStyle(.secondary).accessibilityHidden(true)
                } else {
                    Text("No score").font(.headline)
                }
                Spacer(minLength: 0)
                Button("Again") { studio.repeatFastCheck() }.buttonStyle(.bordered).fixedSize()
                    .disabled(!studio.canRecord)
                Button("Done") { studio.endFastCheck() }.buttonStyle(.bordered).fixedSize()
            }.frame(minHeight: compact ? 40 : 32)
            HStack(alignment: .top, spacing: 16) {
                ForEach(check.phrases.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title(i) + " · " + (check.right(in: i).map { "\($0)/8" } ?? "heard \(check.phrases[i].notes.count)"))
                            .font(small.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                            .minimumScaleFactor(0.8)
                        grid(i, labels: false)
                    }
                }
            }
            if let note {
                Text(note).font(detail).foregroundStyle(.white.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    private var note: String? {
        guard let gap = check.gap else {
            return check.phrases.contains { $0.notes.count < $0.order.count }
                ? "Some taps were missed. Tap harder, or move the mic closer."
                : "Extra sounds were heard. Try again with less noise."
        }
        let rate = Int((1 / max(gap, 0.01)).rounded())
        if !check.wasFast { return "That was about \(rate) taps a second. Try it faster." }
        return "About \(rate) taps a second."
    }

    private func grid(_ i: Int, labels: Bool = true) -> some View {
        let phrase = check.phrases[i]
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 4) {
                    if labels {
                        Text(name(row)).font(small.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                            .frame(width: compact ? 62 : 84, alignment: .leading)
                    }
                    ForEach(phrase.order.indices, id: \.self) { step in
                        cell(phrase, step, row, of: i)
                    }
                }
            }
        }.accessibilityElement(children: .ignore).accessibilityLabel(spoken(phrase, i))
    }

    private func cell(_ phrase: FastCheck.Phrase, _ step: Int, _ row: Int, of i: Int) -> some View {
        let wanted = phrase.order[step] == row
        // With the wrong count there is no telling which taps were heard.
        let heard = step < phrase.notes.count && (i == check.current || phrase.counted)
        let landed = heard && phrase.notes[step].zone == check.pads[row]
        // Judge only a finished phrase. An early note can still turn out extra.
        let verdict = i < check.current ? check.isRight(step, in: i) : nil
        let fill: Color
        switch verdict {
        case true?: fill = wanted ? .mint : .white.opacity(0.07)
        case false?: fill = landed ? .ember : .white.opacity(wanted ? 0.3 : 0.07)
        case nil: fill = .white.opacity(wanted ? (heard ? 0.9 : 0.3) : 0.07)
        }
        return RoundedRectangle(cornerRadius: 4).fill(fill).frame(maxWidth: .infinity).frame(height: compact ? 15 : 22)
    }
    private func spoken(_ phrase: FastCheck.Phrase, _ i: Int) -> String {
        if let right = check.right(in: i), i < check.current { return "\(title(i)), \(right) of 8 on the right pad" }
        return phrase.order.map { name($0) }.joined(separator: ", ")
    }
}
