import CouchDrumsCore
import SwiftUI

/// Layouts offered the first time the app opens.
enum FirstKit: CaseIterable {
    case pair, table, couch

    var template: Setup {
        switch self {
        case .pair: return .tablePair
        case .table: return .desk
        case .couch: return .couch
        }
    }
    var place: String { self == .couch ? "Couch" : "Table" }
    var pads: Int { template.zones.count }
    /// Six for every pad the guide will ask for.
    var taps: Int { template.zones.filter { !$0.cameraOnly }.count * 6 }
}

private struct FilledButton: View {
    let title: String
    var icon: String?
    var wide = false
    var large = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(wide ? .headline : large ? .system(size: 15, weight: .semibold) : .subheadline.weight(.semibold)).foregroundStyle(.black.opacity(0.88))
            .padding(.horizontal, 18).frame(maxWidth: wide ? .infinity : nil, minHeight: wide ? 48 : 40)
            .background(Color.ember.gradient, in: Capsule()).contentShape(Capsule())
        }.buttonStyle(PressStyle())
    }
}

/// A message beside its button, or above it when large text would leave only a narrow column.
struct CardRow<Action: View>: View {
    let message: String
    let font: Font
    var color: Color = .white
    @ViewBuilder let action: Action

    private var text: some View {
        Text(message).font(font).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    text.frame(idealWidth: 0)
                    // The narrowest column that still reads well, in this text size.
                    Text(verbatim: "Drag each one").font(font).fixedSize().frame(height: 0).hidden()
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                action.fixedSize()
            }
            VStack(alignment: .trailing, spacing: 8) {
                text.frame(maxWidth: .infinity, alignment: .leading)
                action.fixedSize()
            }
        }
    }
}

/// One setup step at a time, in the same place and shape as the learning card.
struct SetupCoach: View {
    @ObservedObject var studio: Studio
    let step: WalkthroughStep
    let compact: Bool

    private var unlearned: Int { studio.unlearnedPads.count }
    private var stillNeeded: String {
        unlearned == 1 ? "One pad still needs six taps." : "\(unlearned) pads still need six taps."
    }
    private var title: String {
        switch step {
        case .outlines: return "Place the outlines"
        case .speaker: return studio.noEcho ? "No click heard" : "Check the speaker"
        case .learn: return "Teach it your pads"
        case .ready: return unlearned == 0 ? "Ready to play" : "Almost ready"
        }
    }
    private var detail: String {
        switch step {
        case .outlines: return "Drag each one onto its surface."
        case .speaker:
            return studio.testingEcho ? "Listening…"
                : studio.noEcho ? "Fine with headphones. With a speaker, turn it up."
                : "Avoids extra notes. Skip with headphones."
        case .learn:
            let pads = studio.guideZones.count
            if unlearned > 0 && unlearned < pads { return stillNeeded }
            return pads == 1 ? "Tap it six times." : "Tap each of the \(pads) pads six times."
        case .ready:
            return unlearned == 0 ? "Check it with two taps on each pad." : stillNeeded
        }
    }
    @ViewBuilder private var action: some View {
        switch step {
        case .outlines: FilledButton(title: "Done", large: !compact) { studio.advanceSetup() }
        case .speaker:
            FilledButton(title: studio.noEcho ? "Try again" : "Play clicks", large: !compact) { studio.testEcho() }.disabled(studio.testingEcho)
        case .learn: FilledButton(title: "Start", large: !compact) { studio.startSurfaceGuide() }.disabled(!studio.canLearn)
        case .ready:
            if unlearned == 0 {
                FilledButton(title: "Quick check", large: !compact) { studio.beginCheck() }
            } else {
                FilledButton(title: "Learn", large: !compact) { studio.startSurfaceGuide() }.disabled(!studio.canLearn)
            }
        }
    }

    /// The step count gives way before the title does. The bar below still shows it.
    private func header(count: Bool) -> some View {
        let place = "Step \(step.rawValue + 1) of \(WalkthroughStep.total)"
        return HStack(spacing: 10) {
            if step == .ready && unlearned == 0 {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint).accessibilityHidden(true)
            }
            Text(title).font(compact ? .headline : .system(size: 18, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityLabel(step == .ready || count ? title : "\(title), \(place)")
            if count {
                Text("\(step.rawValue + 1) of \(WalkthroughStep.total)")
                    .font(compact ? .caption.monospacedDigit() : .system(size: 15).monospacedDigit())
                    .foregroundStyle(.secondary).fixedSize().accessibilityLabel(place)
            }
            Spacer(minLength: 0)
            Button(step == .ready ? "Play" : studio.noEcho ? "Continue" : "Skip") { studio.advanceSetup() }
                .buttonStyle(.bordered).fixedSize().disabled(studio.testingEcho)
        }
    }

    var body: some View {
        let done = step.rawValue
        VStack(alignment: .leading, spacing: 7) {
            ViewThatFits(in: .horizontal) {
                header(count: step != .ready)
                header(count: false)
            }.frame(minHeight: compact ? 40 : 32)
            HStack(spacing: 5) {
                ForEach(0..<WalkthroughStep.total, id: \.self) { n in
                    Capsule().fill(n < done ? Color.ember : n == done ? Color.ember.opacity(0.45) : .white.opacity(0.16))
                        .frame(height: 5)
                }
            }.accessibilityHidden(true)
            CardRow(message: detail, font: compact ? .subheadline : .system(size: 15), color: .white.opacity(0.82)) {
                action
            }.padding(.vertical, 2)
        }.padding(.horizontal, 14).padding(.vertical, 6)
            .background(Color.shell, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct Welcome: View {
    @ObservedObject var studio: Studio
    let compact: Bool
    /// Nothing is preselected for a setup that isn't one of these layouts.
    @State private var kit: FirstKit?

    init(studio: Studio, compact: Bool) {
        self.studio = studio
        self.compact = compact
        _kit = State(initialValue: FirstKit.allCases.first { $0.template.name == studio.setup.name })
    }

    var body: some View {
        Group {
            if compact {
                ViewThatFits(in: [.horizontal, .vertical]) {
                    column()
                    column(tight: true)
                    sideBySide
                    scrolling
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                column().frame(width: 440)
            }
        }
        .background(Color.console.ignoresSafeArea()).interactiveDismissDisabled()
    }

    /// The ideal width lets a small iPhone wrap a line instead of scrolling.
    private func column(tight: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: tight ? 14 : compact ? 20 : 24) {
            heading
            steps
            if studio.firstRun { kits }
            actions
            privacy.frame(maxWidth: .infinity)
        }.padding(tight ? 16 : compact ? 22 : 30).frame(idealWidth: compact ? 320 : nil)
    }
    /// Large text on a small iPhone. The buttons stay in view below the part that scrolls.
    private var scrolling: some View {
        let content = VStack(alignment: .leading, spacing: 14) {
            heading
            steps
            if studio.firstRun { kits }
            privacy.frame(maxWidth: .infinity)
        }.padding(16)
        return VStack(spacing: 0) {
            if studio.preview {
                // ImageRenderer can't draw a scroll view.
                GeometryReader { bounds in
                    content.fixedSize(horizontal: false, vertical: true)
                        .frame(width: bounds.size.width, height: bounds.size.height, alignment: .top).clipped()
                }
            } else {
                ScrollView { content }
            }
            Divider()
            actions.padding(.horizontal, 16).padding(.vertical, 10)
        }
    }
    /// A phone on its side.
    private var sideBySide: some View {
        HStack(alignment: .center, spacing: 36) {
            VStack(alignment: .leading, spacing: 24) {
                heading
                steps
                privacy
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 20) {
                if studio.firstRun { kits }
                actions
            }.frame(maxWidth: .infinity)
        }.padding(.horizontal, 28).padding(.vertical, 20).frame(minWidth: 620)
    }

    private var heading: some View {
        HStack(spacing: 13) {
            Image(systemName: "waveform").font(.system(size: 22, weight: .bold))
                .frame(width: 44, height: 44).foregroundStyle(.black).background(
                    Color.ember.gradient, in: RoundedRectangle(cornerRadius: 13)).accessibilityHidden(true)
            Text("Play your space").font(.system(size: 28, weight: .bold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.8)
        }
    }
    private var steps: some View {
        VStack(alignment: .leading, spacing: 14) {
            step("video", "Point the camera at your surfaces")
            step("skew", "Drag an outline onto each one")
            step("hand.tap", "Tap each one six times")
        }
    }
    private var actions: some View {
        VStack(spacing: 6) {
            FilledButton(title: studio.live ? "Start setup" : "Set up live play", icon: "video.fill", wide: true) {
                studio.finishIntro(live: true, kit: kit)
            }
            if !studio.live {
                Button("Try the pads first") { studio.finishIntro(live: false, kit: kit) }
                    .frame(maxWidth: .infinity, minHeight: 44).buttonStyle(.plain)
            }
        }
    }
    private var privacy: some View {
        Label("Video and audio stay on this device.", systemImage: "lock")
            .font(.footnote).foregroundStyle(.secondary)
    }

    private var kits: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("How many pads?").font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                ForEach(FirstKit.allCases, id: \.self) { option in
                    let chosen = option == kit
                    Button { kit = option } label: {
                        VStack(spacing: 2) {
                            Text("\(option.pads)").font(.system(size: 25, weight: .bold, design: .rounded))
                            Text(option.place).font(.subheadline)
                            Text("\(option.taps) taps").font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 10).padding(.horizontal, 4)
                        .background(chosen ? Color.ember.opacity(0.16) : Color.shell, in: RoundedRectangle(cornerRadius: 13))
                        .overlay(RoundedRectangle(cornerRadius: 13)
                            .strokeBorder(chosen ? Color.ember : .white.opacity(0.08), lineWidth: chosen ? 2 : 1))
                        .contentShape(RoundedRectangle(cornerRadius: 13))
                    }.buttonStyle(PressStyle())
                        .accessibilityLabel("\(option.pads) pads, \(option.place), \(option.taps) taps to learn")
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
        }
    }

    private func step(_ icon: String, _ title: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title3.weight(.medium)).frame(width: 26).foregroundStyle(Color.ember)
                .accessibilityHidden(true)
            Text(title).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
        }
    }
}
