import AVFoundation
import CouchDrumsCore
import SwiftUI
import UniformTypeIdentifiers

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
        case .settings: return "Studio settings"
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
                case .settings: preferences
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
                Button("Couch") { studio.choose(.couch) }
                Button("Tabletop") { studio.choose(.desk) }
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
            Button("Audition", systemImage: "speaker.wave.2.fill") { studio.tap(studio.selected) }
        }
        Section("Velocity") {
            Toggle("Camera only for this zone", isOn: current.cameraOnly)
            adjust("Soft", current.calibration.soft, 0...min(0.15, studio.zone.calibration.hard - 0.001))
            adjust("Hard", current.calibration.hard, (studio.zone.calibration.soft + 0.001)...1)
            adjust("Curve", current.calibration.curve, 0.2...2)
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
    private func millis(_ title: String, _ value: Binding<Double>, _ maximum: Double) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: "%.1f ms", value.wrappedValue * 1000)).monospacedDigit().foregroundStyle(
                    .secondary)
            }
            Slider(value: value, in: 0...maximum).accessibilityLabel(title)
        }
    }
    private func duration(_ seconds: Double) -> String {
        String(format: "%.2f ms", seconds * 1000)
    }

    @ViewBuilder private var preferences: some View {
        Section("Input") {
            Picker("Trigger", selection: Binding(get: { studio.setup.trigger }, set: studio.setTrigger)) {
                ForEach(Trigger.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
            }
            Picker("Camera", selection: $studio.deviceID) {
                Text("Automatic").tag("")
                ForEach(studio.availableDevices, id: \.uniqueID) { device in
                    Text(device.localizedName).tag(device.uniqueID)
                }
            }.onChange(of: studio.deviceID) { _, _ in if studio.live { studio.startCamera() } }
                .onAppear { studio.availableDevices = DrumCamera.devices }
            if studio.live { Text(studio.cameraLabel).font(.caption).foregroundStyle(.secondary) }
            Toggle("Follow surface shifts", isOn: $studio.setup.anchor)
            adjust("Threshold", $studio.setup.threshold, 0.001...0.2)
            millis("Look-ahead", $studio.setup.lookAhead, 0.15)
            millis("Camera lag · 0 uses frame age", $studio.setup.lag, 0.5)
            Button("Calibrate with three claps", systemImage: "hands.clap") { studio.calibrate() }
                .disabled(!studio.canRecord)
        }.disabled(studio.guiding)
        Section("Speaker bleed") {
            Button(studio.testingEcho ? "Listening…" : "Measure with a click", systemImage: "speaker.wave.2") {
                studio.testEcho()
            }
            .disabled(!studio.canRecord || studio.testingEcho || studio.testingLatency)
            if let measured = studio.acousticPeak {
                LabeledContent("Acoustic return peak", value: duration(measured))
            }
            millis("Return delay", $studio.setup.bleedDelay, 0.25)
            adjust("Rejection", $studio.setup.bleedGain, 0...2)
        }
        Section("Audio timing") {
            Button(studio.testingLatency ? "Measuring…" : "Test DSP scheduling", systemImage: "stopwatch") {
                studio.testLatency()
            }.disabled(!studio.canRecord || studio.testingEcho || studio.testingLatency)
            if studio.live {
                Text(studio.quanta).foregroundStyle(.secondary).font(.caption)
                if let interval = studio.bufferInterval {
                    LabeledContent("Input to output buffers", value: duration(interval))
                }
                if let latency = studio.latency {
                    LabeledContent("DSP scheduling", value: duration(latency))
                }
                #if os(macOS)
                if let route = studio.hardware {
                    LabeledContent("Input hardware", value: duration(route.input.hardware))
                    LabeledContent("Output hardware", value: duration(route.output.hardware))
                    LabeledContent("Safety in DSP", value: duration(route.safety))
                    if let latency = studio.latency {
                        LabeledContent(
                            "Estimated round trip", value: duration(route.estimatedRoundTrip(scheduling: latency))
                        )
                        .fontWeight(.medium)
                    }
                } else {
                    Text("Hardware timing unavailable").foregroundStyle(.secondary)
                }
                #else
                if let io = studio.sessionIO {
                    LabeledContent("iOS session I/O", value: duration(io))
                }
                #endif
                Text(
                    "DSP runs from the mic onset timestamp to the scheduled output buffer. The acoustic return is measured separately."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        Section("Mac Sensor Mode") {
            #if os(macOS)
            if studio.sensor { Text(studio.pairingCode).font(.largeTitle.monospacedDigit()) }
            Button(studio.sensor ? "Stop receiving" : "Pair an iPhone", systemImage: "iphone") { studio.pair() }
            #else
            TextField("Six-digit code from Mac", text: $studio.pairingCode).keyboardType(.numberPad).disabled(
                studio.sensor)
            Button(studio.sensor ? "Play on iPhone" : "Connect to Mac", systemImage: "macbook") { studio.pair() }
                .disabled(!studio.sensor && studio.pairingCode.count != 6)
            #endif
            if studio.sensor { Text(studio.linkStatus).foregroundStyle(.secondary) }
            Text("Use the same setup on a trusted Wi-Fi network. Only hit events leave the phone.").font(.caption)
                .foregroundStyle(.secondary)
        }.disabled(studio.guiding)
        Section("Output") {
            Toggle(
                "Virtual MIDI source", isOn: Binding(get: { studio.midiOn }, set: { _ in studio.toggleMIDI() }))
            if let url = studio.lastTake {
                ShareLink(item: url) { Label("Share last take", systemImage: "square.and.arrow.up") }
            }
        }
    }
}
