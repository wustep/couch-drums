import CouchDrumsCore
import SwiftUI

/// Keep each physical pad separate, even when two pads play the same note.
struct CheckResults: View {
    @ObservedObject var studio: Studio
    let report: CheckReview
    let compact: Bool

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: report.isScrapeCheck ? "Scrape check" : studio.checkedPair ? "Pair check" : "Quick check",
                compact: compact
            ) { studio.panel = nil }
            Divider()
            if studio.preview {
                // ImageRenderer cannot draw the live scroll view. Constrain its
                // initial viewport so tall cards never displace the fixed bars.
                GeometryReader { bounds in
                    content.fixedSize(horizontal: false, vertical: true)
                        .frame(width: bounds.size.width, height: bounds.size.height, alignment: .top)
                        .clipped()
                }
            } else {
                ScrollView { content }
            }
            Divider()
            Group {
                if !studio.canRecord {
                    Text("Go live with the mic to check again.").font(.callout).foregroundStyle(.secondary)
                } else if step.changesSomething {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) {
                            againButton.fixedSize()
                            stepButton
                        }
                        VStack(spacing: 8) {
                            stepButton
                            againButton
                        }
                    }
                } else {
                    stepButton
                }
            }.padding(.horizontal, 18).padding(.vertical, 14)
        }
        .background(Color.console.ignoresSafeArea())
        .frame(width: compact ? nil : 490, height: compact ? nil : 570)
    }

    /// The one thing most likely to help. Repeating the same check won't change the result.
    private enum Step: Equatable {
        case repeatTrial, useMotion, useSurface, save
        case tryMotion, trySensitivity, trySurface, fast, relearn(String)
        case again
        var changesSomething: Bool {
            switch self {
            case .tryMotion, .trySensitivity, .trySurface, .fast, .relearn: true
            case .repeatTrial, .useMotion, .useSurface, .save, .again: false
            }
        }
    }
    private var step: Step {
        if studio.sensitivityTimingReview != nil { return .repeatTrial }
        if studio.canUseSurfaceAudio { return .useSurface }
        if studio.canUseEarlierMotion { return .useMotion }
        if studio.canSaveTrial { return .save }
        // The same order as the cards above.
        if studio.timingTrial == nil {
            if studio.timingOffer != nil { return .tryMotion }
            if studio.sensitivityOffer != nil { return .trySensitivity }
            if studio.sensitivityCard == nil, studio.surfaceTrial == nil, studio.surfaceCard != nil { return .trySurface }
        }
        if studio.fastPair != nil { return .fast }
        return report.padToRelearn(where: canRelearn).map(Step.relearn) ?? .again
    }
    private func canRelearn(_ id: String) -> Bool {
        studio.canLearn && studio.setup.zones.first { $0.id == id }?.cameraOnly == false
    }
    private var stepButton: some View {
        let (title, icon): (String, String) = switch step {
        case .repeatTrial: ("Try again", "arrow.clockwise")
        case .useMotion: ("Use earlier motion", "checkmark")
        case .useSurface: ("Use surface audio", "checkmark")
        case .save: ("Save sensitivity", "checkmark")
        case .tryMotion: ("Try earlier motion", "camera.viewfinder")
        case .trySensitivity: ("Try \(studio.sensitivityOffer?.direction == .more ? "higher" : "lower") sensitivity", "mic")
        case .trySurface: ("Try surface audio", "waveform")
        case .fast: ("Fast check", "hare")
        case .relearn(let id): ("Relearn \(studio.checkName(id))", "hand.tap")
        case .again: ("Check again", "arrow.clockwise")
        }
        return Button(action: take) {
            Label(title, systemImage: icon).font(.headline).foregroundStyle(.black).lineLimit(1)
                .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 46)
                .background(Color.ember, in: Capsule())
        }.buttonStyle(PressStyle())
    }
    private func take() {
        switch step {
        case .repeatTrial: studio.repeatSensitivity()
        case .useMotion: studio.useEarlierMotion()
        case .useSurface: studio.useSurfaceAudio()
        case .save: studio.saveSensitivity()
        case .tryMotion: studio.tryEarlierMotion()
        case .trySensitivity: studio.trySensitivity()
        case .trySurface: studio.trySurfaceAudio()
        case .fast: if let pair = studio.fastPair { studio.beginFastCheck(pair.0, pair.1) }
        case .relearn(let id): studio.relearn(id)
        case .again: studio.repeatCheck()
        }
    }
    private var againButton: some View {
        Button { studio.repeatCheck() } label: {
            Text("Check again").font(.headline).foregroundStyle(Color.ember).lineLimit(1)
                .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 46)
                .background(Color.ember.opacity(0.12), in: Capsule())
        }.buttonStyle(PressStyle())
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 15) {
            let score = report.score
            if !report.finished {
                Text("Ended early · only finished prompts count").font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                metric("Right", "\(score.correct)/\(score.prompts)", score.correct == score.prompts ? .mint : .white)
                metric("Missed", "\(score.missed)", score.missed > 0 ? .ember : .white)
                metric("Wrong", "\(score.wrong)", score.wrong > 0 ? .ember : .white)
                metric("Extra", "\(score.extras)", score.extras > 0 ? .ember : .white)
            }.accessibilityElement(children: .combine)
            if report.restDuration > 0 {
                Label("\(notes(report.restHits)) during the rest", systemImage: "pause.circle")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(report.restHits == 0 ? Color.mint : .ember)
                if report.restHits > 0 {
                    Text("These count as extras. Keep the surface still, or check the speaker in Settings → Audio.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            if report.slideDuration > 0 {
                Label("\(notes(report.slideHits)) while sliding", systemImage: "hand.draw")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(report.slideHits == 0 ? Color.mint : .ember)
                if studio.micTrial == nil, let mic = studio.micComparison, mic.isScrapeCheck, mic.usual.slideHits != report.slideHits {
                    Text("The mic heard \(mic.usual.slideHits).")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if report.finished && report.slideHits > 0 && score.hits < score.prompts {
                    Text("Some taps were missed too. Check the mic position before reducing sensitivity.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            if let trial = studio.timingTrial ?? studio.timingOffer {
                timing(trial)
            } else if let trial = studio.sensitivityCard {
                sensitivity(trial)
            } else if let trial = studio.surfaceCard {
                surface(trial)
            } else if let route = studio.adjustmentReview {
                activeRoute(route)
            }
            if studio.fastPair != nil {
                Text("Slow taps work. Now try playing fast.").font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color.ember.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
            }
            ForEach(report.rows) { row in
                padRow(row)
            }
            if score.wrong > 0 {
                Text("Wrong means another pad played, or more than one.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func notes(_ count: Int) -> String { count == 0 ? "No notes" : count == 1 ? "1 note" : "\(count) notes" }

    private func transitions(_ comparison: PairRouteComparison) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Same pad · \(comparison.repeats.ordinary) → \(comparison.repeats.candidate) of \(comparison.repeats.prompts)")
            Text("Switched pads · \(comparison.switches.ordinary) → \(comparison.switches.candidate) of \(comparison.switches.prompts)")
        }.monospacedDigit()
    }

    private func activeRoute(_ route: PairAdjustment) -> some View {
        let surface = route == .surfaceAudio
        let name = surface ? "Surface audio" : "Earlier motion"
        let camera = surface ? "Camera at impact" : "Usual timing"
        return VStack(alignment: .leading, spacing: 8) {
            Label("\(name) is on", systemImage: surface ? "waveform" : "camera.viewfinder").font(.headline)
            if let comparison = studio.adjustmentComparison {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(camera)  \(comparison.ordinary.score.correct)/8")
                    Text("\(name)  \(comparison.candidate.score.correct)/8")
                }.font(.headline.monospacedDigit()).accessibilityElement(children: .combine)
                Text("\(comparison.fixed) fixed · \(comparison.spoiled) made worse")
                    .foregroundStyle(comparison.spoiled > 0 ? Color.ember : .secondary).monospacedDigit()
                transitions(comparison)
                Text(surface ? "Done keeps surface audio on for this setup." : "Done keeps earlier motion on for this session.")
                    .foregroundStyle(.secondary)
                trialButton(surface ? "Turn off surface audio" : "Turn off earlier motion") {
                    studio.turnOffReviewedAdjustment()
                }
            } else {
                Text("To compare the same eight taps, play one note per prompt and keep the rest quiet.")
            }
        }
        .font(.callout).fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14).padding(.vertical, 13).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.ember.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
    }

    private func timing(_ trial: PairTimingTrial) -> some View {
        let frames = trial.framesBack == 1 ? "1 frame" : "\(trial.framesBack) frames"
        return VStack(alignment: .leading, spacing: 8) {
            Label("Camera timing", systemImage: "camera.viewfinder").font(.headline)
            if studio.timingTrial == nil {
                Text("Both pads kept triggering each other. Motion \(frames) earlier matched \(trial.earlierCorrect) of 8 taps.")
                Text("Repeat the same taps to try that timing. The sound won’t wait for another frame.")
                    .foregroundStyle(.secondary)
            } else if !report.finished {
                Text("The trial ended early. Your usual camera timing is back.")
            } else if let comparison = studio.timingComparison {
                Text("Same 8 taps · correct pads").font(.subheadline.weight(.medium))
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 18) {
                        Text("Usual  \(comparison.ordinary.score.correct)/8")
                        Text("Earlier  \(comparison.earlier.score.correct)/8")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Usual  \(comparison.ordinary.score.correct)/8")
                        Text("Earlier  \(comparison.earlier.score.correct)/8")
                    }
                }.font(.headline.monospacedDigit()).accessibilityElement(children: .combine)
                Text("\(comparison.fixed) fixed · \(comparison.spoiled) made worse")
                    .foregroundStyle(.secondary).monospacedDigit()
                transitions(comparison)
                if studio.canUseEarlierMotion {
                    Text("Both pads improved. Use earlier motion for this session or choose Done to keep your usual timing.")
                } else if !comparison.helpedBoth {
                    Text("Earlier motion didn’t improve both pads on these taps. Your usual timing is back.")
                } else if !comparison.repeats.improved {
                    Text("Earlier motion didn’t improve same-pad taps. Your usual timing is back.")
                } else if !comparison.switches.improved {
                    Text("Earlier motion didn’t help when you switched pads. Your usual timing is back.")
                } else {
                    Text("Your usual timing is back. Aim for three correct taps per pad.")
                }
            } else {
                Text("Your usual timing is back. A comparison needs one mic hit per prompt and no extra hits.")
            }
        }
        .font(.callout).fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14).padding(.vertical, 13).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.ember.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
    }

    private func surface(_ trial: SurfaceTrial) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Surface audio", systemImage: "waveform").font(.headline)
            if studio.surfaceTrial == nil {
                Text("Repeat the check to hear whether the sound of each pad helps the camera tell them apart.")
                Text("This adds 5 ms plus processing time. It turns off after the check.")
                    .foregroundStyle(.secondary)
            } else if !report.finished {
                Text("The check ended early. Surface audio is off.")
            } else if let comparison = studio.surfaceComparison {
                Text("Same 8 taps · correct pads").font(.subheadline.weight(.medium))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Camera at impact  \(comparison.ordinary.score.correct)/8")
                    Text("With surface audio  \(comparison.candidate.score.correct)/8")
                }.font(.headline.monospacedDigit()).accessibilityElement(children: .combine)
                Text("\(comparison.fixed) fixed · \(comparison.spoiled) made worse")
                    .foregroundStyle(.secondary).monospacedDigit()
                if let issue = trial.issue(comparison) {
                    Text(surfaceMessage(issue))
                } else {
                    Text("Turn it on for this setup if the extra wait feels right. Done leaves it off.")
                }
            } else {
                Text("Surface audio is off. A comparison needs one mic hit and one pad choice from each route per tap, plus a quiet rest.")
            }
        }
        .font(.callout).fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14).padding(.vertical, 13).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.ember.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
    }

    private func surfaceMessage(_ issue: SurfaceTrial.Issue) -> String {
        switch issue {
        case .spoiled: "Surface audio changed a correct tap to the wrong pad. It’s off."
        case .unchanged: "Both routes picked the same pads. Surface audio is off."
        case .oneFix: "Only one tap improved. Surface audio is off."
        case .weakPad: "Aim for three correct taps on each pad. Surface audio is off."
        case .firstCheck: "The score needs to beat the first check without either pad getting worse. Surface audio is off."
        }
    }

    private func sensitivityMessage(_ issue: SensitivityTrial.Issue) -> String {
        switch issue {
        case .incomplete: "The comparison was interrupted. Check again to retry."
        case .missedPad: "One pad missed more taps than on the first check."
        case .wrongPad: "One pad had more wrong notes than on the first check."
        case .moreDuringRest: "More notes played during rest than on the first check."
        case .moreExtras: "More extra notes played than on the first check."
        case .noRecovery: "The repeat didn’t recover more correct taps."
        case .noReduction: "The repeat didn’t reduce extra notes."
        case .noSlideReduction: "The repeat didn’t reduce notes during the slide."
        case .extraWhileTapping: "The repeat added extra notes during the taps."
        case .microphone(.differentAttack): shiftedAttackMessage
        case .microphone(.moreDuringSlide): "The trial picked up more sounds during the slide."
        case .microphone(.noSlideReduction): "Both settings heard the same number of sounds during the slide."
        case .microphone(.extraWhileTapping): "The trial picked up more extra sounds during the taps."
        case .microphone(.sameCoverage): "The usual setting heard the same prompts on this repeat."
        case .microphone(.sameExtras): "Both settings heard the same number of extra sounds."
        case .microphone(.lostResponse): "The trial missed a prompt the usual setting heard."
        case .microphone(.extraResponses): "The trial picked up more extra sounds."
        case .microphone(.moreDuringRest): "The trial picked up more sounds during rest."
        }
    }

    private var shiftedAttackMessage: String {
        guard let shift = studio.micComparison?.shiftedAttack else {
            return "The mic settings disagreed on the timing of a tap."
        }
        if let count = studio.micComparison?.shiftedCount, count > 1 {
            return "\(count) taps were heard at a different time with the trial setting."
        }
        let when = shift.offset < 0 ? "earlier" : "later"
        let ms = Int((abs(shift.offset) * 1000).rounded())
        return "\(studio.checkName(shift.zone)) tap \(shift.repetition) was heard \(ms) ms \(when) with the trial setting."
    }

    private func sensitivity(_ trial: SensitivityTrial) -> some View {
        func percent(_ threshold: Float) -> String {
            var setup = studio.setup
            setup.threshold = threshold
            return "\(Int((100 * setup.sensitivity).rounded()))%"
        }
        /// Notes while sliding are extras too. Count each one once.
        func stray(_ notes: MicComparison.Responses) -> String {
            report.isScrapeCheck
                ? " · \(max(0, notes.extras - notes.slideHits)) extra · \(notes.slideHits) sliding" : " · \(notes.extras) extra"
        }
        let ranTrial = studio.micTrial != nil
        let direction = trial.direction == .more ? "higher" : "lower"
        let original = trial.baseline.score
        let name = Label("Mic sensitivity", systemImage: "mic").font(.headline)
        let change = Text("\(percent(trial.original)) → \(percent(trial.threshold))")
            .font(.subheadline.monospacedDigit()).fixedSize()
            .accessibilityLabel("From \(percent(trial.original)) to \(percent(trial.threshold))")
        return VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    name
                    Spacer(minLength: 0)
                    change
                }
                VStack(alignment: .leading, spacing: 4) {
                    name
                    change
                }
            }
            if ranTrial {
                if studio.savedTrial {
                    Label("Saved \(direction) sensitivity.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.mint)
                } else if !report.finished {
                    Text("Trial ended early. Your previous sensitivity is back.")
                } else {
                    // Leave room for the question when a tap moved.
                    if studio.sensitivityTimingReview == nil {
                        Text("First check · \(original.correct)/\(original.prompts) right" + (original.problems.map { " · " + $0 } ?? ""))
                            .monospacedDigit()
                    }
                    if let mic = studio.micComparison {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Both settings on this repeat").fontWeight(.semibold)
                            Text("\(percent(trial.original)) heard \(mic.usual.hits)/\(mic.usual.prompts)"
                                + stray(mic.usual))
                            Text("\(percent(trial.threshold)) heard \(mic.trial.hits)/\(mic.trial.prompts)"
                                + stray(mic.trial))
                        }.monospacedDigit()
                    }
                    if let shift = studio.sensitivityTimingReview {
                        Text(shiftedAttackMessage)
                        Text("Did the notes follow your taps?").fontWeight(.semibold)
                        trialButton("Yes, save for all pads") { studio.saveSensitivity(confirming: shift) }
                    } else if let issue = studio.sensitivityIssue {
                        Text(sensitivityMessage(issue))
                        Text("Kept your previous sensitivity.").foregroundStyle(.secondary)
                    } else {
                        Text("Save it for all pads, or choose Done to keep \(percent(trial.original)).")
                    }
                }
            } else {
                let mic = trial.direction == .more ? "more" : "less"
                Text(report.isScrapeCheck
                    ? "Repeat the soft taps and the slide with a \(mic) sensitive mic."
                    : "Repeat the taps with a \(mic) sensitive mic.")
            }
        }
        .font(.callout).fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14).padding(.vertical, 13).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.ember.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
    }

    private func trialButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ember)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.ember.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
        }.buttonStyle(PressStyle())
    }

    private func metric(_ label: String, _ value: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 24, weight: .bold, design: .rounded))
                .monospacedDigit().foregroundStyle(tint)
        }.lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func padRow(_ row: CheckReview.Row) -> some View {
        let zone = studio.setup.zones.first { $0.id == row.id }
        let name = studio.checkName(row.id)
        let other = studio.setup.zones.first { $0.id == row.mistakenFor }
        let clean = row.correct == row.prompts
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: clean ? "checkmark.circle.fill" : "circle.dashed")
                    .foregroundStyle(clean ? Color.mint : Color.ember)
                Text(name).font(.headline)
                Spacer(minLength: 0)
                Text("\(row.correct)/\(row.prompts) right").font(.subheadline.weight(.semibold))
                    .monospacedDigit().fixedSize()
            }
            if !clean {
                Text([(row.missed, "missed"), (row.wrong, "wrong")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: " · "))
                    .font(.callout).foregroundStyle(.secondary)
                if let other {
                    Text(
                        "Mistaken for \(studio.checkName(other.id)). Move the outlines apart, or relearn it with the other hand still."
                    )
                    .font(.callout)
                } else if row.missed > 0 {
                    Text(zone?.cameraOnly == true ? "Keep your hand in view of the camera."
                        : "Tap harder or move the mic closer.").font(.callout)
                }
                // The big button already offers it for the worst pad.
                if canRelearn(row.id), step != .relearn(row.id) {
                    Button {
                        studio.relearn(row.id)
                    } label: {
                        Label("Relearn \(name)", systemImage: "hand.tap")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.ember)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }.buttonStyle(PressStyle())
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14).padding(.vertical, 13)
        .background(Color.shell, in: RoundedRectangle(cornerRadius: 16))
    }
}
