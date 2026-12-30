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

#endif

struct Console: View {
    @ObservedObject var studio: Studio
    var compact: Bool = {
        #if os(iOS)
        true
        #else
        false
        #endif
    }()
    var body: some View {
        VStack(spacing: compact ? 13 : 16) {
            header
            if compact {
                HStack(spacing: 10) {
                    setupButton.frame(maxWidth: 94)
                    sounds
                }
            }
            ZStack {
                if studio.live || studio.editing {
                    LiveStage(studio: studio)
                } else {
                    PadBank(studio: studio, compact: compact)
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
        .padding(.horizontal, compact ? 14 : 24)
        .padding(.vertical, compact ? 8 : 19)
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
                setupButton
                Spacer(minLength: 0)
                sounds
            }
            if studio.sensor {
                Image(systemName: "iphone.radiowaves.left.and.right")
                    .foregroundStyle(Color.ember).help(studio.linkStatus).accessibilityLabel(studio.linkStatus)
            }
            Button {
                studio.panel = .sound
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 16, weight: .medium))
                    if !compact { Text("Mix").font(.system(size: 14, weight: .medium)) }
                }
                .padding(.horizontal, compact ? 0 : 13).frame(minWidth: 44, minHeight: compact ? 44 : 38)
                .background(Color.shell, in: Capsule())
            }.buttonStyle(PressStyle()).accessibilityLabel("Edit kit, samples and zone calibration").help(
                "Sound & feel")
            Button {
                studio.panel = .settings
            } label: {
                Image(systemName: "gearshape").font(.system(size: 18, weight: .medium))
                    .frame(width: compact ? 44 : 38, height: compact ? 44 : 38)
                    .background(Color.shell, in: Circle())
            }.buttonStyle(PressStyle()).accessibilityLabel("Audio, camera and sensor settings").help(
                "Studio settings")
        }
    }

    private var setupButton: some View {
        Button {
            studio.panel = .setup
        } label: {
            HStack(spacing: compact ? 5 : 8) {
                Image(systemName: studio.setup.name == "Couch" ? "sofa" : "square.stack.3d.up")
                    .font(.system(size: compact ? 15 : 17, weight: .medium))
                Text(studio.setup.name).font(.system(size: compact ? 14 : 15, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.76)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(
                    .secondary)
            }
            .frame(maxWidth: compact ? 110 : 150, minHeight: 44, alignment: .leading).fixedSize(
                horizontal: false, vertical: true
            )
            .contentShape(Rectangle())
        }.buttonStyle(PressStyle()).disabled(studio.guiding).help("Switch or manage setups")
    }

    @ViewBuilder private var sounds: some View {
        if studio.setup.sounds.count <= 3 {
            HStack(spacing: 2) {
                ForEach(studio.setup.sounds.indices, id: \.self) { i in
                    let active = studio.setup.activeSound == i
                    let name = studio.setup.sounds[i].name
                    Button {
                        studio.setup.activeSound = i
                    } label: {
                        Text(name)
                            .font(.system(size: compact ? 13 : 14, weight: active ? .semibold : .medium))
                            .lineLimit(1).minimumScaleFactor(0.72)
                            .padding(.horizontal, compact ? 5 : 10)
                            .frame(maxWidth: .infinity, minHeight: compact ? 38 : 32)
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
                }
            }
            .padding(4).frame(maxWidth: compact ? .infinity : 316)
            .background(.black.opacity(0.4), in: Capsule()).overlay(Capsule().strokeBorder(.white.opacity(0.08)))
            .accessibilityElement(children: .contain).accessibilityLabel("Sound setting")
        } else {
            Menu {
                Picker("Sound setting", selection: $studio.setup.activeSound) {
                    ForEach(studio.setup.sounds.indices, id: \.self) { i in
                        Text(studio.setup.sounds[i].name).tag(i)
                    }
                }
            } label: {
                Label(studio.setup.sound.name, systemImage: "music.note.list").lineLimit(1)
            }.menuStyle(.button)
        }
    }

    private var meter: some View {
        HStack(spacing: compact ? 11 : 16) {
            if let hit = studio.history.last {
                HStack(spacing: 8) {
                    Circle().fill(hit.instrument.tint).frame(width: 7, height: 7)
                    Text(hit.name).font(.system(size: compact ? 13 : 14, weight: .semibold)).lineLimit(1)
                    Text("\(hit.velocity)").font(
                        .system(size: compact ? 14 : 16, weight: .bold, design: .rounded)
                    )
                    .monospacedDigit().foregroundStyle(hit.instrument.tint)
                }.accessibilityElement(children: .ignore).accessibilityLabel(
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
            }.frame(minWidth: 40, idealWidth: 120, maxWidth: .infinity).frame(height: 30).accessibilityHidden(
                true)
            if let latency = studio.latency {
                telemetry("waveform", String(format: "DSP %.1f ms", latency * 1000)).help(
                    "Mic onset to scheduled output buffer. See settings for hardware timing.")
            } else if let age = studio.cameraAge {
                telemetry("camera", String(format: "%.0f ms", age * 1000)).help("Camera frame age")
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
        }.font(.system(size: 12, weight: .semibold))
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
            } else {
                Button("Add zone", systemImage: "plus") { studio.drawing = true }
                Spacer()
                Button(studio.zone.name, systemImage: "pencil") { studio.panel = .sound }.lineLimit(1)
            }
        }.buttonStyle(.bordered).frame(minHeight: 34)
    }
    private var transport: some View {
        HStack(spacing: compact ? 8 : 10) {
            Button {
                if studio.calibrating { studio.calibrate() } else { studio.toggleLive() }
            } label: {
                Label(
                    studio.calibrating ? "Cancel" : studio.live ? "Stop" : "Go live",
                    systemImage: studio.live ? "stop.fill" : "video.fill"
                )
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(.black.opacity(0.86))
                .frame(minWidth: compact ? 126 : 150, minHeight: 48)
                .background(Color.ember.gradient, in: Capsule()).overlay(
                    Capsule().strokeBorder(.white.opacity(0.14)))
            }.buttonStyle(PressStyle()).keyboardShortcut(.space, modifiers: [])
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
                if !compact { Text(text).font(.system(size: 14, weight: .medium)) }
            }.foregroundStyle(active ? Color.ember : Color.primary)
                .padding(.horizontal, compact ? 0 : 17).frame(minWidth: 48, minHeight: 48)
                .background(Color.shell, in: Capsule())
        }.buttonStyle(PressStyle()).accessibilityLabel(text).help(text)
    }
}
