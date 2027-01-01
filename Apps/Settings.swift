import AVFoundation
import CouchDrumsCore
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import VisionKit
#else
import CoreImage.CIFilterBuiltins
#endif

private struct SetupDocument: FileDocument {
    static let readableContentTypes = [UTType.json]
    var data: Data
    init(_ setup: Setup) throws { data = try setup.json() }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct SettingsSheet: View {
    @ObservedObject var studio: Studio
    var panel: Studio.Panel
    @Environment(\.dismiss) var dismiss
    @State private var importing = false
    @State private var exporting = false
    @State private var document: SetupDocument?
    @State private var copyName = ""
    @State private var confirmDelete = false
    private var title: String {
        switch panel {
        case .setup: return "Setups"
        case .sound: return "Sound & feel"
        case .settings, .cameraSettings, .welcome, .checkResults: return "Studio settings"
        }
    }
    private var channel: Binding<Mix> {
        Binding(
            get: { studio.setup.sound.mix(for: studio.zone) },
            set: { value in
                let index = studio.setup.activeSound
                let id = studio.zone.id
                studio.setup.sounds[index].channels[id] = value
            })
    }
    var dampingPercent: Binding<Float> {
        Binding(
            get: { ((channel.wrappedValue.damping ?? 0) * 100).rounded() },
            set: { channel.wrappedValue.damping = $0 > 0 ? $0 / 100 : nil })
    }
    var dampingLabel: String {
        let percent = Int(dampingPercent.wrappedValue)
        return percent == 0 ? "Off" : "\(percent)%"
    }
    private var current: Binding<Zone> {
        Binding(get: { studio.zone }, set: { value in studio.setup.zones[studio.selected] = value })
    }
    private var sound: Binding<SoundSetting> {
        Binding(
            get: { studio.setup.sound }, set: { value in studio.setup.sounds[studio.setup.activeSound] = value })
    }
    var body: some View {
        NavigationStack {
            Form {
                switch panel {
                case .setup: setups
                case .sound: mix
                case .settings, .cameraSettings, .welcome, .checkResults: EmptyView()
                }
            }.formStyle(.grouped)
                .navigationTitle(title)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        #if os(macOS)
        .frame(width: 510, height: 580)
        #endif
        .fileImporter(isPresented: $importing, allowedContentTypes: panel == .sound ? [.audio] : [.json]) {
            result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                if panel == .sound {
                    try studio.importSample(data)
                } else {
                    var imported = try Setup.read(data)
                    imported.id = UUID()
                    // A different microphone and surface need fresh local examples.
                    imported.useSurfaceAudio = nil
                    for i in imported.zones.indices {
                        imported.zones[i].forgetGuide()
                    }
                    studio.choose(imported)
                }
            } catch { studio.message = error.localizedDescription }
        }
        .fileExporter(
            isPresented: $exporting, document: document, contentType: .json, defaultFilename: studio.setup.name
        ) { result in
            if case .failure(let error) = result { studio.message = error.localizedDescription }
        }
        .confirmationDialog("Remove this zone from every sound setting?", isPresented: $confirmDelete) {
            Button("Remove zone", role: .destructive) { studio.deleteZone() }
        }
    }
    @ViewBuilder private var setups: some View {
        Section("On this device") {
            ForEach(studio.library) { setup in
                Button {
                    studio.choose(setup)
                    dismiss()
                } label: {
                    HStack {
                        Image(systemName: studio.setup.id == setup.id ? "checkmark.circle.fill" : "circle")
                        Text(setup.name).foregroundStyle(.primary)
                        Spacer()
                        Text("\(setup.zones.count) zones").foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain)
            }
        }
        Section("Saved automatically") {
            TextField(
                "Setup name",
                text: Binding(
                    get: { studio.setup.name }, set: { studio.setup.name = $0.isEmpty ? "Untitled" : $0 }))
            HStack {
                TextField("New setup name", text: $copyName)
                Button("Save copy") {
                    var copy = studio.setup
                    copy.name = copyName
                    copy.id = UUID()
                    studio.choose(copy)
                    copyName = ""
                }.disabled(copyName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Menu("New from template") {
                Button("Starter · 5 zones") { studio.choose(.starter) }
                Button("Couch · 9 zones") { studio.choose(.couch) }
                Button("Tabletop") { studio.choose(.desk) }
                Button("Table pair · 2 zones") { studio.choose(.tablePair) }
            }
        }
        Section {
            Button("Import setup", systemImage: "square.and.arrow.down") { importing = true }
            Button("Export JSON", systemImage: "square.and.arrow.up") {
                do {
                    document = try SetupDocument(studio.setup)
                    exporting = true
                } catch { studio.message = error.localizedDescription }
            }
        }
    }
    @ViewBuilder private var mix: some View {
        Section("Sound setting") {
            Picker("Setting", selection: $studio.setup.activeSound) {
                ForEach(studio.setup.sounds.indices, id: \.self) { i in Text(studio.setup.sounds[i].name).tag(i) }
            }
            TextField("Name", text: sound.name)
            Picker("Kit", selection: sound.kit) {
                ForEach(Kit.allCases, id: \.self) { kit in Text(kit.rawValue).tag(kit) }
            }.pickerStyle(.segmented)
            if studio.setup.sound.kit == .felt {
                Text("Damped drums and short cymbals. Play softly for a brushed attack.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button("Duplicate setting", systemImage: "plus.square.on.square") {
                var copy = studio.setup.sound
                copy.id = UUID()
                copy.name += " copy"
                studio.setup.sounds.append(copy)
                studio.setup.activeSound = studio.setup.sounds.count - 1
            }
        }
        Section("Pad") {
            Picker("Zone", selection: $studio.selected) {
                ForEach(studio.setup.zones.indices, id: \.self) { i in Text(studio.setup.zones[i].name).tag(i) }
            }
            TextField("Zone name", text: current.name)
            Picker("Drum", selection: channel.instrument) {
                ForEach(Instrument.allCases, id: \.self) { i in Text(i.title).tag(i) }
            }.disabled(channel.wrappedValue.sample != nil)
            HStack {
                Button(
                    channel.wrappedValue.sample == nil ? "Import sample" : "Replace sample",
                    systemImage: "waveform"
                ) { importing = true }
                if channel.wrappedValue.sample != nil {
                    Spacer()
                    Button("Use kit") { channel.wrappedValue.sample = nil }
                }
            }
            adjust("Level", channel.level, 0...1.5)
            adjust("Pan", channel.pan, -1...1)
            adjust("Pitch", channel.tuning, -12...12, unit: " st")
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Damping").frame(minWidth: 68, alignment: .leading)
                    Slider(value: dampingPercent, in: 0...100, step: 1)
                        .accessibilityLabel("Damping").accessibilityValue(dampingLabel)
                        .accessibilityHint("Higher values shorten the ring after each hit.")
                    Text(dampingLabel).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(minWidth: 52, alignment: .trailing).accessibilityHidden(true)
                }
                Text("Turn up damping to shorten this pad’s ring. The attack stays the same.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button("Audition", systemImage: "speaker.wave.2.fill") { studio.tap(studio.selected) }
        }
        Section("Velocity") {
            Toggle("Camera only for this zone", isOn: current.cameraOnly)
            adjust("Soft", current.calibration.soft, 0...min(0.15, studio.zone.calibration.hard - 0.001))
            adjust("Hard", current.calibration.hard, (studio.zone.calibration.soft + 0.001)...1)
            adjust("Curve", current.calibration.curve, 0.1...4)
            Button("Calibrate with four taps", systemImage: "hand.tap") { studio.calibratePad() }
                .disabled(!studio.canRecord)
        }.disabled(studio.guiding)
        if studio.editing {
            Button("Delete zone", role: .destructive) { confirmDelete = true }.disabled(
                studio.setup.zones.count <= 1)
        }
    }
    private func adjust(_ title: String, _ value: Binding<Float>, _ range: ClosedRange<Float>, unit: String = "")
        -> some View
    {
        HStack {
            Text(title).frame(width: 68, alignment: .leading)
            Slider(value: value, in: range).accessibilityLabel(title)
            Text(String(format: unit.isEmpty ? "%.3f" : "%.1f", value.wrappedValue) + unit)
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(
                    minWidth: 52, alignment: .trailing)
        }
    }
}

struct StudioSettings: View {
    @ObservedObject var studio: Studio
    let compact: Bool
    private let height: CGFloat
    @State private var page: Page
    @State private var taps = TapTempo()
    @State private var firstPad: String?
    @State private var secondPad: String?
    @State private var confirmPairRecording = false
    @State private var copied = false
    @State private var scanning = false
    @State private var resumeLive = false
    @State private var scannerFailed = false
    @State private var scannedKey: String?
    /// Pages whose Advanced controls are showing.
    @State private var advanced: Set<Page>
    init(studio: Studio, compact: Bool, initialPage: Page = .audio, showAdvanced: Bool = false, height: CGFloat = 708) {
        self.studio = studio
        self.height = height
        self.compact = compact
        _page = State(initialValue: initialPage)
        // A lag that is set, or that this camera needs, should not be hidden.
        let needsLag = !studio.cameraTimed || studio.setup.lag > 0
        _advanced = State(initialValue: showAdvanced ? Set(Page.allCases) : needsLag ? [.camera] : [])
    }
    @State private var reset = false
    enum Page: String, CaseIterable {
        case audio = "Audio"
        case camera = "Camera"
        case playing = "Playing"
        case practice = "Practice"
        case connect = "Connect"
        var icon: String {
            switch self {
            case .audio: return "speaker.wave.2"
            case .camera: return "video"
            case .playing: return "hand.tap"
            case .practice: return "metronome"
            case .connect: return "cable.connector"
            }
        }
    }
    // iPhone labels follow the system text size, like the captions under them.
    private var labelFont: Font { compact ? .subheadline : .system(size: 14) }
    private var smallFont: Font { compact ? .footnote : .system(size: 13) }
    private var dim: Color { .white.opacity(0.62) }
    private var rule: some View { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Settings").font(.system(size: compact ? 24 : 21, weight: .bold, design: .rounded))
                Spacer()
                Button {
                    studio.panel = nil
                } label: {
                    Text("Done").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.ember).padding(.horizontal, 16).frame(height: 38)
                        .background(Color.ember.opacity(0.11), in: Capsule())
                }.buttonStyle(PressStyle()).keyboardShortcut(.defaultAction)
            }.padding(.horizontal, compact ? 18 : 24).padding(.vertical, compact ? 12 : 11)
            if compact {
                HStack(spacing: 2) { navigation }.padding(.horizontal, 10).padding(.bottom, 14)
            }
            rule
            HStack(spacing: 0) {
                if !compact {
                    VStack(spacing: 5) {
                        navigation
                        Spacer()
                        footer
                    }.padding(14).frame(width: 194).background(.white.opacity(0.025))
                    Rectangle().fill(.white.opacity(0.08)).frame(width: 1)
                }
                VStack(spacing: 0) {
                    if studio.preview {
                        GeometryReader { proxy in
                            content.fixedSize(horizontal: false, vertical: true)
                                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                                .clipped()
                        }
                    } else {
                        ScrollView { content }.scrollIndicators(.hidden).id(page)
                    }
                }
            }
        }.background(Color.console.ignoresSafeArea())
            .frame(width: compact ? nil : 770, height: compact ? nil : height)
            .onAppear { studio.refreshDevices() }
            #if os(iOS)
        .sheet(
            isPresented: $scanning,
            onDismiss: {
                if let key = scannedKey {
                    studio.pairingCode = key
                    scannedKey = nil
                    studio.pair()
                } else if resumeLive && !studio.live {
                    studio.toggleLive()
                }
                resumeLive = false
            }
        ) {
            NavigationStack {
                PairingScanner { key in
                    scannedKey = key
                    scannerFailed = key == nil
                    scanning = false
                }
                .navigationTitle("Scan Mac QR code").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { scanning = false } }
                }
            }
        }
            #endif
            .confirmationDialog(
                "Reset devices, detection and calibration? Your zones, kits and samples stay saved.",
                isPresented: $reset, titleVisibility: .visible
            ) {
                Button("Reset to Defaults", role: .destructive) { studio.resetPreferences() }
            }
    }
    @ViewBuilder private var navigation: some View {
        ForEach(Page.allCases, id: \.self) { tab in
            let active = page == tab
            Button {
                page = tab
            } label: {
                let layout = compact ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 11))
                layout {
                    Image(systemName: tab.icon).font(.system(size: compact ? 18 : 16, weight: .medium)).frame(
                        width: 22, height: 19)
                    Text(tab.rawValue).font(
                        .system(size: compact ? 11 : 14, weight: active ? .semibold : .medium)
                    )
                    .lineLimit(1).minimumScaleFactor(0.8)
                    if !compact { Spacer() }
                }.foregroundStyle(active ? Color.ember : dim)
                    .padding(.horizontal, compact ? 2 : 12)
                    .frame(maxWidth: .infinity, minHeight: compact ? 57 : 42)
                    .background(
                        active ? Color.ember.opacity(0.13) : Color.clear, in: RoundedRectangle(cornerRadius: 12)
                    )
                    .contentShape(Rectangle())
            }.buttonStyle(PressStyle()).accessibilityAddTraits(active ? .isSelected : [])
        }
    }
    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            action("Quick start", "questionmark.circle") { studio.panel = .welcome }.disabled(studio.editing)
            action("Reset to Defaults", "arrow.counterclockwise") { reset = true }
        }.foregroundStyle(dim).disabled(studio.busy)
    }
    private var content: some View {
        VStack(alignment: .leading, spacing: compact ? 18 : 13) {
            if !compact { Text(page.rawValue).font(.system(size: 25, weight: .bold, design: .rounded)) }
            switch page {
            case .audio: audio
            case .camera: camera
            case .playing: playing
            case .practice:
                #if RENDER_SNAPSHOTS
                if studio.previewPairOptions { pairCheck } else { practice }
                #else
                practice
                #endif
            case .connect: connect
            }
            if compact && page == .connect { footer }
        }.font(labelFont).padding(.horizontal, compact ? 16 : 23).padding(
            .vertical, compact ? 16 : 14
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func group<V: View>(_ name: String, @ViewBuilder rows: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name.uppercased()).tracking(1.1).font((compact ? Font.caption2 : .system(size: 11)).weight(.semibold)).foregroundStyle(dim)
                .padding(.leading, 4)
            VStack(spacing: 0) { rows() }.padding(.horizontal, 15).padding(.vertical, 4)
                .background(
                    Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.06)))
        }
    }
    /// Rows that need the mic start with a way to turn it on.
    private var stopped: Bool { !studio.live && !studio.sensor }
    /// Controls most players never need, closed until asked for.
    @ViewBuilder private func advancedGroup<V: View>(@ViewBuilder rows: () -> V) -> some View {
        let open = advanced.contains(page)
        VStack(spacing: 0) {
            Button {
                if open { advanced.remove(page) } else { advanced.insert(page) }
            } label: {
                HStack {
                    Text("Advanced").fontWeight(.medium)
                    Spacer()
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 12, weight: .semibold))
                }.foregroundStyle(dim).frame(minHeight: compact ? 46 : 41).contentShape(Rectangle())
            }.buttonStyle(PressStyle()).accessibilityValue(open ? "Expanded" : "Collapsed")
            if open {
                rule
                rows().disabled(studio.busy)
            }
        }.padding(.horizontal, 15).padding(.vertical, 4)
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.1)))
    }
    private func note(_ text: String) -> some View {
        Text(text).font(compact ? .caption : .system(size: 12)).foregroundStyle(dim)
            .fixedSize(horizontal: false, vertical: true)
    }
    /// A note inside a group, under the row it explains.
    private func rowNote(_ text: String) -> some View {
        note(text).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 9)
    }
    private func goLive(_ title: String = "Go live") -> some View {
        action(title, "video.fill") {
            studio.panel = nil
            studio.toggleLive()
        }.foregroundStyle(Color.ember)
    }
    private func action(_ title: String, _ symbol: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 9) {
                Image(systemName: symbol).frame(width: 20)
                Text(title).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }.font((compact ? labelFont : .system(size: 13)).weight(.medium)).padding(.vertical, 6)
                .frame(minHeight: compact ? 46 : 40)
                .contentShape(Rectangle())
        }.buttonStyle(PressStyle())
    }
    private func toggle(_ title: String, _ binding: Binding<Bool>) -> some View {
        Toggle(title, isOn: binding).toggleStyle(StudioSwitch()).frame(minHeight: compact ? 46 : 41)
    }
    private func slider(
        _ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ reading: String, short: String? = nil
    ) -> some View {
        HStack(spacing: 12) {
            Text(title).lineLimit(2).padding(.vertical, 5).layoutPriority(1)
            LevelControl(value: value, range: range).frame(minWidth: 40).frame(height: 42).accessibilityLabel(
                title
            ).accessibilityValue(reading)
            // The unit won't fit beside the tempo buttons on the smallest iPhone.
            Text(compact ? short ?? reading : reading).monospacedDigit().foregroundStyle(dim)
                .font(smallFont.weight(.medium)).lineLimit(1).accessibilityHidden(true).layoutPriority(1)
        }.frame(minHeight: compact ? 46 : 41)
    }
    private func float(_ binding: Binding<Float>) -> Binding<Double> {
        Binding(get: { Double(binding.wrappedValue) }, set: { binding.wrappedValue = Float($0) })
    }
    private func ms(_ time: Double?) -> String {
        time.map { String(format: "%.1f ms", $0 * 1000) } ?? "—"
    }
    private func percent(_ f: Float) -> String { "\(Int((f*100).rounded()))%" }
    private func menu<Items: View>(
        _ label: String, _ value: String, _ icon: String, @ViewBuilder items: () -> Items
    ) -> some View {
        let row = HStack(spacing: 9) {
            Image(systemName: icon).foregroundStyle(dim).frame(width: 20)
            Text(label)
            Spacer(minLength: 10)
            Text(value).foregroundStyle(dim).lineLimit(1).truncationMode(.middle)
            Image(systemName: "chevron.up.chevron.down").foregroundStyle(Color.ember).font(
                .system(size: 11, weight: .semibold))
        }.frame(minHeight: compact ? 46 : 41).contentShape(Rectangle())
        return Group {
            if studio.preview {
                row
            } else {
                Menu(content: items, label: { row }).menuStyle(.button).buttonStyle(.plain)
            }
        }
    }
    private func choice<T: Hashable>(_ options: [T], _ binding: Binding<T>, label: @escaping (T) -> String)
        -> some View
    {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let selected = option == binding.wrappedValue
                Button {
                    binding.wrappedValue = option
                } label: {
                    Text(label(option)).foregroundStyle(selected ? .white : dim)
                        .font(smallFont.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: compact ? 44 : 33)
                        .background(
                            selected ? Color.white.opacity(0.16) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 9)
                        )
                        .contentShape(Rectangle())
                }.buttonStyle(PressStyle()).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(3).background(.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 12))
    }
    private func stat(_ name: String, _ time: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(dim)
            Text(ms(time)).font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var timing: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Estimated delay").font(.system(size: 13, weight: .medium)).foregroundStyle(dim)
                    if let trip = studio.roundTrip {
                        Text("≈ " + ms(trip.total)).font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    } else {
                        Text(
                            studio.preview
                                ? "Device required"
                                : studio.live && !studio.cameraFallback && studio.setup.trigger == .fused
                                    ? (studio.sessionInput == nil ? "Not available" : "Play a hit")
                                    : "Go live to measure"
                        ).font(.system(size: 20, weight: .bold, design: .rounded))
                    }
                }
                Spacer()
                Button {
                    studio.testLatency()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "stopwatch")
                        Text(studio.testingLatency ? "Testing…" : "Test")
                    }.font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.mint)
                        .padding(.horizontal, 14).frame(height: 36).background(
                            Color.mint.opacity(0.12), in: Capsule())
                }.buttonStyle(PressStyle()).disabled(!studio.canRecord).help("Measure with two audible clicks")
            }
            if let trip = studio.roundTrip, trip.total > 0 {
                GeometryReader { proxy in
                    let w = max(0, proxy.size.width - 6)
                    HStack(spacing: 3) {
                        Capsule().fill(Color.mint).frame(width: w * trip.input / trip.total)
                        Capsule().fill(Color.ember).frame(width: w * trip.scheduling / trip.total)
                        Capsule().fill(Color(red: 0.62, green: 0.67, blue: 1)).frame(
                            width: w * trip.output / trip.total)
                    }
                }.frame(height: 5)
            }
            if studio.roundTrip != nil {
                HStack(spacing: 6) {
                    stat("Mic", studio.sessionInput)
                    stat("App", studio.latency)
                    stat("Speaker", studio.sessionOutput)
                }
            }
        }.padding(compact ? 17 : 14)
            .background(
                LinearGradient(
                    colors: [Color.mint.opacity(0.12), Color.white.opacity(0.045)], startPoint: .topLeading,
                    endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 18)
            )
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.09)))
    }
    @ViewBuilder private var audio: some View {
        timing
        group("Sound") {
            #if os(macOS)
            if !compact {
                menu("Input", studio.inputName, "mic") {
                    Button("System default") { studio.preferences.inputUID = "" }
                    ForEach(studio.inputs) { dev in Button(dev.title) { studio.preferences.inputUID = dev.id } }
                }
                rule
                menu("Output", studio.outputName, "speaker.wave.2") {
                    Button("System default") { studio.preferences.outputUID = "" }
                    ForEach(studio.outputs) { dev in Button(dev.title) { studio.preferences.outputUID = dev.id } }
                }
                rule
            }
            #endif
            slider("Volume", float($studio.preferences.master), 0...1, percent(studio.preferences.master))
        }.disabled(studio.busy)
        group("Speaker") {
            toggle("Ignore the app’s own sound", $studio.setup.bleedRejection)
            if studio.setup.bleedRejection {
                rule
                if stopped {
                    goLive("Go live to check the speaker")
                } else {
                    HStack {
                        action(studio.testingEcho ? "Listening…" : "Check the speaker", "speaker.wave.2") {
                            studio.testEcho()
                        }
                        .foregroundStyle(Color.ember).disabled(!studio.canRecord)
                        if studio.speakerChecked {
                            Label("Checked", systemImage: "checkmark").foregroundStyle(Color.mint).fixedSize()
                        }
                    }
                }
                rowNote("Plays a few clicks. Repeat if you move the speaker or change the volume.")
            }
        }.disabled(studio.busy)
        advancedGroup {
            HStack(spacing: 12) {
                Text("Buffer").lineLimit(1)
                Spacer(minLength: 0)
                choice(StudioPreferences.buffers, $studio.preferences.buffer, label: { String($0) })
                    .frame(maxWidth: compact ? 211 : 248).accessibilityLabel("Buffer size in frames")
            }.padding(.vertical, 7)
            rowNote("Smaller is faster. Go larger if the sound crackles.")
            if studio.setup.bleedRejection {
                rule
                slider("Speaker level", float($studio.setup.bleedGain), 0...2, percent(studio.setup.bleedGain))
                rule
                slider("Speaker delay", $studio.setup.bleedDelay, 0...0.25, ms(studio.setup.bleedDelay))
                rowNote("The speaker check sets both.")
            }
            if studio.live && !studio.preview {
                rule
                VStack(spacing: 8) {
                    Text(studio.quanta).frame(maxWidth: .infinity, alignment: .leading)
                    #if os(iOS)
                    LabeledContent("Input", value: studio.inputName)
                    LabeledContent("Output", value: studio.outputName)
                    #else
                    if let route = studio.hardware {
                        LabeledContent("Safety margin, counted under App", value: ms(route.safety))
                    }
                    #endif
                    if let t = studio.acousticPeak { LabeledContent("Measured speaker delay", value: ms(t)) }
                }.padding(.vertical, 10)
            }
        }
    }
    private func cameraStat(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption).foregroundStyle(dim).lineLimit(1).minimumScaleFactor(0.7)
            Text(value).font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
    }

    private var cameraDelivery: some View {
        // A short state takes the label's place, so the card keeps its height.
        var label = studio.cameraLabel.isEmpty ? "Connecting…" : studio.cameraLabel
        var untimed = false
        let stats: (rate: String, age: String, gap: String)
        switch studio.cameraReading {
        case .measuring:
            stats = ("—", "—", "—")
            label = "Measuring the first frames…"
        case .waiting:
            stats = ("—", "—", "—")
            label = "Waiting for a new frame…"
        case .live(let fps, let age, let gap):
            stats = (
                String(format: "%.1f fps", fps),
                age.map { String(format: "%.0f ms", $0 * 1000) } ?? "—",
                String(format: "%.0f ms", gap * 1000)
            )
            untimed = age == nil
        }
        return group("Live camera") {
            VStack(alignment: .leading, spacing: 10) {
                Text(label)
                    .font(.subheadline).foregroundStyle(dim)
                HStack(spacing: 6) {
                    cameraStat("Frame rate", stats.rate)
                    cameraStat("Delay", stats.age)
                    cameraStat("Longest gap", stats.gap)
                }
                if untimed { note("This camera doesn’t say when a frame was taken, so its delay is unknown.") }
            }.padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var camera: some View {
        if studio.live { cameraDelivery }
        group("View") {
            let id = studio.preferences.cameraID
            let model = studio.availableDevices.first { $0.uniqueID == id }?.localizedName
            menu("Camera", id.isEmpty ? "Automatic" : model ?? "Unavailable", "video") {
                Button("Automatic") { studio.preferences.cameraID = "" }
                ForEach(studio.availableDevices, id: \.uniqueID) { dev in
                    Button(dev.localizedName) { studio.preferences.cameraID = dev.uniqueID }
                }
            }
            rule
            toggle("Mirror", $studio.preferences.mirrored)
            rule
            toggle("Show zones", $studio.preferences.overlays)
            rule
            toggle("Follow camera shifts", $studio.setup.anchor)
        }.disabled(studio.busy)
        if !studio.live { goLive() }
        advancedGroup {
            slider(
                "Camera lag", $studio.setup.lag, 0...0.5, studio.setup.lag == 0 ? "Auto" : ms(studio.setup.lag))
            if !studio.cameraTimed {
                action("Set lag with three claps", "hands.clap") { studio.calibrate() }.disabled(!studio.canRecord)
                rowNote("This camera doesn’t say when a frame was taken. Clap over a zone three times, one second apart.")
            } else if studio.setup.lag > 0 {
                action("Use automatic lag", "arrow.uturn.backward") { studio.setup.lag = 0 }
            }
            rule
            action("Re-anchor zones", "scope") { studio.reanchor() }.disabled(!studio.videoReady)
            rowNote("Keeps the zones where they are now and follows shifts from here.")
        }
    }
    private var chordDetail: String {
        let zone = studio.zone
        if zone.cameraOnly { return "Camera-only zones play independently." }
        guard zone.visual?.isScene == true else { return "Learn motion for \(zone.name) to check its pairs." }
        let partners = studio.setup.chordPartners(for: studio.selected)
        guard !partners.isEmpty else {
            return "No distinct partner for \(zone.name). Separate the outlines or repeat the guide."
        }
        return "\(zone.name) can pair with \(partners.formatted())."
    }
    private func chordHelp(fused: Bool, learned: Int) -> String {
        guard fused else {
            return "Ensemble needs Mic + camera."
        }
        guard studio.setup.ensemble == true else {
            return "Plays up to three pads hit together."
        }
        guard learned >= 2 else {
            return "Learn at least two zones to use Ensemble."
        }
        return "Try Strict if one tap plays two sounds, or Open if it misses light taps."
    }
    @ViewBuilder private var chords: some View {
        let enabled = studio.setup.ensemble == true
        let fused = studio.setup.trigger == .fused && !studio.cameraFallback
        let zones = studio.guideZones
        let learned = zones.filter { studio.setup.zones[$0].visual?.isScene == true }.count
        group("Chords") {
            toggle(
                "Ensemble",
                Binding(get: { studio.setup.ensemble == true }, set: { studio.setup.ensemble = $0 })
            ).disabled(!fused && !enabled)
            if enabled && fused {
                rule
                choice(
                    ChordResponse.allCases,
                    Binding(
                        get: { studio.setup.chordResponse ?? .balanced },
                        set: { studio.setup.chordResponse = $0 }),
                    label: { $0.rawValue }
                ).padding(.vertical, 9)
                rule
                HStack {
                    Text("Motion guides")
                    Spacer()
                    Text("\(learned) of \(zones.count)").foregroundStyle(dim).monospacedDigit()
                }.padding(.vertical, 10).accessibilityElement(children: .combine)
                if learned < 2 {
                    action("Learn zones", "hand.tap") { studio.startSurfaceGuide() }.disabled(!studio.canLearn)
                } else {
                    Text(chordDetail).font(.caption).foregroundStyle(dim)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 8)
                }
            }
        }.disabled(studio.busy)
        note(chordHelp(fused: fused, learned: learned))
    }
    @ViewBuilder private var playing: some View {
        let zone = studio.zone
        group("Trigger") {
            choice(
                Trigger.allCases, Binding(get: { studio.setup.trigger }, set: studio.setTrigger),
                label: { $0.rawValue }
            ).padding(.vertical, 9)
            rule
            slider("Sensitivity", $studio.setup.sensitivity, 0...1, percent(Float(studio.setup.sensitivity)))
        }.disabled(studio.busy)
        group("Each pad") {
            menu("Pad", zone.name, "skew") {
                ForEach(studio.setup.zones.indices, id: \.self) { i in
                    Button(studio.setup.zones[i].name) { studio.selected = i }
                }
            }
            rule
            if stopped {
                goLive("Go live to teach it")
                rule
            }
            action("Learn with six taps", "hand.tap") { studio.learnSurface() }
                .disabled(!studio.canLearn || zone.cameraOnly)
            if zone.acoustic != nil || zone.visual != nil {
                rowNote(zone.visual?.isScene == true
                    ? "Learned for this camera view. Repeat if you move the mic or camera."
                    : "Repeat with your hand in view to learn its motion.")
                ForEach(studio.setup.guidance(for: studio.selected), id: \.self) { tip in
                    Text(tip).font(.caption).foregroundStyle(Color.ember)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 7)
                }
                rule
                action("Forget this surface", "trash") { studio.forgetSurface() }
            }
            rule
            action("Set soft and hard with four taps", "dial.low") { studio.calibratePad() }
                .disabled(!studio.canRecord)
            rule
            action("Level, pitch & samples", "slider.horizontal.3") { studio.panel = .sound }
        }.disabled(studio.busy)
        chords
        group("On-screen pads") {
            choice(PadDynamics.allCases, $studio.preferences.padResponse, label: { $0.rawValue })
                .padding(.vertical, 9)
            rowNote(studio.preferences.padResponse.hint)
            #if os(macOS)
            if !compact { rowNote("Hold Option with a pad key for a soft hit or Shift for an accent.") }
            #endif
        }
        advancedGroup {
            slider(
                "Mic threshold", float($studio.setup.threshold), 0.001...0.2,
                String(format: "%.3f", studio.setup.threshold))
            rowNote("Sensitivity as an exact number.")
            rule
            slider("Repeat guard", $studio.setup.guardSeconds, 0.012...0.18, ms(studio.setup.guardSeconds))
            rowNote("Raise it if one tap plays twice.")
            rule
            slider("Wait for camera", $studio.setup.lookAhead, 0...0.15, ms(studio.setup.lookAhead))
            rowNote("Gives the camera time to catch up. Delays every mic note by this much.")
            rule
            slider(
                "\(zone.name) curve", float($studio.setup.zones[studio.selected].calibration.curve), 0.1...4,
                String(format: "%.2f", zone.calibration.curve))
            rowNote("Lower values make light taps louder.")
            rule
            toggle(
                "Use surface audio",
                Binding(
                    get: { studio.setup.useSurfaceAudio == true && studio.setup.learnedSurfaces >= 2 },
                    set: { studio.setup.useSurfaceAudio = $0 })
            )
            .disabled(studio.setup.learnedSurfaces < 2)
            rowNote("Also tells pads apart by sound. Needs two learned pads and adds at least 5 ms.")
        }
    }
    @ViewBuilder private var pairCheck: some View {
        let zones = studio.setup.zones
        if let first = zones.first(where: { $0.id == firstPad }) ?? zones.first(where: { $0.instrument == .snare })
            ?? zones.first,
            let second = zones.first(where: { $0.id == secondPad && $0.id != first.id })
                ?? zones.first(where: { $0.instrument == .hiHat && $0.id != first.id })
                ?? zones.first(where: { $0.id != first.id })
        {
            group("Check two pads") {
                if let count = studio.earlierFrames {
                    action("Turn off earlier motion (\(count) \(count == 1 ? "frame" : "frames"))", "arrow.uturn.backward") {
                        studio.resetPairTiming()
                    }
                    rule
                }
                menu("First pad", studio.checkName(first.id), "1.circle") {
                    ForEach(zones) { zone in
                        Button(studio.checkName(zone.id)) {
                            if zone.id == second.id { secondPad = first.id }
                            firstPad = zone.id
                        }
                    }
                }
                rule
                menu("Second pad", studio.checkName(second.id), "2.circle") {
                    ForEach(zones) { zone in
                        Button(studio.checkName(zone.id)) {
                            if zone.id == first.id { firstPad = second.id }
                            secondPad = zone.id
                        }
                    }
                }
                rule
                action("Pair check", "arrow.left.arrow.right") {
                    studio.beginPair(first.id, second.id)
                }.disabled(!studio.canRecord)
                rule
                action("Fast check", "hare") {
                    studio.beginFastCheck(first.id, second.id)
                }.disabled(!studio.canRecord)
                rule
                if studio.supportsScrapeCheck {
                    action("Scrape check", "hand.draw") {
                        studio.beginScrapeCheck(first.id, second.id)
                    }.disabled(!studio.canRecord)
                    rule
                }
                action("Record pair…", "record.circle") { confirmPairRecording = true }
                    .disabled(!studio.canRecord)
                    .confirmationDialog("Record this pair?", isPresented: $confirmPairRecording, titleVisibility: .visible) {
                        Button("Record slow taps") { studio.recordPair(first.id, second.id) }
                        Button("Record slow and fast taps") { studio.recordPhrases(first.id, second.id) }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Saves camera and microphone input, prompts and played notes to Couch Drums on this device. Slow taps take 10 seconds. Slow and fast taps stop when you finish playing, after 42 seconds at most. The click pauses and earlier motion turns off.")
                    }
            }
            if let pattern = GuidedPattern(pair: first, and: second),
                let route = PairAdjustment(setup: studio.setup, earlierFrames: studio.earlierFrames, pattern: pattern)
            {
                note(route == .surfaceAudio
                    ? "Pair check compares surface audio with the camera on the same taps. You hear surface audio."
                    : "Pair check compares earlier motion with usual timing on the same taps. You hear earlier motion.")
            }
        }
    }
    @ViewBuilder private var practice: some View {
        group("Metronome") {
            toggle("Metronome", Binding(get: { studio.metronome }, set: studio.setMetronome))
            rule
            HStack {
                slider(
                    "Tempo",
                    Binding(
                        get: { Double(studio.preferences.bpm) },
                        set: { taps = TapTempo(); studio.preferences.bpm = Int($0.rounded()) }), 30...300,
                    "\(studio.preferences.bpm) BPM", short: "\(studio.preferences.bpm)")
                HStack(spacing: 0) {
                    ForEach([-1, 1], id: \.self) { step in
                        Button {
                            taps = TapTempo()
                            studio.preferences.bpm += step
                        } label: {
                            Image(systemName: step == 1 ? "plus" : "minus")
                                .frame(width: compact ? 44 : 32, height: compact ? 44 : 32)
                                .contentShape(Rectangle())
                        }.accessibilityLabel(step == 1 ? "Increase tempo" : "Decrease tempo")
                            .disabled(!(30...300).contains(studio.preferences.bpm + step))
                    }
                }.buttonStyle(PressStyle()).background(Color.white.opacity(0.06), in: Capsule())
            }
            rule
            Button {
                if let bpm = taps.tap(at: ProcessInfo.processInfo.systemUptime) {
                    studio.preferences.bpm = bpm
                }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "hand.tap").frame(width: 20)
                    Text("Tap tempo").fontWeight(.medium)
                    Spacer()
                    if taps.count > 0 {
                        Text(taps.count == 1 ? "Tap again" : "\(studio.preferences.bpm) BPM · \(taps.count) taps")
                            .foregroundStyle(dim).monospacedDigit()
                    }
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(PressStyle())
                .accessibilityHint("Tap at least twice to set beats per minute.")
            rule
            slider(
                "Click volume", float($studio.preferences.clickVolume), 0...1,
                percent(studio.preferences.clickVolume))
            rule
            toggle("Four-beat count-in", $studio.preferences.countIn)
            rule
            toggle("Show beat guide", $studio.preferences.showBeatGuide)
            if studio.preferences.showBeatGuide {
                choice(BeatGrid.allCases, $studio.preferences.beatGrid, label: { $0.label })
                    .padding(.vertical, 5)
                rowNote("Shows how early or late your last 16 hits were.")
            }
        }.disabled(studio.busy)
        group("Check every pad") {
            if stopped {
                goLive("Go live to check your pads")
                rule
            }
            action("Quick check", "checkmark.circle") { studio.beginCheck() }.disabled(!studio.canRecord)
            rule
            action("Record taps and free play", "record.circle") { studio.beginTake() }.disabled(!studio.canRecord)
            if let url = studio.lastTake {
                rule
                #if os(macOS)
                action("Show last take in Finder", "folder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                #else
                ShareLink(item: url) { Label("Share last take", systemImage: "square.and.arrow.up") }
                    .disabled(studio.exportingMovie)
                #endif
            }
        }
        pairCheck
        note("Checks save nothing. Recordings save video and sound on this device, in "
            + (compact ? "Files → On My iPhone → Couch Drums." : "Documents → Couch Drums."))
    }
    @ViewBuilder private var connect: some View {
        let paired = studio.sensor && studio.linkStatus == "Paired"
        group(compact ? "Play on Mac" : "iPhone sensor") {
            if studio.sensor {
                HStack(spacing: 12) {
                    Image(systemName: paired ? "checkmark.shield.fill" : "antenna.radiowaves.left.and.right")
                        .font(.title2).foregroundStyle(paired ? Color.mint : .ember)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(studio.linkStatus).fontWeight(.semibold)
                        if paired {
                            Text(
                                compact
                                    ? "Hits play through your Mac." : "Hits from your iPhone play here."
                            )
                            .font(.callout).foregroundStyle(dim)
                        } else if compact {
                            Text("No reply? Allow Local Network access on both devices.").font(.callout).foregroundStyle(
                                dim)
                        }
                    }
                    Spacer(minLength: 0)
                }.padding(.vertical, 12)
                rule
            }
            if compact {
                if !studio.sensor {
                    action("Scan Mac QR code", "qrcode.viewfinder") { startScanner() }
                        .foregroundStyle(Color.ember)
                    rule
                    if scannerFailed {
                        Text("Scanner unavailable. Check camera access or paste the key from your Mac.")
                            .foregroundStyle(dim).font(.callout).padding(.top, 10)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Or enter the pairing key").foregroundStyle(dim).font(.callout)
                        Group {
                            #if RENDER_SNAPSHOTS
                            // SwiftUI ImageRenderer cannot draw native secure text fields.
                            Text("32 characters").foregroundStyle(.tertiary).frame(
                                maxWidth: .infinity, alignment: .leading)
                            #else
                            SecureField(
                                "32 characters",
                                text: Binding(
                                    get: { studio.pairingCode },
                                    set: {
                                        studio.pairingCode = $0.trimmingCharacters(in: .whitespacesAndNewlines)
                                            .uppercased()
                                    }
                                )
                            )
                            #endif
                        }
                        .textFieldStyle(.plain).font(.body.monospaced()).autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.characters).keyboardType(.asciiCapable)
                        #endif
                        .padding(11).background(.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 9))
                        .accessibilityLabel("Mac pairing key")
                        if !studio.pairingCode.isEmpty && !SensorLink.valid(studio.pairingCode) {
                            Text("Use the full key from your Mac, including any leading zeros.")
                                .font(.caption).foregroundStyle(Color.ember)
                        }
                    }.padding(.top, 14).padding(.bottom, 4)
                }
                action(studio.sensor ? "Play on iPhone" : "Connect to Mac", studio.sensor ? "iphone" : "macbook")
                {
                    studio.pair()
                }.disabled(!studio.sensor && !SensorLink.valid(studio.pairingCode))
            } else {
                #if os(macOS)
                if studio.sensor && !paired && SensorLink.valid(studio.pairingCode) {
                    HStack(spacing: 20) {
                        if let image = pairingImage(studio.pairingCode) {
                            Image(decorative: image, scale: 1).interpolation(.none).resizable()
                                .frame(width: 145, height: 145).padding(16).background(
                                    .white, in: RoundedRectangle(cornerRadius: 10)
                                )
                                .accessibilityLabel("Pairing QR code")
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Scan with Couch Drums").fontWeight(.semibold)
                            Text("On iPhone, open Settings → Connect and tap Scan Mac QR code.")
                                .foregroundStyle(dim).fixedSize(horizontal: false, vertical: true)
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(studio.pairingCode, forType: .string)
                                copied = true
                            } label: {
                                Label(
                                    copied ? "Key copied" : "Copy pairing key",
                                    systemImage: copied ? "checkmark" : "doc.on.doc"
                                )
                                .frame(minHeight: 32)
                            }.buttonStyle(PressStyle()).foregroundStyle(Color.ember)
                        }
                        Spacer(minLength: 0)
                    }.padding(.vertical, 16)
                    rule
                }
                action(studio.sensor ? "Stop receiving" : "Pair an iPhone", "iphone") {
                    copied = false
                    studio.pair()
                }
                #endif
            }
        }.disabled(studio.busy)
        note(
            paired
                ? "Only hits and pairing messages travel over Wi-Fi. Video and sound stay on iPhone."
                : compact
                    ? "On your Mac, open Settings → Connect and choose Pair an iPhone. Use the same Wi-Fi on both."
                    : studio.sensor
                        ? "Use the same Wi-Fi and setup on both. Keep this code private. It stops working when you stop."
                        : "Play with your iPhone’s camera and mic, and hear it from this Mac.")
        group("MIDI") {
            toggle("Send MIDI to other apps", Binding(get: { studio.midiOn }, set: { _ in studio.toggleMIDI() }))
            if studio.midiOn {
                rowNote("In your music app, choose Couch Drums as the MIDI input.")
            }
        }
    }

    private func startScanner() {
        #if os(iOS)
        Task { @MainActor in
            guard DataScannerViewController.isSupported, await AVCaptureDevice.requestAccess(for: .video),
                DataScannerViewController.isAvailable
            else {
                scannerFailed = true
                return
            }
            guard !studio.busy && !studio.sensor else { return }
            scannerFailed = false
            resumeLive = studio.live
            if resumeLive { studio.stopLive() }
            scanning = true
        }
        #endif
    }

    #if os(macOS)
    private func pairingImage(_ key: String) -> CGImage? {
        let generator = CIFilter.qrCodeGenerator()
        generator.message = Data(("CouchDrums2-" + key).utf8)
        generator.correctionLevel = "M"
        guard let qr = generator.outputImage else { return nil }
        return CIContext().createCGImage(qr, from: qr.extent)
    }
    #endif
}

#if os(iOS)
private struct PairingScanner: UIViewControllerRepresentable {
    var finish: (String?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])])
        controller.delegate = context.coordinator
        do { try controller.startScanning() } catch { DispatchQueue.main.async { finish(nil) } }
        return controller
    }
    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }
    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private var finish: ((String?) -> Void)?
        init(_ finish: @escaping (String?) -> Void) { self.finish = finish }
        func dataScanner(
            _ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]
        ) {
            for case .barcode(let code) in items {
                guard let text = code.payloadStringValue, text.hasPrefix("CouchDrums2-") else { continue }
                let key = String(text.dropFirst("CouchDrums2-".count))
                guard SensorLink.valid(key) else { continue }
                scanner.stopScanning()
                finish?(key)
                finish = nil
                return
            }
        }
        func dataScanner(
            _ scanner: DataScannerViewController,
            becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable
        ) {
            finish?(nil)
            finish = nil
        }
    }
}
#endif

private struct StudioSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack {
                configuration.label.multilineTextAlignment(.leading).padding(.vertical, 6)
                Spacer()
                Capsule().fill(configuration.isOn ? Color.ember : Color.white.opacity(0.2))
                    .frame(width: 46, height: 27)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).frame(width: 23, height: 23).padding(2).shadow(radius: 1)
                    }
            }.contentShape(Rectangle()).frame(minHeight: 44)
        }.buttonStyle(PressStyle()).accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

private struct LevelControl: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    private var progress: Double {
        min(1, max(0, (value - range.lowerBound) / (range.upperBound - range.lowerBound)))
    }
    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width - 16)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.15)).frame(height: 5)
                Capsule().fill(Color.ember).frame(width: w * progress + 8, height: 5)
                Circle().fill(.white).frame(width: 16, height: 16).shadow(
                    color: .black.opacity(0.24), radius: 2, y: 1
                ).offset(x: w * progress)
            }.frame(maxHeight: .infinity).contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { e in
                        value =
                            range.lowerBound + min(1, max(0, (e.location.x - 8) / w))
                            * (range.upperBound - range.lowerBound)
                    })
        }.accessibilityElement().accessibilityAdjustableAction { direction in
            let step = (range.upperBound - range.lowerBound) / 100
            value = min(range.upperBound, max(range.lowerBound, value + (direction == .increment ? step : -step)))
        }
    }
}
