import CouchDrumsCore
import SwiftUI

/// Keep each physical pad separate, even when two pads play the same note.
struct CheckResults: View {
    @ObservedObject var studio: Studio
    let report: CheckReview
    let compact: Bool
    @State private var reviewingTiming = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(report.isScrapeCheck ? "Scrape check" : studio.checkedPair ? "Pair check" : "Quick check")
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                Spacer()
                Button("Done") { studio.panel = nil }
                    .buttonStyle(.plain).foregroundStyle(Color.ember)
                    .frame(minWidth: 48, minHeight: 44).keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 20).padding(.vertical, 8)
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
            HStack(spacing: 12) {
                if !studio.canRecord {
                    Text("Go live with the mic to check again.").font(.callout).foregroundStyle(.secondary)
                } else {
                    let saving = studio.canSaveTrial
                    let review = studio.sensitivityTimingReview
                    let earlier = studio.canUseEarlierMotion
                    let surface = studio.canUseSurfaceAudio
                    let action = review != nil ? "Review timing" : earlier ? "Use earlier motion" : saving ? "Save sensitivity"
                        : surface ? "Use surface audio" : "Check again"
                    Button {
                        if review != nil { reviewingTiming = true }
                        else if surface { studio.useSurfaceAudio() }
                        else if earlier { studio.useEarlierMotion() }
                        else if saving { studio.saveSensitivity() }
                        else { studio.repeatCheck() }
                    } label: {
                        Label(action, systemImage: review != nil ? "clock" : saving || earlier || surface ? "checkmark" : "arrow.clockwise")
                            .font(.headline).foregroundStyle(.black)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(Color.ember, in: Capsule())
                    }.buttonStyle(PressStyle())
                    .confirmationDialog("Did the notes follow your taps?", isPresented: $reviewingTiming,
                                        titleVisibility: .visible, presenting: review) { shift in
                        Button("Save sensitivity for all pads") { studio.saveSensitivity(confirming: shift) }
                        Button("Keep current sensitivity", role: .cancel) {}
                    } message: { _ in
                        Text(shiftedAttackMessage + " If you’re unsure, keep your current setting.")
                    }
                }
            }.padding(.horizontal, 18).padding(.vertical, 14)
        }
        .background(Color.console.ignoresSafeArea())
        .frame(width: compact ? nil : 490, height: compact ? nil : 570)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 15) {
            let score = report.score
            if !report.finished {
                Text("Ended early · only finished prompts count").font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                metric("Correct taps", "\(score.correct)/\(score.prompts)", .mint)
                metric("Missed", "\(score.prompts - score.hits)", .white)
                metric("Extra hits", "\(score.extras)", score.extras > 0 ? .ember : .white)
            }.accessibilityElement(children: .combine)
            if report.restDuration > 0 {
                let duration = String(format: "%.1f", report.restDuration)
                Label("\(report.restHits) during the \(duration)s rest", systemImage: "pause.circle")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(report.restHits == 0 ? Color.mint : .ember)
                if report.restHits > 0 {
                    Text("Rest hits count as extras. Keep the surface still and check for speaker bleed.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            if report.slideDuration > 0 {
                let duration = String(format: "%.1f", report.slideDuration)
                Label("\(report.slideHits) while sliding for \(duration)s", systemImage: "hand.draw")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(report.slideHits == 0 ? Color.mint : .ember)
                if studio.micTrial == nil, let mic = studio.micComparison, mic.isScrapeCheck {
                    Text("Mic responses during the slide · \(mic.usual.slideHits)")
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
            if let pair = studio.fastPair {
                HStack {
                    Text("Slow taps work. Now try playing fast.").font(.callout)
                    Spacer(minLength: 8)
                    Button("Fast check") { studio.beginFastCheck(pair.0, pair.1) }.buttonStyle(.bordered).fixedSize()
                }.padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color.ember.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
            }
            ForEach(report.rows) { row in
                padRow(row)
            }
            Text(
                "Each prompt expects one tap. A different pad or a chord on the first strike counts as wrong. Extra notes count separately."
            )
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func transitions(_ comparison: PairRouteComparison) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Same pad · \(comparison.repeats.ordinary) → \(comparison.repeats.candidate) of \(comparison.repeats.prompts)")
            Text("Switched pads · \(comparison.switches.ordinary) → \(comparison.switches.candidate) of \(comparison.switches.prompts)")
            Text("The first tap counts only in the total.").font(.caption).foregroundStyle(.secondary)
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
                trialButton("Try earlier motion") { studio.tryEarlierMotion() }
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
                trialButton("Try surface audio") { studio.trySurfaceAudio() }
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
        let when = shift.offset < 0 ? "earlier" : "later"
        let name = studio.checkName(shift.zone)
        return "\(name) tap \(shift.repetition) · The trial responded over 5 ms \(when). The settings may have picked up different sounds."
    }

    private func sensitivity(_ trial: SensitivityTrial) -> some View {
        func percent(_ threshold: Float) -> String {
            var setup = studio.setup
            setup.threshold = threshold
            return "\(Int((100 * setup.sensitivity).rounded()))%"
        }
        let ranTrial = studio.micTrial != nil
        let direction = trial.direction == .more ? "higher" : "lower"
        let original = trial.baseline.score
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Label("Mic sensitivity", systemImage: "mic").font(.headline)
                Spacer(minLength: 0)
                Text("\(percent(trial.original)) → \(percent(trial.threshold))")
                    .font(.subheadline.monospacedDigit()).fixedSize()
                    .accessibilityLabel("From \(percent(trial.original)) to \(percent(trial.threshold))")
            }
            if ranTrial {
                if studio.savedTrial {
                    Label("Saved \(direction) sensitivity.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.mint)
                } else if !report.finished {
                    Text("Trial ended early. Your previous sensitivity is back.")
                } else {
                    Text("First check · \(original.correct) right · \(original.prompts - original.hits) missed · \(original.extras) extra")
                        .monospacedDigit()
                    if let mic = studio.micComparison {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Mic responses on this repeat").fontWeight(.semibold)
                            if report.isScrapeCheck {
                                Text("During slide · \(mic.usual.slideHits) usual · \(mic.trial.slideHits) trial")
                            }
                            Text("Usual · \(mic.usual.hits)/\(mic.usual.prompts) prompts · \(mic.usual.extras) extra")
                            Text("Trial · \(mic.trial.hits)/\(mic.trial.prompts) prompts · \(mic.trial.extras) extra")
                        }.monospacedDigit()
                    }
                    if studio.sensitivityTimingReview != nil {
                        Text(shiftedAttackMessage)
                        Text("Review timing before saving, or choose Done to keep your previous setting.")
                            .foregroundStyle(.secondary)
                    } else if let issue = studio.sensitivityIssue {
                        Text(sensitivityMessage(issue))
                        Text("Kept your previous sensitivity.").foregroundStyle(.secondary)
                    } else {
                        Text("Save for all pads in this setup, or choose Done to keep your previous setting.")
                    }
                }
            } else {
                Text(trial.direction == .more
                    ? "Repeat the taps with a more sensitive mic. Listen for extra hits."
                    : "Repeat the taps with a less sensitive mic. Listen for misses.")
                Text(report.isScrapeCheck
                     ? "Repeat the soft taps and the same slide. Both settings listen. Only the trial plays notes."
                     : "Both settings will check the same taps. Only the trial plays notes.")
                    .foregroundStyle(.secondary)
                trialButton("Try \(direction) sensitivity") { studio.trySensitivity() }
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
                Text("\(row.wrong) wrong · \(row.missed) missed").font(.callout).foregroundStyle(.secondary)
                if let other {
                    Text(
                        "Mistaken for \(studio.checkName(other.id)). Check the outlines and keep the other hand still when learning."
                    )
                    .font(.callout)
                } else if row.missed > 0 {
                    Text("Check the mic level and make sure the contact point is visible.").font(.callout)
                }
                if let zone, !zone.cameraOnly && studio.canLearn {
                    Button {
                        studio.relearn(zone.id)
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
