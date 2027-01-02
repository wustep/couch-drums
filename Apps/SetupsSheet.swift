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

/// The outlines of a setup, zoomed to its pads and as small as an app icon.
private struct PadPicture: View {
    let setup: Setup
    var body: some View {
        Canvas { context, size in
            let points = setup.zones.flatMap(\.points)
            guard let left = points.map(\.x).min(), let right = points.map(\.x).max(),
                let top = points.map(\.y).min(), let bottom = points.map(\.y).max() else { return }
            // One scale for both directions keeps the layout's shape.
            let scale = min(1 / max(right - left, 0.01), 1 / max(bottom - top, 0.01), 2)
            let middle = CGPoint(x: (left + right) / 2, y: (top + bottom) / 2)
            for zone in setup.zones {
                var outline = Path()
                outline.addLines(zone.points.map {
                    CGPoint(x: (0.5 + ($0.x - middle.x) * scale) * size.width,
                            y: (0.5 + ($0.y - middle.y) * scale) * size.height)
                })
                outline.closeSubpath()
                let tint = setup.sound.mix(for: zone).instrument.tint
                context.fill(outline, with: .color(tint.opacity(0.32)))
                context.stroke(outline, with: .color(tint.opacity(0.9)), lineWidth: 1)
            }
        }
        .padding(6).aspectRatio(1.6, contentMode: .fit)
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Every saved setup, and ways to add one.
struct SetupsSheet: View {
    @ObservedObject var studio: Studio
    let compact: Bool
    @State private var importing = false
    @State private var exporting = false
    @State private var document: SetupDocument?
    @State private var exportName = ""
    @State private var renaming: Setup?
    @State private var askName = false
    @State private var name = ""
    /// Kept after the dialog closes, so its title doesn't go blank on the way out.
    @State private var deleting: Setup?
    @State private var confirmDelete = false
    private var dim: Color { .white.opacity(0.62) }
    private var nameFont: Font { (compact ? Font.subheadline : .system(size: 14)).weight(.semibold) }
    private var smallFont: Font { compact ? .caption : .system(size: 12) }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Setups", compact: compact) { studio.panel = nil }
            SheetRule()
            SheetScroll(preview: studio.preview) {
                VStack(alignment: .leading, spacing: compact ? 20 : 18) {
                    SheetGroup(name: "Saved", compact: compact) {
                        ForEach(studio.library) { setup in
                            if setup.id != studio.library.first?.id { SheetRule() }
                            row(setup)
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        SheetHeading(name: "New", compact: compact)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 116), spacing: 10)], spacing: 10) {
                            ForEach([Setup.tablePair, .starter, .desk, .couch], id: \.name) { card($0) }
                        }
                        Button { importing = true } label: {
                            Label("Import a file", systemImage: "square.and.arrow.down")
                                .font(nameFont.weight(.medium)).frame(minHeight: compact ? 46 : 40)
                                .padding(.leading, 4).contentShape(Rectangle())
                        }.buttonStyle(PressStyle())
                    }
                }.padding(.horizontal, compact ? 16 : 23).padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color.console.ignoresSafeArea())
        .frame(width: compact ? nil : 560, height: compact ? nil : 600)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json], onCompletion: read)
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: exportName) {
            if case .failure(let error) = $0 { studio.message = error.localizedDescription }
        }
        .alert("Rename setup", isPresented: $askName, presenting: renaming) { setup in
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") { studio.rename(setup.id, to: name) }
        }
        .confirmationDialog(
            "Delete “\(deleting?.name ?? "")”?", isPresented: $confirmDelete, titleVisibility: .visible,
            presenting: deleting
        ) { setup in
            Button("Delete setup", role: .destructive) { studio.delete(setup.id) }
        } message: { _ in
            Text("Its pads, sounds and learned taps will be gone.")
        }
    }

    private func row(_ setup: Setup) -> some View {
        let current = setup.id == studio.setup.id
        return HStack(spacing: 4) {
            Button {
                if !current { studio.choose(setup) }
                studio.panel = nil
            } label: {
                HStack(spacing: 12) {
                    PadPicture(setup: setup).frame(width: 62)
                    title(setup)
                    Spacer(minLength: 4)
                    if current {
                        Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.ember)
                    }
                }.padding(.vertical, 8).contentShape(Rectangle())
            }.buttonStyle(PressStyle()).accessibilityAddTraits(current ? .isSelected : [])
            more(setup)
        }
    }

    private func title(_ setup: Setup) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(setup.name).font(nameFont).lineLimit(2).multilineTextAlignment(.leading)
            Text("\(setup.zones.count) \(setup.zones.count == 1 ? "pad" : "pads")").font(smallFont).foregroundStyle(dim)
        }
    }

    @ViewBuilder private func more(_ setup: Setup) -> some View {
        let dots = Image(systemName: "ellipsis").font(.system(size: 15, weight: .bold)).foregroundStyle(dim)
            .frame(width: 44, height: 44).contentShape(Rectangle())
        if studio.preview {
            dots
        } else {
            Menu {
                Button("Rename", systemImage: "pencil") {
                    name = setup.name
                    renaming = setup
                    askName = true
                }
                Button("Duplicate", systemImage: "plus.square.on.square") { studio.add(setup) }
                Button("Export", systemImage: "square.and.arrow.up") { export(setup) }
                Divider()
                Button("Delete", systemImage: "trash", role: .destructive) {
                    deleting = setup
                    confirmDelete = true
                }
                    .disabled(studio.library.count < 2)
            } label: {
                dots
            }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("More for \(setup.name)")
        }
    }

    private func card(_ setup: Setup) -> some View {
        Button {
            studio.add(setup)
            studio.panel = nil
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                PadPicture(setup: setup)
                title(setup).padding(.leading, 2)
            }.padding(9).frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
        }.buttonStyle(PressStyle()).accessibilityHint("Adds a new setup and switches to it.")
    }

    private func export(_ setup: Setup) {
        do {
            document = try SetupDocument(setup)
            exportName = setup.name
            exporting = true
        } catch { studio.message = error.localizedDescription }
    }

    private func read(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var imported = try Setup.read(Data(contentsOf: url))
            // A different microphone and surface need fresh local examples.
            imported.useSurfaceAudio = nil
            for i in imported.zones.indices { imported.zones[i].forgetGuide() }
            studio.add(imported)
        } catch is DecodingError {
            studio.message = "That file isn’t a Couch Drums setup."
        } catch { studio.message = error.localizedDescription }
    }
}
