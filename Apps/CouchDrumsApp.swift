import CouchDrumsCore
import SwiftUI

extension Color {
    static let ember = Color(red: 1, green: 0.46, blue: 0.24)
    static let console = Color(red: 0.064, green: 0.068, blue: 0.079)
    static let shell = Color(red: 0.146, green: 0.155, blue: 0.177)
}

extension Instrument {
    var tint: Color {
        switch self {
        case .snare: return .ember
        case .rackTom, .floorTom: return Color(red: 0.54, green: 0.8, blue: 0.77)
        case .leftKick, .rightKick: return Color(red: 0.68, green: 0.72, blue: 0.88)
        default: return Color(red: 0.96, green: 0.77, blue: 0.43)
        }
    }
}

struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(!enabled ? 0.48 : configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed && !reduce ? 0.97 : 1)
            .animation(reduce ? nil : .easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

#if !RENDER_SNAPSHOTS
/// Keep the screen on while `on` is true, and hand control back afterwards.
@MainActor private enum Awake {
    #if os(macOS)
    private static var activity: NSObjectProtocol?
    static func set(_ on: Bool) {
        if on, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Playing drums")
        } else if !on, let held = activity {
            ProcessInfo.processInfo.endActivity(held)
            activity = nil
        }
    }
    #else
    static func set(_ on: Bool) { UIApplication.shared.isIdleTimerDisabled = on }
    #endif
}

@main struct CouchDrumsApp: App {
    @StateObject private var studio = Studio()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        #if os(macOS)
        Window("Couch Drums", id: "kit") {
            Console(studio: studio)
                .frame(minWidth: 810, minHeight: 610)
                .onChange(of: studio.staysAwake, initial: true) { _, on in Awake.set(on) }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) {
                    _ in
                    studio.shutdown()
                }
        }
        .defaultSize(width: 1080, height: 760)
        .windowStyle(.hiddenTitleBar)
        .commands { PadCommands(studio: studio) }
        #else
        WindowGroup {
            Console(studio: studio)
                .onChange(of: phase) { _, value in if value == .background { studio.shutdown() } }
                .onChange(of: studio.staysAwake, initial: true) { _, on in Awake.set(on) }
        }
        #endif
    }
}

#endif

struct Console: View {
    @State private var choosingRecording = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @ObservedObject var studio: Studio
    var compact: Bool = {
        #if os(iOS)
        true
        #else
        false
        #endif
    }()
    var body: some View {
        GeometryReader { geometry in
            if compact && geometry.size.width > geometry.size.height {
                landscape(width: geometry.size.width)
            } else {
                vertical(width: geometry.size.width)
            }
        }
        // This screen doesn't scroll. Larger text would push the controls off it.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .background(Color.console.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(.ember)
        .sheet(item: $studio.panel) { panel in
            Group {
                switch panel {
                case .settings: StudioSettings(studio: studio, compact: compact)
                case .cameraSettings: StudioSettings(studio: studio, compact: compact, initialPage: .camera)
                case .welcome: Welcome(studio: studio, compact: compact)
                case .checkResults:
                    if let report = studio.checkReview {
                        CheckResults(studio: studio, report: report, compact: compact)
                    }
                case .setup: SetupsSheet(studio: studio, compact: compact)
                case .sound: SoundSheet(studio: studio, compact: compact)
                }
            }
            .preferredColorScheme(.dark).tint(.ember)
            .alert("Couch Drums", isPresented: alert) {
                alertButtons
            } message: {
                Text(studio.message ?? "")
            }
        }
        .alert(
            "Couch Drums",
            isPresented: Binding(
                get: { studio.panel == nil && studio.message != nil },
                set: { if !$0 { studio.message = nil } })
        ) {
            alertButtons
        } message: {
            Text(studio.message ?? "")
        }
    }
    private var video: Bool { (studio.live && studio.videoReady) || studio.editing }
    private func vertical(width: CGFloat) -> some View {
        let small = compact && width < 360
        return VStack(spacing: compact ? 9 : 16) {
            header
            if compact {
                HStack(spacing: 10) {
                    setupButton(hideIcon: small).frame(maxWidth: small ? 78 : 94)
                    sounds.disabled(studio.lockSettings)
                }
            }
            if video && !studio.editing { cameraBar }
            ZStack {
                if video {
                    // Setup and the fast check need the camera view more than the pads.
                    let settingUp = studio.fastChecking || (studio.coachStep.map { $0 != .ready } ?? false)
                    if compact && !studio.editing && !settingUp && studio.aspect > 1.28 {
                        GeometryReader { g in
                            VStack(spacing: 12) {
                                LiveStage(studio: studio)
                                    .frame(height: min(g.size.width / studio.aspect, g.size.height * 0.66))
                                PadBank(studio: studio, compact: true, mini: true)
                            }
                        }
                    } else {
                        LiveStage(studio: studio)
                    }
                } else {
                    PadBank(studio: studio, compact: compact)
                }
                prompt
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduce ? nil : .easeOut(duration: 0.14), value: studio.videoReady)
            if studio.showingBeatGuide {
                BeatStrip(studio: studio, compact: compact)
            }
            footer(narrow: small)
            transport(condensed: small)
        }
        .padding(.horizontal, small ? 10 : compact ? 14 : 24)
        .padding(.vertical, compact ? 8 : 19)
    }
    @ViewBuilder private func footer(narrow: Bool) -> some View {
        if studio.editing && studio.tutorial != .outlines {
            editBar
        } else if studio.looping {
            PadLoopStrip(studio: studio, compact: compact)
        } else if studio.showMIDI {
            midiRecording(narrow: narrow)
        } else if let i = studio.learningZone ?? studio.reviewZone {
            guide(i)
        } else if let check = studio.fastCheck {
            FastCheckCard(studio: studio, check: check, compact: compact)
        } else if let score = studio.progress ?? studio.checkResult {
            accuracy(score)
        } else if studio.guiding || studio.savedLabels != nil {
            recording
        } else if let step = studio.coachStep {
            SetupCoach(studio: studio, step: step, compact: compact)
        } else if studio.showingCameraMoved {
            cameraMoved()
        } else {
            performanceMeter(narrow: narrow)
        }
    }
    private var dismiss: some View {
        Button { studio.dismissResult() } label: {
            Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(PressStyle()).accessibilityLabel("Dismiss results")
    }

    private func accuracy(_ score: PromptScore) -> some View {
        ViewThatFits(in: .horizontal) {
            accuracyRow(score, details: true)
            accuracyRow(score, details: false)
        }
    }
    private func accuracyRow(_ score: PromptScore, details: Bool) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(score.correct)/\(score.prompts)")
                        .font(.system(size: compact ? 20 : 23, weight: .bold, design: .rounded))
                    Text("right").font(compact ? .subheadline : .system(size: 15)).foregroundStyle(.secondary)
                }
                Text(score.problems ?? "No mistakes").font(compact ? .caption : .system(size: 13)).lineLimit(2)
                    .foregroundStyle(score.problems == nil ? Color.mint : .ember)
                    .opacity(score.prompts + score.extras == 0 ? 0 : 1)
            }.monospacedDigit().accessibilityElement(children: .ignore)
                .accessibilityLabel("\(score.correct) of \(score.prompts) right")
                .accessibilityValue(score.problems ?? "")
            Spacer(minLength: 0)
            if !studio.checking {
                Button { studio.panel = .checkResults } label: {
                    Group {
                        if details { Text("Details").font((compact ? Font.subheadline : .system(size: 14)).weight(.semibold)).padding(.horizontal, 8) }
                        else { Image(systemName: "list.bullet") }
                    }.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(PressStyle()).foregroundStyle(Color.ember)
                    .accessibilityLabel("Results by pad").help("See misses and wrong hits for each pad")
                dismiss
            }
        }.padding(.leading, 14).padding(.trailing, studio.checking ? 14 : 2).padding(.vertical, 7)
            .background(Color.shell, in: RoundedRectangle(cornerRadius: 14))
    }

    private func midiRecording(narrow: Bool) -> some View {
        HStack(spacing: 8) {
            switch studio.padStatus {
            case .idle:
                EmptyView()
            case .recording(let count):
                Image(systemName: "record.circle.fill").foregroundStyle(Color.ember)
                if studio.live {
                    takeLabel(studio.finishingMIDI ? "Finishing MIDI…" : "Live MIDI · \(hitCount(count))",
                              "No audio or video saved")
                } else {
                    takeLabel(count == 0 ? "MIDI ready" : "Recording MIDI · \(hitCount(count))",
                              count == 0 ? "Tap a pad to start" : "Pads only · \(studio.preferences.bpm) BPM")
                }
                if !studio.live { DynamicsMenu(studio: studio, narrow: narrow) }
            case .retry(let count):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.ember)
                takeLabel("Unsaved MIDI · \(hitCount(count))", "Retry before quitting")
            case .saved(let count, let url):
                if let issue = studio.midiIssue {
                    let detail = switch issue {
                    case .interrupted: "Live play was interrupted"
                    case .timeout: "Last notes may be missing"
                    case .queueLoss: "Some events were dropped"
                    case .limit: "Recording limit reached"
                    }
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.ember)
                    takeLabel("Partial MIDI · \(hitCount(count))", detail)
                } else {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.mint)
                    takeLabel("MIDI saved · \(hitCount(count))",
                              compact ? "Files / Couch Drums" : "Documents / Couch Drums")
                }
                HStack(spacing: compact ? 0 : 8) {
                    if compact {
                        ShareLink(item: url) { Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44) }
                            .accessibilityLabel("Share MIDI file")
                    } else {
                        #if os(macOS)
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            .buttonStyle(.bordered)
                        #endif
                    }
                    dismiss
                }
            }
        }.frame(minHeight: 44).padding(.leading, 14).padding(.trailing, 4).padding(.vertical, 5)
            .background(Color.shell, in: RoundedRectangle(cornerRadius: 14))
    }

    /// The app follows small knocks by itself. This one was too big.
    private func cameraMoved(stacked: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "camera.viewfinder").foregroundStyle(Color.ember)
                takeLabel("Camera moved", "Put it back or fix the outlines")
                if !stacked { fixOutlines }
                Button { studio.dismissCameraMoved() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(PressStyle()).accessibilityLabel("Dismiss")
            }
            if stacked { fixOutlines }
        }.padding(.leading, 14).padding(.trailing, 2).padding(.vertical, 5)
            .background(Color.shell, in: RoundedRectangle(cornerRadius: 14))
    }
    private var fixOutlines: some View {
        Button { studio.fixOutlines() } label: {
            Text("Outlines").font((compact ? Font.subheadline : .system(size: 14)).weight(.semibold))
                .padding(.horizontal, 8).frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(PressStyle()).foregroundStyle(Color.ember).fixedSize()
    }

    private func hitCount(_ count: Int) -> String { count == 1 ? "1 hit" : "\(count) hits" }

    private func takeLabel(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.bold()).monospacedDigit()
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }.lineLimit(2).minimumScaleFactor(0.8).accessibilityElement(children: .combine)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var recording: some View {
        // The same warning as a partial MIDI take.
        let partial = studio.savedPair?.pair?.complete == false || studio.savedPhrases?.phrases?.isEmpty == true
        return HStack(spacing: 8) {
            Image(systemName: studio.guiding ? "record.circle.fill"
                : partial ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(studio.guiding || partial ? Color.ember : Color.mint)
            VStack(alignment: .leading, spacing: 2) {
                if studio.guiding {
                    Text("Recording camera and mic").font(.subheadline.bold())
                    Text(studio.recordingPair ? "Eight taps, then two seconds of rest"
                        : studio.recordingPhrases ? "Six taps on each pad, then two fast phrases"
                        : studio.freePlaying ? "Play freely. Finish to save early." : "Six taps on each pad, then 30 seconds of free play")
                        .font(.caption).foregroundStyle(.secondary)
                } else if let play = studio.savedPair, let pair = play.pair {
                    Text(pair.complete ? "Pair saved · \(play.score.correct)/8 right" : "Partial pair saved")
                        .font(.subheadline.bold())
                    Text(studio.exportingMovie ? "Preparing Review.mov…"
                        : pair.complete ? "\(play.score.extras) extra · \(pair.restHits) during rest"
                        : "\(play.score.prompts)/8 prompts finished · Repeat for a full score")
                        .font(.caption).foregroundStyle(.secondary)
                } else if let play = studio.savedPhrases, let phrases = play.phrases {
                    Text(phrases.isEmpty ? "Take saved without a fast phrase"
                        : "Saved · \(phrases.map(\.right).reduce(0, +))/\(phrases.map(\.notes.count).reduce(0, +)) fast taps right")
                        .font(.subheadline.bold())
                    Text(studio.exportingMovie ? "Preparing Review.mov…"
                        : phrases.count == 2 ? "Both phrases heard in full"
                        : "\(phrases.count) of 2 phrases heard · Record again for both")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Saved · \(studio.savedLabels ?? 0) suggested labels").font(.subheadline.bold())
                    Text(studio.exportingMovie ? "Preparing Review.mov…" :
                         compact ? "Files / On My iPhone / Couch Drums" : "Documents / Couch Drums")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.lineLimit(3).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
            if !studio.guiding, let url = studio.lastTake {
                HStack(spacing: compact ? 0 : 8) {
                    if compact {
                        ShareLink(item: url) { Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44) }
                            .accessibilityLabel("Share recording folder").disabled(studio.exportingMovie)
                    } else {
                        #if os(macOS)
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            .buttonStyle(.bordered)
                        #endif
                    }
                    dismiss
                }
            }
        }.frame(minHeight: 44).padding(.leading, 14).padding(.trailing, 4).padding(.vertical, 5)
            .background(Color.shell, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder private var prompt: some View {
        if !studio.prompt.isEmpty && !studio.guiding && !studio.checking {
            VStack {
                Text(studio.prompt).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10).background(
                        .black.opacity(0.83), in: Capsule())
                Spacer()
            }.padding(.top, 14).allowsHitTesting(false)
        }
    }
    private func landscape(width: CGFloat) -> some View {
        HStack(spacing: 16) {
            VStack(spacing: 5) {
                if video && !studio.editing { cameraBar }
                ZStack {
                    if video {
                        LiveStage(studio: studio)
                    } else {
                        PadBank(studio: studio, compact: true, mini: true)
                    }
                    prompt
                }
                if studio.editing || studio.isCalibrating || studio.tutorial != nil || studio.guiding
                    || studio.checking || studio.fastCheck != nil || studio.checkResult != nil || studio.savedLabels != nil
                    || studio.showMIDI || (studio.padsOnly && (studio.looping || studio.showingBeatGuide)) {
                    footer(narrow: true)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: 9) {
                HStack(spacing: 6) {
                    setupButton()
                    Spacer(minLength: 0)
                    Button {
                        studio.panel = .sound
                    } label: {
                        Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44).background(
                            Color.shell, in: Circle())
                    }.disabled(studio.lockMix).accessibilityLabel("Sounds")
                    Button {
                        studio.panel = .settings
                    } label: {
                        Image(systemName: "gearshape").frame(width: 44, height: 44).background(
                            Color.shell, in: Circle())
                    }.disabled(studio.lockSettings).accessibilityLabel("Studio settings")
                }.buttonStyle(PressStyle()).font(.system(size: 17, weight: .medium))
                sounds.disabled(studio.lockSettings)
                Spacer(minLength: 0)
                if studio.sensor {
                    Label(studio.linkStatus, systemImage: "iphone.radiowaves.left.and.right").font(.caption)
                        .foregroundStyle(.mint)
                }
                if studio.showingCameraMoved {
                    cameraMoved(stacked: true)
                } else if studio.showingBeatGuide {
                    BeatStrip(studio: studio, compact: true, narrow: true)
                } else {
                    performanceMeter(narrow: true)
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) { transportActions(wide: true) }
                liveButton(wide: true)
            }.frame(width: min(264, max(220, width * 0.305)))
        }.padding(.horizontal, 12).padding(.vertical, 8)
    }

    @ViewBuilder private var alertButtons: some View {
        if studio.privacy != nil { Button("Open Settings") { studio.privacySettings() } }
        Button("OK", role: .cancel) {
            studio.message = nil
            studio.privacy = nil
        }
    }
    private func guideHeader(_ name: String, _ place: String?, _ action: String, _ reviewing: Bool,
                             spoken: String? = nil) -> some View {
        HStack(spacing: 10) {
            Text(name).font(.system(size: compact ? 20 : 22, weight: .bold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityLabel(place == nil ? [name, spoken].compactMap { $0 }.joined(separator: ", ") : name)
            if let place {
                Text(place).font(compact ? .subheadline : .system(size: 15))
                    .foregroundStyle(.secondary).fixedSize().accessibilityLabel(spoken ?? place)
            }
            Spacer(minLength: 0)
            if reviewing { Button("Retry") { studio.continueGuide(retry: true) }.fixedSize() }
            Button(action) { studio.continueGuide() }.fixedSize()
        }
    }
    @ViewBuilder private func guide(_ i: Int) -> some View {
        if studio.setup.zones.indices.contains(i), let position = studio.guideRun.firstIndex(of: i) {
            let reviewing = studio.reviewZone != nil
            let last = studio.guideRun.last == i
            let tip = reviewing ? studio.guideTip(for: i) : nil
            // The standard text styles are small on a Mac across the room.
            let detail = compact ? Font.subheadline : .system(size: 15)
            VStack(alignment: .leading, spacing: compact ? 6 : 8) {
                let name = studio.setup.zones[i].name
                let place = studio.returningToCheck ? "Relearn" : "Pad \(position + 1) of \(studio.guideRun.count)"
                let action = studio.returningToCheck ? (reviewing ? "Check again" : "Cancel")
                    : reviewing ? (last ? "Done" : "Next") : "Skip"
                // On a small iPhone the count gives way before the buttons do.
                ViewThatFits(in: .horizontal) {
                    guideHeader(name, place, action, reviewing)
                    if !studio.returningToCheck {
                        guideHeader(name, "\(position + 1)/\(studio.guideRun.count)", action, reviewing, spoken: place)
                    }
                    guideHeader(name, nil, action, reviewing, spoken: place)
                    guideHeader(name, nil, action == "Check again" ? "Check" : action, reviewing, spoken: place)
                }.buttonStyle(.bordered).frame(minHeight: compact ? 40 : 32)
                HStack(spacing: 5) {
                    ForEach(0..<6, id: \.self) { n in
                        Capsule().fill(n < studio.guideTaps ? Color.ember : .white.opacity(0.16)).frame(height: compact ? 6 : 8)
                    }
                }.accessibilityElement(children: .ignore).accessibilityLabel("\(studio.guideTaps) of 6 taps")
                if reviewing && studio.keptPreviousGuide {
                    Text("Kept your previous guide. Camera motion on \(studio.guideMotionTaps) of 6 taps. Keep your hand in view and retry.")
                        .font(detail).foregroundStyle(Color.ember)
                        .fixedSize(horizontal: false, vertical: true).padding(.vertical, 4)
                } else if reviewing {
                    let warning = studio.guideWarning.flatMap { $0.target == studio.setup.zones[i].id ? $0 : nil }
                    let canCheck = studio.guidePair != nil
                    let fix = canCheck && studio.guideTimingOffer != nil
                    let next = studio.upcomingPad.flatMap { studio.setup.zones.indices.contains($0) ? studio.setup.zones[$0].name : nil }
                    let message = next.map { "Learned. Next: \($0)." } ?? (fix ? "The camera mixes up these pads. Eight taps can test a fix."
                        : warning.map { $0.message(other: studio.checkName($0.rival)) }
                        ?? tip ?? (canCheck ? "Both pads learned. Try switches and repeats."
                            : "Six taps saved. Repeat if you move the camera."))
                    let color = next == nil && (fix || warning != nil || tip != nil) ? Color.ember : .white
                    Group {
                        if canCheck && next == nil {
                            CardRow(message: message, font: detail, color: color) {
                                Button { if fix { studio.tryGuideTiming() } else { studio.checkGuidePair() } } label: {
                                    Text(fix ? "Test fix" : "Check pair").frame(minHeight: compact ? 30 : 22)
                                }.buttonStyle(.bordered)
                                    .accessibilityHint(fix
                                        ? "Compare earlier camera motion with the usual timing on the same eight taps."
                                        : "End the guide and try eight taps, including two in a row on each pad.")
                            }
                        } else {
                            Text(message).font(detail).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
                        }
                    }.padding(.vertical, canCheck ? 2 : 4)
                } else if let advice = studio.guideAdvice {
                    if advice == .softer {
                        CardRow(message: "Not hearing your taps?", font: detail, color: .ember) {
                            Button { studio.hearSofterTaps() } label: {
                                Text("Hear softer taps").frame(minHeight: compact ? 30 : 22)
                            }.buttonStyle(.bordered)
                                .accessibilityHint("Raises mic sensitivity for every pad. You can lower it in Settings, Playing.")
                        }.padding(.vertical, 2)
                    } else {
                        Text(advice == .listening ? "Now hearing softer taps. Tap again." : "No taps heard. Tap harder, or move the mic closer.")
                            .font(detail).foregroundStyle(advice == .listening ? .white : Color.ember)
                            .fixedSize(horizontal: false, vertical: true).padding(.vertical, 4)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Tap \(studio.guideTaps + 1) of 6 · Leave half a second between taps.")
                            .foregroundStyle(.white)
                        if studio.guideMotionTaps < studio.guideTaps {
                            Text("Camera motion on \(studio.guideMotionTaps) of \(studio.guideTaps). Keep your hand in view.")
                                .foregroundStyle(Color.ember)
                        }
                    }
                    .font(detail).fixedSize(horizontal: false, vertical: true).padding(.vertical, 4)
                }
            }.padding(.horizontal, 14).padding(.vertical, 6)
                .background(Color.shell, in: RoundedRectangle(cornerRadius: 14))
        }
    }
    @ViewBuilder private var cameraBar: some View {
        if studio.guiding || studio.checking {
            ViewThatFits(in: .horizontal) {
                promptBar(named: true)
                promptBar(named: false)
            }.padding(.horizontal, 8).frame(minHeight: compact ? 44 : 32)
        } else { cameraControls }
    }
    /// The prompt matters more than the name of the check.
    private func promptBar(named: Bool) -> some View {
        let name = studio.guiding ? "Recording" : studio.micTrial != nil ? "Mic trial"
            : studio.timingTrial != nil ? "Timing trial" : studio.tryingSurfaceAudio ? "Surface trial"
            : studio.checkingScrapes ? "Scrape check" : studio.checkedPair ? "Pair check" : "Quick check"
        return HStack(spacing: 8) {
            Image(systemName: studio.guiding ? "record.circle.fill" : "checkmark.circle")
                .foregroundStyle(studio.guiding ? Color.ember : .mint)
                .accessibilityLabel(name).accessibilityHidden(named)
            if named {
                Text(name).font(compact ? .subheadline : .system(size: 15)).foregroundStyle(.secondary).fixedSize()
            }
            Spacer(minLength: 0)
            Text(studio.prompt)
                .font(compact ? .headline.monospacedDigit() : .system(size: 20, weight: .semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(studio.tapPrompt ? Color.ember : .primary)
            if !compact { Spacer() }
        }
    }
    private var cameraStatus: String {
        switch studio.cameraReading {
        case .measuring: return "Measuring…"
        case .waiting: return "Waiting…"
        case .live(let fps, let age, _):
            let rate = String(format: "%.0f fps", fps)
            return age.map { rate + String(format: " · %.0f ms", $0 * 1000) } ?? rate
        }
    }
    @ViewBuilder private var cameraControls: some View {
        if compact {
            ViewThatFits(in: .horizontal) {
                cameraRow()
                cameraRow(short: true)
            }
        } else {
            cameraRow()
        }
    }
    private func cameraRow(short: Bool = false) -> some View {
        HStack(spacing: 8) {
            if !compact || !studio.canLearn || studio.tutorial != nil {
                Circle().fill(Color.mint).frame(width: 7, height: 7)
                Text(studio.cameraFallback ? "Camera only" : studio.cameraLabel)
                    .lineLimit(1).font(.system(size: 13, weight: .medium))
            }
            if !compact { Spacer(minLength: 0) }
            if studio.earlierFrames != nil && studio.canLearn {
                Button { studio.resetPairTiming() } label: {
                    Label(compact ? "Earlier" : "Earlier motion", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.mint)
                        .frame(minHeight: compact ? 44 : 32)
                }.buttonStyle(PressStyle()).fixedSize()
                    .help("Turn off earlier motion").accessibilityLabel("Turn off earlier motion")
            } else if studio.canLearn && studio.tutorial == nil {
                Button { studio.startSurfaceGuide() } label: {
                    Label(short ? "Learn" : "Learn pads", systemImage: "hand.tap").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.ember).frame(minHeight: compact ? 44 : 32)
                }.buttonStyle(PressStyle()).fixedSize().accessibilityLabel("Learn pads")
            }
            if studio.canRecord && studio.tutorial == nil {
                Button { studio.beginCheck() } label: {
                    Label(short ? "Check" : "Quick check", systemImage: "checkmark.circle")
                        .font(.system(size: 13, weight: .semibold)).frame(minHeight: compact ? 44 : 32)
                }.buttonStyle(PressStyle()).fixedSize().help("Two taps on each pad. No recording.")
                    .accessibilityLabel("Quick check")
                    .accessibilityHint("Tap when prompted. No recording is saved.")
            }
            if compact { Spacer(minLength: 0) }
            if !compact {
                Button { studio.panel = .cameraSettings } label: {
                    Label(cameraStatus, systemImage: "video")
                        .font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                        .frame(minHeight: 30)
                }.buttonStyle(PressStyle()).fixedSize()
                    .disabled(studio.lockSettings)
                    .help("Analyzed frames and average frame age. Open Camera for details.")
                    .accessibilityLabel("Camera delivery, " + cameraStatus)
            }
            Button {
                studio.preferences.mirrored.toggle()
            } label: {
                Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                    .frame(width: compact ? 44 : 36, height: compact ? 40 : 30)
                    .foregroundStyle(studio.preferences.mirrored ? Color.ember : .white.opacity(0.8))
            }.buttonStyle(PressStyle()).help("Mirror preview").accessibilityLabel("Mirror preview")
            Button {
                studio.preferences.overlays.toggle()
            } label: {
                Image(systemName: studio.preferences.overlays ? "eye" : "eye.slash")
                    .frame(width: compact ? 44 : 36, height: compact ? 40 : 30)
            }.buttonStyle(PressStyle()).help("Show or hide outlines").accessibilityLabel("Show or hide outlines")
        }.font(.system(size: 16, weight: .medium)).padding(.horizontal, 8)
    }

    private var alert: Binding<Bool> {
        Binding(get: { studio.message != nil }, set: { if !$0 { studio.message = nil } })
    }
    private var header: some View {
        HStack(spacing: compact ? 8 : 13) {
            HStack(spacing: compact ? 9 : 11) {
                Image(systemName: "waveform")
                    .font(.system(size: compact ? 19 : 21, weight: .bold))
                    .foregroundStyle(.black.opacity(0.86))
                    .frame(width: compact ? 32 : 36, height: compact ? 32 : 36)
                    .background(Color.ember.gradient, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text("Couch Drums")
                    .font(.system(size: compact ? 21 : 23, weight: .bold, design: .rounded))
                    .tracking(-0.55).lineLimit(1).minimumScaleFactor(0.8)
            }
            if compact {
                Spacer(minLength: 0)
            } else {
                Divider().frame(height: 21).padding(.horizontal, 3)
                setupButton()
                Spacer(minLength: 0)
                sounds.disabled(studio.lockSettings)
            }
            if studio.sensor {
                Image(systemName: "iphone.radiowaves.left.and.right")
                    .foregroundStyle(studio.linkStatus == "Paired" ? Color.mint : Color.ember).help(
                        studio.linkStatus
                    ).accessibilityLabel(studio.linkStatus)
            }
            Button {
                studio.panel = .sound
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 16, weight: .medium))
                    if !compact { Text("Sounds").font(.system(size: 14, weight: .medium)) }
                }
                .padding(.horizontal, compact ? 0 : 13).frame(minWidth: 44, minHeight: compact ? 44 : 38)
                .background(Color.shell, in: Capsule())
            }.buttonStyle(PressStyle()).disabled(studio.lockMix).accessibilityLabel("Sounds").help("Change kits, drums, volume and pitch")
            Button {
                studio.panel = .settings
            } label: {
                Image(systemName: "gearshape").font(.system(size: 18, weight: .medium))
                    .frame(width: compact ? 44 : 38, height: compact ? 44 : 38)
                    .background(Color.shell, in: Circle())
            }.buttonStyle(PressStyle()).disabled(studio.lockSettings).accessibilityLabel("Audio, camera and sensor settings").help(
                "Studio settings")
        }
    }

    private func setupButton(hideIcon: Bool = false) -> some View {
        Button {
            studio.panel = .setup
        } label: {
            HStack(spacing: compact ? 5 : 8) {
                if !hideIcon {
                    Image(systemName: studio.setup.name == "Couch" ? "sofa" : "square.stack.3d.up")
                        .font(.system(size: compact ? 15 : 17, weight: .medium))
                }
                Text(studio.setup.name).font(.system(size: compact ? 14 : 15, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.76)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(
                    .secondary)
            }
            .frame(maxWidth: compact ? 110 : 150, minHeight: 44, alignment: .leading).fixedSize(
                horizontal: false, vertical: true
            )
            .contentShape(Rectangle())
        }.buttonStyle(PressStyle()).disabled(studio.lockMix).help("Switch or manage setups")
    }

    @ViewBuilder private var sounds: some View {
        let names = studio.setup.sounds.map(\.name)
        if names.count <= 3 || (names.count == 4 && names.allSatisfy({ $0.count <= 10 })) {
            // Every name gets the same size, so none looks less important than the rest.
            if compact {
                ViewThatFits(in: .horizontal) {
                    ForEach([13, 12, 11, 10], id: \.self) { soundPicker(names, size: $0) }
                }
            } else {
                soundPicker(names, size: 14)
            }
        } else {
            Menu {
                Picker("Kit", selection: $studio.setup.activeSound) {
                    ForEach(studio.setup.sounds.indices, id: \.self) { i in
                        Text(studio.setup.sounds[i].name).tag(i)
                    }
                }
            } label: {
                Label(studio.setup.sound.name, systemImage: "music.note.list").lineLimit(1)
            }.menuStyle(.button)
        }
    }

    private func soundPicker(_ names: [String], size: CGFloat) -> some View {
        HStack(spacing: 2) {
            ForEach(names.indices, id: \.self) { i in
                let active = studio.setup.activeSound == i
                let name = names[i]
                Button {
                    studio.setup.activeSound = i
                } label: {
                    Text(name)
                        .font(.system(size: size, weight: active ? .semibold : .medium))
                        .lineLimit(1).minimumScaleFactor(0.72)
                        .padding(.horizontal, compact ? 2 : 8)
                        .frame(minWidth: compact ? 44 : 52, maxWidth: .infinity, minHeight: compact ? 44 : 32)
                        .foregroundStyle(active ? .white : .white.opacity(0.64))
                        .background {
                            if active {
                                Capsule().fill(Color.white.opacity(0.15).gradient)
                                    .overlay(Capsule().strokeBorder(.white.opacity(0.1)))
                                    .shadow(color: .black.opacity(0.24), radius: 3, y: 2)
                            }
                        }
                        .contentShape(Capsule())
                }.buttonStyle(PressStyle()).accessibilityAddTraits(active ? .isSelected : []).help(name)
                    .layoutPriority(compact && name.count > 7 ? 1 : 0)
            }
        }
        .padding(3).frame(maxWidth: compact ? .infinity : names.count == 4 ? 370 : 316)
        .background(.black.opacity(0.4), in: Capsule()).overlay(Capsule().strokeBorder(.white.opacity(0.08)))
        .accessibilityElement(children: .contain).accessibilityLabel("Kit")
    }

    private func performanceMeter(narrow: Bool) -> some View {
        HStack(spacing: narrow ? 6 : compact ? 10 : 16) {
            if let hit = studio.history.last {
                HStack(spacing: 8) {
                    Circle().fill(hit.instrument.tint).frame(width: 7, height: 7)
                    Text(hit.name).font(.system(size: compact ? 13 : 14, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Text("\(hit.velocity)").font(
                        .system(size: compact ? 14 : 16, weight: .bold, design: .rounded)
                    )
                    .monospacedDigit().foregroundStyle(hit.instrument.tint).fixedSize()
                }.layoutPriority(1).accessibilityElement(children: .ignore).accessibilityLabel(
                    "\(hit.name), velocity \(hit.velocity)")
            } else {
                Label(
                    studio.live ? (studio.videoReady ? "Listening" : "Connecting…") : "Tap a pad",
                    systemImage: studio.live ? "waveform" : "hand.tap"
                )
                .font(.system(size: compact ? 13 : 14, weight: .medium)).foregroundStyle(.secondary)
            }
            Canvas { ctx, size in
                let count = compact ? 20 : 32
                let stride = size.width / CGFloat(count)
                let width = min(7, stride * 0.55)
                for i in 0..<count {
                    let index = studio.history.count - count + i
                    let hit = index >= 0 ? studio.history[index] : nil
                    let height = max(3, size.height * pow(Double(hit?.velocity ?? 0) / 127, 2))
                    let bar = CGRect(
                        x: (Double(i) + 0.5) * stride - width / 2, y: (size.height - height) / 2, width: width,
                        height: height)
                    let color = hit?.instrument.tint ?? .white.opacity(0.16)
                    ctx.fill(
                        Path(roundedRect: bar, cornerRadius: min(3, width / 2)),
                        with: .color(color.opacity(0.58 + Double(i) * 0.42 / Double(count))))
                }
            }.frame(minWidth: narrow ? 12 : 28, idealWidth: 120, maxWidth: .infinity).frame(height: 30).accessibilityHidden(
                true)
            if !video && !studio.live {
                if studio.padsOnly && studio.padStatus == .idle && !studio.looping {
                    LoopButton(studio: studio, narrow: narrow)
                }
                if !studio.recordingPads { DynamicsMenu(studio: studio, narrow: narrow) }
            } else if let timing = studio.roundTrip {
                Button {
                    studio.panel = .settings
                } label: {
                    telemetry("waveform", String(format: "≈ %.1f ms", timing.total * 1000))
                }.buttonStyle(PressStyle()).disabled(studio.lockSettings).help(
                    "Estimated round trip including hardware. Open Audio for details."
                )
                .accessibilityLabel(
                    String(format: "Estimated audio round trip %.1f milliseconds", timing.total * 1000))
            } else if compact && studio.live, case .live(let fps, _, _) = studio.cameraReading {
                Button { studio.panel = .cameraSettings } label: {
                    telemetry("camera", String(format: "%.0f fps", fps)).frame(minHeight: 44)
                }.buttonStyle(PressStyle()).disabled(studio.lockSettings)
                    .accessibilityLabel(String(format: "Camera, %.0f analyzed frames per second", fps))
                    .accessibilityHint("Open Camera settings")
            } else if !compact {
                Label(
                    studio.setup.trigger.rawValue, systemImage: studio.setup.trigger == .camera ? "video" : "mic"
                )
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            }
        }.frame(height: 38).padding(.horizontal, compact ? 4 : 10)
    }

    private func telemetry(_ icon: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(Color.mint)
            Text(value).monospacedDigit()
        }.font(.system(size: 12, weight: .semibold)).fixedSize()
            .padding(.horizontal, 10).frame(height: 26).background(.white.opacity(0.07), in: Capsule())
    }

    private var editBar: some View {
        HStack {
            if studio.drawing {
                Button("Undo", systemImage: "arrow.uturn.backward") { _ = studio.vertices.popLast() }
                    .disabled(studio.vertices.isEmpty)
                Spacer()
                Button("Cancel") {
                    studio.vertices = []
                    studio.drawing = false
                }
                Button("Close shape") { studio.finishPolygon() }.disabled(studio.vertices.count < 3)
            } else if studio.movingAll {
                Label("Drag to move all", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                    .font(compact ? .subheadline : .system(size: 14)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
                Button("Move one") { studio.movingAll = false }.fixedSize()
            } else {
                // On a small iPhone with large text, the icons alone.
                ViewThatFits(in: .horizontal) {
                    editTools.fixedSize()
                    editTools.labelStyle(.iconOnly)
                }
                Spacer(minLength: 8)
                Button(studio.zone.name, systemImage: "pencil") { studio.panel = .sound }.lineLimit(1)
            }
        }.font(compact ? nil : .system(size: 14)).buttonStyle(.bordered).controlSize(compact ? .regular : .large)
            .frame(minHeight: 34)
    }
    private var editTools: some View {
        HStack(spacing: 8) {
            Button("Add pad", systemImage: "plus") { studio.drawing = true }
            if studio.setup.zones.count > 1 {
                Button("Move all", systemImage: "arrow.up.and.down.and.arrow.left.and.right") { studio.movingAll = true }
            }
        }
    }
    private func transport(condensed: Bool) -> some View {
        HStack(spacing: compact ? 8 : 10) {
            liveButton(wide: false, condensed: condensed)
            Spacer(minLength: 0)
            transportActions(wide: condensed)
        }
    }
    private func liveButton(wide: Bool, condensed: Bool = false) -> some View {
        let name = studio.isCalibrating ? "Cancel" : studio.live ? "Stop" : "Go live"
        let icon = studio.live ? "stop.fill" : "video.fill"
        return Button {
            if studio.isCalibrating { studio.cancelCalibration() } else { studio.toggleLive() }
        } label: {
            Group {
                if condensed { Image(systemName: icon) }
                else { Label(name, systemImage: icon) }
            }
            .font(.system(size: 16, weight: .semibold)).foregroundStyle(.black.opacity(0.86))
            .frame(minWidth: condensed ? 60 : compact ? 104 : 150, maxWidth: wide ? .infinity : nil, minHeight: 48)
            .background(Color.ember.gradient, in: Capsule()).overlay(
                Capsule().strokeBorder(.white.opacity(0.14)))
        }.buttonStyle(PressStyle()).keyboardShortcut(.space, modifiers: []).accessibilityLabel(name)
            .disabled(studio.recordingPads || studio.looping)
    }
    @ViewBuilder private func transportActions(wide: Bool) -> some View {
        transportButton("\(studio.preferences.bpm) BPM", "metronome", studio.metronome) {
            studio.setMetronome(!studio.metronome)
        }.disabled(studio.busy)
        transportButton(
            studio.editing ? "Done" : "Outlines", studio.editing ? "checkmark" : "skew", studio.editing
        ) {
            studio.toggleEditing()
        }.disabled(studio.lockMix)
        if studio.looping {
            loopExport
        } else if studio.padsOnly || (studio.showMIDI && (studio.recordingPads || studio.retryMIDI)) {
            let active = studio.recordingPads
            let (text, hint) = switch studio.padStatus {
            case .retry: ("Retry MIDI", "Try saving the previous take again")
            case .recording: ("Finish MIDI", "Save played notes to a MIDI file")
            default: ("Record MIDI", "Pads only. No camera or microphone.")
            }
            transportButton(
                text,
                active ? "stop.circle.fill" : "record.circle", active, showText: true
            ) {
                studio.togglePadRecording()
            }.disabled(studio.busy || studio.finishingMIDI).accessibilityHint(hint)
        } else {
            transportButton("Re-anchor", "scope", false) { studio.reanchor() }.disabled(
                !studio.videoReady || studio.busy)
            transportButton(
                studio.checking ? "End check" : studio.guiding ? "Finish" : "Record",
                studio.guiding || studio.checking ? "stop.circle.fill" : "record.circle",
                studio.guiding || studio.checking, showText: !wide && studio.live
            ) {
                if studio.guiding || studio.checking { studio.finishTake() } else { choosingRecording = true }
            }.disabled(!studio.guiding && !studio.checking && !studio.canRecordLiveMIDI)
                .accessibilityHint(studio.busy ? "End this activity" : "Choose MIDI only or a camera and microphone playtest")
                .confirmationDialog("What would you like to save?", isPresented: $choosingRecording,
                                    titleVisibility: .visible) {
                    Button("Record MIDI only") { studio.togglePadRecording() }
                        .disabled(!studio.canRecordLiveMIDI)
                    if studio.canRecord {
                        Button("Record camera and mic") { studio.beginTake() }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(studio.canRecord
                         ? "MIDI saves the notes you play. A playtest saves camera and mic recordings of prompted taps and free play."
                         : "MIDI saves the notes you play. No audio or video is saved.")
                }
        }
    }
    @ViewBuilder private var loopExport: some View {
        switch studio.padStatus {
        case .saved(_, let url):
            if compact {
                ShareLink(item: url) {
                    transportLabel("Share MIDI", "square.and.arrow.up", false, showText: true)
                }.buttonStyle(PressStyle()).accessibilityLabel("Share loop MIDI file")
            } else {
                #if os(macOS)
                transportButton("Show MIDI", "folder", false, showText: true) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }.accessibilityHint("Show the saved loop in Finder")
                #endif
            }
        case .retry:
            transportButton("Retry MIDI", "arrow.clockwise", false, showText: true) {
                studio.saveLoop()
            }.disabled(!studio.canSaveLoop)
        case .idle, .recording:
            transportButton("Save MIDI", "square.and.arrow.down", false, showText: true) {
                studio.saveLoop()
            }
            .disabled(!studio.canSaveLoop)
            .accessibilityHint("Save the repeating bar after the first four beats. Playback will continue.")
        }
    }

    private func transportLabel(_ text: String, _ icon: String, _ active: Bool, showText: Bool) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 18, weight: .medium))
            if !compact || showText {
                Text(compact && studio.checking ? "End" : text)
                    .font(.system(size: 14, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75)
            }
        }.foregroundStyle(active ? Color.ember : Color.primary)
            .padding(.horizontal, compact ? (showText ? 9 : 0) : 17)
            .frame(minWidth: compact ? 44 : 48, minHeight: 48)
            .background(Color.shell, in: Capsule())
    }

    private func transportButton(
        _ text: String, _ icon: String, _ active: Bool, showText: Bool = false,
        _ action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            transportLabel(text, icon, active, showText: showText)
        }.buttonStyle(PressStyle()).accessibilityLabel(text).help(text)
    }
}
