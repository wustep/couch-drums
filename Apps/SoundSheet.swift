import CouchDrumsCore
import SwiftUI
import UniformTypeIdentifiers

/// What each pad plays. How a pad is sensed is in Settings, under Playing.
struct SoundSheet: View {
    @ObservedObject var studio: Studio
    let compact: Bool
    private enum Naming { case kit, pad }
    @State private var naming = Naming.pad
    @State private var askName = false
    @State private var name = ""
    @State private var importing = false
    @State private var deleteKit = false
    @State private var deletePad = false

    init(studio: Studio, compact: Bool = false) {
        self.studio = studio
        self.compact = compact
    }
    private var dim: Color { .white.opacity(0.62) }
    private var labelFont: Font { compact ? .subheadline : .system(size: 14) }
    private var channel: Binding<Mix> {
        Binding(
            get: { studio.setup.sound.mix(for: studio.zone) },
            set: { studio.setup.sounds[studio.setup.activeSound].channels[studio.zone.id] = $0 })
    }
    private func number(_ value: WritableKeyPath<Mix, Float>) -> Binding<Double> {
        Binding(
            get: { Double(channel.wrappedValue[keyPath: value]) },
            set: { channel.wrappedValue[keyPath: value] = Float($0) })
    }
    var dampingPercent: Binding<Double> {
        Binding(
            get: { Double((channel.wrappedValue.damping ?? 0) * 100).rounded() },
            set: { channel.wrappedValue.damping = $0 > 0 ? Float($0 / 100) : nil })
    }
    var dampingLabel: String { dampingPercent.wrappedValue > 0 ? "\(Int(dampingPercent.wrappedValue))%" : "Off" }
    private var side: String {
        let percent = Int((abs(channel.wrappedValue.pan) * 100).rounded())
        return percent == 0 ? "Center" : "\(percent)% \(channel.wrappedValue.pan < 0 ? "left" : "right")"
    }
    private var pitch: String {
        let value = channel.wrappedValue.tuning
        return abs(value) < 0.05 ? "0" : String(format: "%+.1f", value)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Sounds", compact: compact) { studio.panel = nil }
            SheetRule()
            SheetScroll(preview: studio.preview) {
                VStack(alignment: .leading, spacing: compact ? 18 : 16) {
                    kit
                    pads
                    pad
                }.font(labelFont).padding(.horizontal, compact ? 16 : 23).padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color.console.ignoresSafeArea())
        .frame(width: compact ? nil : 560, height: compact ? nil : 640)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                try studio.importSample(Data(contentsOf: url))
            } catch { studio.message = error.localizedDescription }
        }
        .alert(naming == .pad ? "Rename pad" : "Rename kit", isPresented: $askName) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                switch naming {
                case .pad: studio.setup.zones[studio.selected].name = name
                case .kit: studio.setup.sounds[studio.setup.activeSound].name = name
                }
            }
        }
    }

    private var kit: some View {
        let sound = studio.setup.sound
        let missing = Kit.allCases.filter { kit in !studio.setup.sounds.contains { $0.kit == kit } }
        return SheetGroup(name: "Kit", compact: compact) {
            HStack(spacing: 4) {
                SheetMenu(
                    label: sound.name, value: sound.name.hasPrefix(sound.kit.rawValue) ? "" : "\(sound.kit.rawValue) drums",
                    icon: "music.note.list", compact: compact, preview: studio.preview
                ) {
                    ForEach(studio.setup.sounds.indices, id: \.self) { i in
                        Button(studio.setup.sounds[i].name) { studio.setup.activeSound = i }
                    }
                    if !missing.isEmpty { Divider() }
                    ForEach(missing, id: \.self) { kit in
                        Button("Add \(kit.rawValue)", systemImage: "plus") { studio.setup.selectOrAddKit(kit) }
                    }
                }
                SheetMore(name: studio.setup.sound.name, preview: studio.preview) {
                    Button("Rename", systemImage: "pencil") { ask(.kit, studio.setup.sound.name) }
                    Button("Duplicate", systemImage: "plus.square.on.square") { studio.setup.duplicateSound() }
                    Menu("Use drums from", systemImage: "music.note") {
                        ForEach(Kit.allCases, id: \.self) { kit in
                            Button(kit.rawValue) { studio.setup.useKit(kit) }.disabled(studio.setup.sound.kit == kit)
                        }
                    }
                    Divider()
                    Button("Delete", systemImage: "trash", role: .destructive) { deleteKit = true }
                        .disabled(studio.setup.sounds.count < 2)
                }
            }
        }
        .confirmationDialog("Delete “\(studio.setup.sound.name)”?", isPresented: $deleteKit, titleVisibility: .visible) {
            Button("Delete kit", role: .destructive) { studio.setup.deleteSound() }
        } message: {
            Text("Its levels and pitch for every pad will be gone.")
        }
    }

    /// Picking a pad also plays it, so changes can be heard with one more tap.
    private var pads: some View {
        VStack(alignment: .leading, spacing: 8) {
            SheetHeading(name: "Tap a pad to hear it", compact: compact)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], spacing: 8) {
                ForEach(studio.setup.zones.indices, id: \.self) { i in
                    let zone = studio.setup.zones[i]
                    let active = studio.selected == i
                    let tint = studio.setup.sound.mix(for: zone).instrument.tint
                    Button {
                        studio.selected = i
                        studio.tap(i)
                    } label: {
                        HStack(spacing: 7) {
                            Circle().fill(tint).frame(width: 8, height: 8)
                            Text(zone.name).lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .font((compact ? Font.footnote : .system(size: 13)).weight(active ? .semibold : .medium))
                        .foregroundStyle(active ? .white : dim)
                        .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 44)
                        .background(
                            active ? Color.ember.opacity(0.16) : .white.opacity(0.055),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(active ? Color.ember.opacity(0.8) : .white.opacity(0.06)))
                        .contentShape(Rectangle())
                    }.buttonStyle(PressStyle()).accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }
    }

    private var pad: some View {
        SheetGroup(name: studio.zone.name, compact: compact) {
            SheetMenu(
                label: "Drum",
                value: channel.wrappedValue.sample == nil ? channel.wrappedValue.instrument.title : "Your audio",
                icon: "waveform", compact: compact, preview: studio.preview
            ) {
                ForEach(Instrument.allCases, id: \.self) { drum in
                    Button(drum.title) { play(drum) }
                }
                Divider()
                Button("Use your own audio…", systemImage: "square.and.arrow.down") { importing = true }
            }
            SheetRule()
            slider("Volume", \.level, 0...1.5, step: 0.01, "\(Int((channel.wrappedValue.level * 100).rounded()))%")
            SheetRule()
            slider("Left / right", \.pan, -1...1, step: 0.05, side)
            SheetRule()
            slider("Pitch", \.tuning, -12...12, step: 0.5, pitch)
            SheetRule()
            SheetSlider(
                title: "Damping", value: dampingPercent, range: 0...100, step: 1, reading: dampingLabel,
                columns: columns, compact: compact)
                .accessibilityHint("Shortens the ring after each hit.")
            SheetRule()
            SheetAction(title: "Rename pad", icon: "pencil", compact: compact) { ask(.pad, studio.zone.name) }
            if studio.editing {
                SheetRule()
                SheetAction(title: "Delete pad", icon: "trash", compact: compact) { deletePad = true }
                    .foregroundStyle(.red).disabled(studio.setup.zones.count <= 1)
            }
        }
        .confirmationDialog("Delete this pad?", isPresented: $deletePad, titleVisibility: .visible) {
            Button("Delete pad", role: .destructive) { studio.deleteZone() }
        } message: {
            Text("It will be gone from every kit in this setup.")
        }
    }
    private func slider(
        _ title: String, _ value: WritableKeyPath<Mix, Float>, _ range: ClosedRange<Double>, step: Double, _ reading: String
    ) -> some View {
        SheetSlider(title: title, value: number(value), range: range, step: step, reading: reading, columns: columns, compact: compact)
    }
    private var columns: (label: CGFloat, reading: CGFloat) { compact ? (74, 62) : (74, 64) }
    private func ask(_ what: Naming, _ current: String) {
        naming = what
        name = current
        askName = true
    }
    /// Picking a drum also stops using an imported file.
    private func play(_ drum: Instrument) {
        var copy = studio.setup
        var mix = channel.wrappedValue
        mix.instrument = drum
        mix.sample = nil
        copy.sounds[copy.activeSound].channels[studio.zone.id] = mix
        copy.dropUnusedSamples()
        studio.setup = copy
    }
}
