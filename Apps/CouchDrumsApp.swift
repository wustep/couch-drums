import CouchDrumsCore
import SwiftUI

extension Color {
    static let ember = Color(red: 1, green: 0.43, blue: 0.22)
    static let console = Color(red: 0.073, green: 0.077, blue: 0.082)
    static let shell = Color(red: 0.123, green: 0.129, blue: 0.137)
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

@main struct CouchDrumsApp: App {
    @StateObject private var studio = Studio()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        #if os(macOS)
        Window("Couch Drums", id: "kit") {
            Console(studio: studio)
                .frame(minWidth: 810, minHeight: 610)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) {
                    _ in
                    studio.shutdown()
                }
        }
        .defaultSize(width: 1080, height: 760)
        .windowStyle(.hiddenTitleBar)
        #else
        WindowGroup {
            Console(studio: studio)
                .onChange(of: phase) { _, value in if value == .background { studio.shutdown() } }
        }
        #endif
    }
}

struct Console: View {
    @ObservedObject var studio: Studio
    @Environment(\.accessibilityReduceMotion) private var reduce
    #if os(macOS)
    let compact = false
    #else
    let compact = true
    #endif
    var body: some View {
        VStack(spacing: compact ? 14 : 18) {
            header
            controls
            ZStack {
                if studio.live || studio.editing {
                    LiveStage(studio: studio)
                } else {
                    PadBank(studio: studio)
                }
                if !studio.prompt.isEmpty {
                    VStack {
                        Text(studio.prompt).font(.headline.monospacedDigit()).foregroundStyle(.white)
                            .padding(.horizontal, 16).padding(.vertical, 10).background(
                                .black.opacity(0.83), in: Capsule())
                        Spacer()
                    }.padding(.top, 14).allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if studio.editing { editBar } else { meter }
            transport
        }
        .padding(.horizontal, compact ? 16 : 26)
        .padding(.vertical, compact ? 10 : 20)
        .background(Color.console.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(.ember)
        .sheet(item: $studio.panel) { panel in
            SettingsSheet(studio: studio, panel: panel)
                .preferredColorScheme(.dark).tint(.ember)
                .alert("Couch Drums", isPresented: alert) {
                    Button("OK") { studio.message = nil }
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
            Button("OK") { studio.message = nil }
        } message: {
            Text(studio.message ?? "")
        }
    }
    private var alert: Binding<Bool> {
        Binding(get: { studio.message != nil }, set: { if !$0 { studio.message = nil } })
    }
    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: "waveform.path").font(.title2.bold()).foregroundStyle(Color.ember)
            Text("Couch Drums").font(.system(size: compact ? 21 : 24, weight: .bold, design: .rounded))
            Spacer()
            if studio.sensor {
                Label(studio.linkStatus, systemImage: "iphone.radiowaves.left.and.right")
                    .labelStyle(.iconOnly).foregroundStyle(Color.ember).help(studio.linkStatus)
            }
            Button {
                studio.panel = .settings
            } label: {
                Image(systemName: "slider.horizontal.3").font(.title3).frame(width: 40, height: 40)
            }.buttonStyle(.plain).accessibilityLabel("Audio, camera and sensor settings")
        }
    }
    private var controls: some View {
        HStack(spacing: 12) {
            Button {
                studio.panel = .setup
            } label: {
                HStack(spacing: 7) {
                    if !compact { Image(systemName: "square.stack.3d.up") }
                    Text(studio.setup.name).lineLimit(1).fontWeight(.medium)
                    Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(.secondary)
                }.frame(minHeight: 34)
            }.buttonStyle(.plain).disabled(studio.guiding)
            Spacer(minLength: 0)
            if studio.setup.sounds.count <= 3 && !compact {
                HStack(spacing: 2) {
                    ForEach(studio.setup.sounds.indices, id: \.self) { i in
                        let active = studio.setup.activeSound == i
                        Button {
                            studio.setup.activeSound = i
                        } label: {
                            Text(studio.setup.sounds[i].name).lineLimit(1).font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14).frame(minWidth: 90, minHeight: 30)
                                .foregroundStyle(active ? Color.white : Color.secondary)
                                .background(active ? Color.white.opacity(0.14) : .clear, in: Capsule())
                        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
                    }
                }.padding(3).background(Color.shell, in: Capsule())
            } else {
                Menu {
                    ForEach(studio.setup.sounds.indices, id: \.self) { i in
                        Button {
                            studio.setup.activeSound = i
                        } label: {
                            if studio.setup.activeSound == i {
                                Label(studio.setup.sounds[i].name, systemImage: "checkmark")
                            } else {
                                Text(studio.setup.sounds[i].name)
                            }
                        }
                    }
                } label: {
                    Text(studio.setup.sound.name).lineLimit(1).fontWeight(.semibold)
                }.menuStyle(.button)
            }
            Button {
                studio.panel = .sound
            } label: {
                Image(systemName: "dial.medium").font(.title3).frame(width: 36, height: 36)
            }.buttonStyle(.plain).accessibilityLabel("Edit sounds and zone calibration")
        }
    }
    private var meter: some View {
        HStack(spacing: 12) {
            if let hit = studio.history.last {
                Text(hit.name).lineLimit(1).font(.subheadline.weight(.medium)).foregroundStyle(
                    hit.instrument.tint)
                Text("\(hit.velocity)").monospacedDigit().foregroundStyle(.secondary)
            } else {
                Text(studio.live ? (studio.videoReady ? "Listening" : "Connecting…") : "Tap a pad")
                    .foregroundStyle(.secondary).font(.subheadline)
            }
            Canvas { ctx, size in
                let stride = size.width / 32
                for i in 0..<32 {
                    let index = studio.history.count - 32 + i
                    let hit = index >= 0 ? studio.history[index] : nil
                    let height = max(2, size.height * Double(hit?.velocity ?? 0) / 127)
                    let bar = CGRect(
                        x: Double(i) * stride, y: (size.height - height) / 2, width: min(5, stride * 0.62),
                        height: height)
                    ctx.fill(
                        Path(roundedRect: bar, cornerRadius: 2),
                        with: .color(hit?.instrument.tint ?? .white.opacity(0.22)))
                }
            }.frame(height: 28).accessibilityHidden(true)
            if let latency = studio.latency {
                Label(String(format: "%.1f ms", latency * 1000), systemImage: "waveform")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary).help(
                        "Mic onset to sample output")
            } else if let age = studio.cameraAge {
                Label(String(format: "%.0f ms", age * 1000), systemImage: "camera")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }.frame(height: 34)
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
            } else {
                Button("Add zone", systemImage: "plus") { studio.drawing = true }
                Spacer()
                Button(studio.zone.name, systemImage: "pencil") { studio.panel = .sound }.lineLimit(1)
            }
        }.buttonStyle(.bordered).frame(minHeight: 34)
    }
    private var transport: some View {
        HStack(spacing: compact ? 8 : 14) {
            Button {
                if studio.calibrating { studio.calibrate() } else { studio.toggleLive() }
            } label: {
                Label(
                    studio.calibrating ? "Cancel" : studio.live ? "Stop" : "Go live",
                    systemImage: studio.live ? "stop.fill" : "video.fill"
                )
                .font(.headline).foregroundStyle(.black)
                .frame(minWidth: compact ? 95 : 124, minHeight: 44)
                .background(Color.ember, in: Capsule())
            }.buttonStyle(.plain).keyboardShortcut(.space, modifiers: [])
            Spacer(minLength: 0)
            transportButton(
                studio.editing ? "Done" : "Zones", studio.editing ? "checkmark" : "skew", studio.editing
            ) {
                if !studio.editing { studio.reanchor() }
                studio.editing.toggle()
                studio.drawing = false
                studio.vertices = []
            }.disabled(studio.guiding || studio.calibrating)
            transportButton("Re-anchor", "scope", false) { studio.reanchor() }.disabled(
                !studio.videoReady || studio.guiding)
            transportButton(
                studio.guiding ? "Finish" : "Guide", studio.guiding ? "stop.circle" : "record.circle",
                studio.guiding
            ) {
                if studio.guiding { studio.finishTake() } else { studio.beginTake() }
            }.disabled(!studio.guiding && !studio.canRecord)
        }
    }
    private func transportButton(
        _ text: String, _ icon: String, _ active: Bool,
        _ action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 18, weight: .medium))
                if !compact { Text(text).font(.subheadline.weight(.medium)) }
            }.foregroundStyle(active ? Color.ember : Color.primary)
                .padding(.horizontal, compact ? 0 : 13).frame(minWidth: 44, minHeight: 44)
                .background(Color.shell, in: Capsule())
        }.buttonStyle(.plain).accessibilityLabel(text).help(text)
    }
}
