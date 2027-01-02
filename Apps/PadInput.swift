import CouchDrumsCore
import SwiftUI

extension PadDynamics {
    var symbol: String {
        switch self {
        case .fixed: "equal"
        case .height: "arrow.up"
        case .center: "scope"
        }
    }

    var hint: String {
        switch self {
        case .fixed: "Every tap plays at velocity 100."
        case .height: "Tap higher for a louder hit, lower for a softer one."
        case .center: "Tap the center for an accent or the edge for a soft hit."
        }
    }
}

/// The meter is also the entry point while playing. Keep the icon visible
/// even in the narrow transport column beside a landscape kit.
struct DynamicsMenu: View {
    @ObservedObject var studio: Studio
    let narrow: Bool
    var body: some View {
        let mode = studio.preferences.padResponse
        let badge = HStack(spacing: 5) {
            Image(systemName: mode.symbol)
            if !narrow {
                Text(mode.rawValue)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(mode == .fixed ? Color.white.opacity(0.8) : .ember)
        .padding(.horizontal, 11).frame(height: 28)
        .background(.white.opacity(0.075), in: Capsule())
        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        Group {
            if studio.preview {
                badge
            } else {
                Menu {
                    Picker("Pad velocity", selection: $studio.preferences.padResponse) {
                        Label("Fixed · 100", systemImage: PadDynamics.fixed.symbol).tag(PadDynamics.fixed)
                        Label("Height · louder at the top", systemImage: PadDynamics.height.symbol).tag(PadDynamics.height)
                        Label("Center · softer at the edges", systemImage: PadDynamics.center.symbol).tag(PadDynamics.center)
                    }
                } label: { badge }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            }
        }
        .fixedSize().accessibilityLabel("Pad velocity").accessibilityValue(mode.rawValue)
        .accessibilityHint(mode.hint).help("Pad velocity. " + mode.hint)
    }
}

/// A small raised scale on the rim. The outline shows the selected curve
/// and the bright portion shows the strength of the most recent stroke.
struct DynamicsMark: View {
    let response: PadDynamics
    let tint: Color
    let level: Int?
    var body: some View {
        Canvas { context, size in
            let ink = Color.white.opacity(0.32)
            let strength = Double(level ?? 0) / Double(PadDynamics.accent)
            if response == .height {
                for i in 0..<6 {
                    let width = 4 + 1.7 * Double(i)
                    let y = size.height - 2 - Double(i) * (size.height - 4) / 5
                    let rect = CGRect(x: size.width - width, y: y - 1, width: width, height: 2)
                    let active = strength >= Double(i + 1) / 6
                    context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(active ? tint : ink))
                }
            } else {
                for i in 0..<3 {
                    let d = 14 - Double(i) * 5
                    let rect = CGRect(x: (size.width - d) / 2, y: (size.height - d) / 2, width: d, height: d)
                    let color = strength > Double(i) / 3 ? tint : ink
                    context.stroke(Path(ellipseIn: rect), with: .color(color), lineWidth: 1.3)
                }
            }
        }.accessibilityHidden(true)
    }
}

#if os(iOS)
import UIKit

/// A SwiftUI long press has a single pressed state. Here two fingers may
/// strike even the same pad before the first finger has lifted.
struct FingerSurface: UIViewRepresentable {
    @Binding var down: Bool
    let response: PadDynamics
    let play: (Int) -> Void

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.isMultipleTouchEnabled = true
        view.isAccessibilityElement = false
        view.backgroundColor = .clear
        return view
    }
    func updateUIView(_ uiView: Surface, context: Context) {
        uiView.input = self
    }

    final class Surface: UIView {
        var input: FingerSurface?
        private var fingers = Set<ObjectIdentifier>()

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let input, bounds.width > 0, bounds.height > 0 else { return }
            for touch in touches where fingers.insert(ObjectIdentifier(touch)).inserted {
                let p = touch.location(in: self)
                input.play(input.response.velocity(x: p.x / bounds.width, y: p.y / bounds.height))
            }
            input.down = !fingers.isEmpty
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches) }

        private func finish(_ touches: Set<UITouch>) {
            for touch in touches { fingers.remove(ObjectIdentifier(touch)) }
            input?.down = !fingers.isEmpty
        }
    }
}
#else
/// Shortcut modifiers are separate menu commands so macOS can display and
/// route them normally. Never intercept typing in an editor or setup sheet.
struct PadCommands: Commands {
    @ObservedObject var studio: Studio

    private var canOpen: Bool { studio.panel == nil }
    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { studio.panel = .settings }.keyboardShortcut(",").disabled(!canOpen || studio.lockSettings)
        }
        CommandMenu("Pads") {
            Button("Setups…") { studio.panel = .setup }.keyboardShortcut("o").disabled(!canOpen || studio.lockMix)
            Button("Sounds…") { studio.panel = .sound }.keyboardShortcut("k").disabled(!canOpen || studio.lockMix)
            Divider()
            velocityKeys("Soft hits", velocity: PadDynamics.soft, modifier: .option)
            velocityKeys("Accents", velocity: PadDynamics.accent, modifier: .shift)
        }
    }

    private func velocityKeys(_ title: String, velocity: Int, modifier: EventModifiers) -> some View {
        let indices = Array(studio.setup.padOrder.prefix(PadBank.keys.count))
        return Menu(title) {
            ForEach(indices.indices, id: \.self) { slot in
                let index = indices[slot]
                Button(studio.setup.zones[index].name) { studio.tap(index, velocity: velocity) }
                    .keyboardShortcut(KeyEquivalent(Character(PadBank.keys[slot])), modifiers: modifier)
            }
        }
        .disabled(studio.panel != nil || studio.busy || studio.editing || (studio.live && studio.videoReady))
    }
}
#endif
