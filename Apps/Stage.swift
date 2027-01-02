import AVFoundation
import CouchDrumsCore
import SwiftUI

struct PadBank: View {
    @ObservedObject var studio: Studio
    let compact: Bool
    var mini = false
    static let keys = Array("qweasdzxc").map(String.init)
    private var layout: [Int] { studio.setup.padOrder }
    var body: some View {
        GeometryReader { proxy in
            let gap: CGFloat = proxy.size.width > 600 ? 12 : 8
            let rows = max(1, min(3, (layout.count + 2) / 3))
            let minimum: CGFloat = mini ? 46 : compact && layout.count <= 9 ? 60 : 96
            let height = max(minimum, (proxy.size.height - gap * CGFloat(rows - 1)) / CGFloat(rows))
            if layout.count <= 9 && proxy.size.height >= CGFloat(rows) * minimum + CGFloat(rows - 1) * gap {
                grid(gap: gap, height: height)
            } else {
                ScrollView { grid(gap: gap, height: height) }.scrollIndicators(.hidden)
            }
        }
    }
    private func grid(gap: CGFloat, height: CGFloat) -> some View {
        let indices = layout
        // While the guide is open, mark the pad it asks for and not the last one played.
        let guided = studio.guideTarget
        return VStack(spacing: gap) {
            ForEach(0..<((indices.count + 2) / 3), id: \.self) { row in
                HStack(spacing: gap) {
                    ForEach(Array(indices.dropFirst(row * 3).prefix(3)), id: \.self) { index in
                        let zone = studio.setup.zones[index]
                        Pad(
                            zone: zone, instrument: studio.setup.sound.mix(for: zone).instrument,
                            last: studio.history.last { $0.zone == zone.id },
                            latest: guided.map { $0 == index } ?? (studio.history.last?.zone == zone.id),
                            dynamics: studio.preferences.padResponse, edit: { studio.select(index) },
                            key: compact
                                ? nil
                                : indices.firstIndex(of: index).flatMap {
                                    Self.keys.indices.contains($0) ? Self.keys[$0] : nil
                                }
                        ) { velocity in studio.tap(index, velocity: velocity) }
                        .frame(height: height)
                        .contextMenu { Button("Edit \(zone.name)") { studio.select(index) } }
                    }
                }
            }
        }
    }
}

private struct Pad: View {
    let zone: Zone, instrument: Instrument
    let last: Studio.Flash?
    let latest: Bool
    let dynamics: PadDynamics
    let edit: () -> Void
    let key: String?
    let play: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var down = false
    #if os(macOS)
    @GestureState private var pressing = false
    #endif
    @State private var lit = false

    var body: some View {
        GeometryReader { proxy in
            let big = proxy.size.width > 190
            let shape = RoundedRectangle(cornerRadius: big ? 21 : 17, style: .continuous)
            let ink = instrument.tint
            let accent = lit || down
            let level = Double(last?.velocity ?? 0) / 127
            ZStack {
                shape.fill(Color(red: 0.117, green: 0.123, blue: 0.144))
                    .shadow(color: .black.opacity(0.4), radius: 3, y: 3)
                shape.fill(
                    LinearGradient(
                        colors: [.white.opacity(0.08), .white.opacity(0.012)],
                        startPoint: .top, endPoint: .bottom))
                shape.fill(
                    RadialGradient(
                        colors: [ink.opacity(accent ? 0.42 : latest ? 0.19 : 0.075), ink.opacity(0)],
                        center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0,
                        endRadius: min(proxy.size.height, proxy.size.width) * 0.95))
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.18), .white.opacity(0.044)],
                        startPoint: .top, endPoint: .bottom), lineWidth: 1)
                shape.fill(ink.opacity(accent ? 0.08 + 0.18 * level : 0))
                shape.strokeBorder(ink.opacity(accent ? 1 : latest ? 0.72 : 0), lineWidth: accent ? 2.5 : 1.5)
                if proxy.size.height > 66 {
                    DrumFace(instrument: instrument)
                        .padding(.horizontal, big ? 25 : 4)
                        .padding(.top, big ? 6 : 10)
                        .padding(.bottom, big ? 27 : 25)
                        .scaleEffect(accent && !reduce ? 0.955 : 1)
                }
                VStack(spacing: 0) {
                    Spacer()
                    Text(zone.name).font(.system(size: big ? 15 : 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(latest ? ink : .white.opacity(0.92))
                        .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 6)
                        .padding(.bottom, proxy.size.height > 66 ? (big ? 13 : 10) : (proxy.size.height - 15) / 2)
                }
                if dynamics != .fixed && proxy.size.height >= (proxy.size.width < 160 ? 120 : 82) {
                    let narrow = proxy.size.width < 160
                    DynamicsMark(response: dynamics, tint: ink, level: latest || lit ? last?.velocity : nil)
                        .frame(width: 15, height: narrow ? 21 : 32)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: narrow ? .topTrailing : .trailing)
                        .padding(.top, narrow ? 10 : 0)
                        .padding(.trailing, big ? 13 : 10).allowsHitTesting(false)
                }
                if latest || accent {
                    VStack {
                        Spacer()
                        Capsule().fill(ink).frame(
                            width: max(12, proxy.size.width * (big ? 0.18 : 0.32) * (down ? 1 : level)), height: 3
                        )
                        .shadow(color: ink.opacity(0.65), radius: 5)
                    }.padding(.bottom, 5)
                }
            }
            .scaleEffect(down && !reduce ? 0.981 : 1)
            .animation(reduce ? nil : .easeOut(duration: 0.075), value: down)
            .contentShape(shape)
            #if os(iOS)
            .overlay {
                FingerSurface(down: $down, response: dynamics, play: play)
                    .clipShape(shape).accessibilityHidden(true)
            }
            #else
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($pressing) { _, active, _ in active = true }
                    .onChanged { value in
                        guard !down else { return }
                        down = true
                        play(dynamics.velocity(
                            x: value.startLocation.x / max(1, proxy.size.width),
                            y: value.startLocation.y / max(1, proxy.size.height)))
                    }
                    .onEnded { _ in down = false }
            )
            .onChange(of: pressing) { _, pressed in if !pressed { down = false } }
            #endif
            .overlay(alignment: .topLeading) {
                #if os(macOS)
                if let key, let char = key.first {
                    Button { play(PadDynamics.normal) } label: {
                        Text(key.uppercased()).font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.6)).frame(width: 23, height: 22)
                            .background(.black.opacity(0.19), in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.12)))
                    }
                    .buttonStyle(PressStyle()).keyboardShortcut(KeyEquivalent(char), modifiers: [])
                    .padding(13).help("Play \(zone.name) (\(key.uppercased()))")
                }
                #endif
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(zone.name)
            .accessibilityAddTraits(.isButton).accessibilityAction { play(PadDynamics.normal) }
            .accessibilityAction(named: "Play softly") { play(PadDynamics.soft) }
            .accessibilityAction(named: "Play accent") { play(PadDynamics.accent) }
            .accessibilityAction(named: "Edit pad") { edit() }
            .task(id: last?.id) {
                guard let last, CMClockGetTime(CMClockGetHostTimeClock()).seconds - last.time < 0.15 else {
                    return
                }
                lit = true
                do { try await Task.sleep(for: .milliseconds(85)) } catch { return }
                withAnimation(reduce ? nil : .easeOut(duration: 0.15)) { lit = false }
            }
        }
    }
}

/// Each pad is drawn from concentric machined surfaces. The same shapes scale
/// down to narrow phone widths without loading bitmap assets.
private struct DrumFace: View {
    let instrument: Instrument
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 142, size.height / 108)
            guard scale > 0 else { return }
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            let color = instrument.tint
            func oval(_ w: Double, _ h: Double, _ y: Double = 0) -> Path {
                Path(ellipseIn: CGRect(x: -w / 2, y: y - h / 2, width: w, height: h))
            }
            func disk(_ w: Double, _ h: Double, _ y: Double, _ shade: Color) {
                context.fill(oval(w, h, y), with: .color(shade))
            }
            func rim(_ w: Double, _ h: Double, _ y: Double, _ shade: Color, _ width: Double) {
                context.stroke(oval(w, h, y), with: .color(shade), lineWidth: width)
            }
            for layer in 0..<5 {
                let d = Double(layer)
                disk(102 + 6 * d, 40 + 5 * d, 20, .black.opacity(0.08))
            }
            let chrome = Gradient(colors: [.white.opacity(0.96), .gray, .white.opacity(0.84), .gray, .white])
            func metal(_ rect: CGRect, radius: Double) {
                context.fill(
                    Path(roundedRect: rect, cornerRadius: radius),
                    with: .linearGradient(
                        chrome, startPoint: .init(x: rect.minX, y: rect.minY),
                        endPoint: .init(x: rect.maxX, y: rect.minY)))
            }
            if instrument.isKick {
                let side = instrument == .leftKick ? -1.0 : 1.0
                context.scaleBy(x: side * 0.89, y: 0.89)
                context.rotate(by: .degrees(-15))
                let base = CGRect(x: -25, y: -26, width: 50, height: 80)
                context.fill(Path(roundedRect: base, cornerRadius: 19), with: .color(.black.opacity(0.65)))
                context.fill(
                    Path(roundedRect: base.offsetBy(dx: 0, dy: -5), cornerRadius: 19),
                    with: .linearGradient(
                        Gradient(colors: [color.opacity(0.85), color.opacity(0.38)]),
                        startPoint: .init(x: -24, y: -25), endPoint: .init(x: 25, y: 46)))
                context.stroke(
                    Path(roundedRect: base.offsetBy(dx: 0, dy: -5).insetBy(dx: 2, dy: 2), cornerRadius: 17),
                    with: .color(.white.opacity(0.46)), lineWidth: 0.9)
                for j in 0..<7 {
                    context.fill(
                        Path(roundedRect: CGRect(x: -15, y: -13 + 7 * j, width: 30, height: 2), cornerRadius: 1),
                        with: .color(.black.opacity(0.42)))
                }
                context.fill(
                    Path(roundedRect: CGRect(x: -2, y: -46, width: 4, height: 36), cornerRadius: 2),
                    with: .color(Color.white.opacity(0.63)))
                context.fill(
                    Path(roundedRect: CGRect(x: -13, y: -52, width: 26, height: 17), cornerRadius: 6),
                    with: .color(color))
                metal(CGRect(x: -14, y: 35, width: 28, height: 4), radius: 2)
                metal(CGRect(x: -16, y: -18, width: 32, height: 4), radius: 2)
                disk(8, 8, -15, .black.opacity(0.65))
                disk(4, 4, -15, .white.opacity(0.7))
                for i in [-1.0, 1.0] {
                    context.fill(
                        Path(ellipseIn: CGRect(x: i * 10 - 2, y: 41, width: 4, height: 4)),
                        with: .color(.white.opacity(0.7)))
                }
            } else if [.crash1, .crash2, .hiHat, .ride].contains(instrument) {
                context.rotate(by: .degrees(instrument == .crash1 ? 10 : instrument == .crash2 ? -10 : 0))
                let w = instrument == .hiHat ? 108.0 : instrument == .ride ? 136.0 : 126.0
                if instrument == .hiHat {
                    disk(w, 60, 11, color.opacity(0.68))
                    disk(w, 60, 8, .black.opacity(0.8))
                }
                disk(w, 64, 3, Color(red: 0.51, green: 0.31, blue: 0.12))
                let gold = Color(red: 0.67, green: 0.39, blue: 0.13)
                let pearl = Color(red: 1, green: 0.91, blue: 0.67)
                let bronze = Color(red: 0.5, green: 0.27, blue: 0.09)
                let sheen: [Color] = [
                    gold, color, pearl, color, bronze, color, pearl, gold, color, bronze, color, pearl, gold,
                ]
                context.fill(
                    oval(w, 64), with: .conicGradient(Gradient(colors: sheen), center: .zero, angle: .degrees(40))
                )
                for j in stride(from: 3.0, to: w - 35, by: 2.8) {
                    rim(w - j, 64 - j * 64 / w, 0, .black.opacity(0.16), 0.6)
                }
                rim(w, 64, 0, .white.opacity(0.48), 1)
                context.fill(
                    oval(39, 21, -5),
                    with: .linearGradient(
                        Gradient(colors: [pearl, color, gold]), startPoint: .init(x: -8, y: -15),
                        endPoint: .init(x: 10, y: 2)))
                rim(40, 21, -5, .white.opacity(0.35), 1)
                disk(15, 9, -9, .black.opacity(0.72))
                metal(CGRect(x: -6, y: -21, width: 12, height: 3), radius: 1.5)
                context.fill(
                    Path(roundedRect: CGRect(x: -2, y: -23, width: 4, height: 13), cornerRadius: 2),
                    with: .color(.white.opacity(0.74)))
            } else {
                let w = instrument == .rackTom ? 103.0 : 120.0
                let depth = instrument == .snare ? 20.0 : instrument == .rackTom ? 27.0 : 34.0
                for j in stride(from: depth / 2, through: -depth / 2, by: -1) {
                    disk(w, 61, j, color.opacity(0.45))
                }
                rim(w, 61, depth / 2 + 1, .black.opacity(0.8), 3)
                rim(w, 61, depth / 2, .white.opacity(0.7), 2)
                rim(w, 61, depth / 2 - 3, .black.opacity(0.4), 1)
                for n in -2...2 {
                    let x = Double(n) * w / 5.0
                    let y = sqrt(1 - pow(x / (w / 2), 2)) * 30 - depth / 2
                    context.fill(
                        Path(roundedRect: CGRect(x: x - 2, y: y, width: 4, height: depth), cornerRadius: 2),
                        with: .color(.black.opacity(0.55)))
                    metal(CGRect(x: x - 2.5, y: y + 2, width: 5, height: depth - 4), radius: 1.5)
                    metal(CGRect(x: x - 3.3, y: y + depth - 6, width: 6.6, height: 4), radius: 1)
                }
                let y = -depth / 2
                disk(w, 61, y, .black)
                rim(w, 61, y, .white.opacity(0.85), 3)
                rim(w - 4, 58, y, color, 1.5)
                context.fill(
                    oval(w - 9, 53, y),
                    with: .linearGradient(
                        Gradient(colors: [color, color.opacity(0.82), color.opacity(0.53)]),
                        startPoint: .init(x: -30, y: y - 30), endPoint: .init(x: 30, y: y + 28)))
                rim(w - 16, 47, y, .white.opacity(0.3), 1)
                rim(w - 20, 45, y, .black.opacity(0.13), 0.8)
                rim(w - 30, 40, y, .white.opacity(0.12), 0.7)
                for n in 0..<8 {
                    let a = Double(n) * Double.pi / 4
                    context.fill(
                        Path(
                            ellipseIn: CGRect(x: cos(a) * w / 2 - 2, y: y + sin(a) * 30 - 2, width: 4, height: 4)),
                        with: .color(.white.opacity(0.72)))
                }
            }
        }.accessibilityHidden(true)
    }
}

struct LiveStage: View {
    @ObservedObject var studio: Studio
    @State private var dragging: (index: Int, vertex: Int?, points: [Point])?
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        GeometryReader { proxy in
            let box = CameraViewport(
                width: proxy.size.width, height: proxy.size.height, aspect: studio.aspect,
                zones: studio.setup.zones, mirrored: studio.preferences.mirrored, editing: studio.editing)
            let size = CGSize(width: box.width, height: box.height)
            ZStack {
                Color.black.opacity(0.6)
                Group {
                    if let image = studio.previewImage {
                        Image(decorative: image, scale: 1).resizable()
                    } else if studio.videoReady {
                        Preview(camera: studio.camera)
                    } else if studio.live {
                        ProgressView()
                    }
                }
                .scaleEffect(x: studio.preferences.mirrored ? -1 : 1, y: 1)
                .allowsHitTesting(false)
                Group {
                    if let now = studio.snapshotTime {
                        Canvas { ctx, size in draw(&ctx, size: size, now: now) }
                    } else {
                        TimelineView(.animation(minimumInterval: reduce ? 0.08 : 1 / 60)) { _ in
                            Canvas { ctx, size in draw(&ctx, size: size) }
                        }
                    }
                }
                .contentShape(Rectangle())
                .gesture(gesture(size))
                if studio.drawing {
                    VStack {
                        Spacer()
                        Text("Tap each corner").font(.caption.bold()).padding(8).background(
                            .black.opacity(0.72), in: Capsule())
                    }
                    .padding(10).allowsHitTesting(false)
                }
            }
            .frame(width: size.width, height: size.height)
            .offset(x: box.offset, y: 0)
            .frame(width: box.visibleWidth, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.16)))
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }
    func draw(
        _ ctx: inout GraphicsContext, size: CGSize,
        now: Double = CMClockGetTime(CMClockGetHostTimeClock()).seconds
    ) {
        let target = studio.guideTarget ?? studio.promptZone
        // Nothing to hit, so clear the view for the words. A slide still needs the outlines.
        let rest = studio.restPrompt
        defer { if let rest { banner(&ctx, rest, size) } }
        if let rest, !rest.hasPrefix("Slide") { return }
        guard target != nil || studio.preferences.overlays || studio.editing else { return }
        func xy(_ p: Point) -> CGPoint {
            CGPoint(x: p.reflected(studio.preferences.mirrored).x * size.width, y: p.y * size.height)
        }
        func handle(_ p: Point, _ color: Color) {
            let v = xy(p)
            let dot = Path(ellipseIn: CGRect(x: v.x - 5, y: v.y - 5, width: 10, height: 10))
            ctx.fill(dot, with: .color(color))
            ctx.stroke(dot, with: .color(.black), lineWidth: 1.3)
        }
        let zones = studio.editing ? studio.setup.zones : studio.anchored
        var labels = [(center: CGPoint, name: String, color: Color, active: Bool)]()
        var guide: (pad: CGRect, text: String, widest: String, fill: Color, ink: Color)?
        for (index, zone) in zones.enumerated() {
            if let target, target != index { continue }
            let all = studio.editing && studio.movingAll
            let selected = all || studio.editing && studio.selected == index
            let hit = studio.history.last { $0.zone == zone.id }
            let age = now - (hit?.time ?? -1)
            let light = reduce ? (age < 0.14 ? 1.0 : 0.0) : max(0, 1 - age / 0.22)
            let tint = studio.setup.sound.mix(for: zone).instrument.tint
            var polygon = Path()
            polygon.addLines(zone.points.map(xy))
            polygon.closeSubpath()
            // Consecutive cues can keep the same outline. Mark each tap
            // at the pad as well as in the prompt bar.
            let prompted = studio.guideTarget == nil && studio.promptZone == index
            let cue = prompted && studio.tapPrompt
            let impact = target == index ? (cue ? 0.82 : 0.45) : light * (0.45 + 0.55 * Double(hit?.velocity ?? 0) / 127)
            let weight = (selected ? 2.5 : 1.5) + impact * 1.5
            ctx.fill(
                polygon, with: .color(tint.opacity((selected ? 0.28 : 0.12) + 0.66 * impact)),
                style: FillStyle(eoFill: true))
            ctx.stroke(
                polygon, with: .color(.black.opacity(0.68)),
                style: StrokeStyle(lineWidth: weight + 2, lineJoin: .round))
            ctx.stroke(
                polygon, with: .color(selected || light > 0.65 ? .white : tint),
                style: StrokeStyle(lineWidth: weight, lineJoin: .round))
            if selected && !all { zone.points.forEach { handle($0, .white) } }
            if studio.guideTarget == index {
                let name = String(zone.name.prefix(18))
                let text = studio.learningZone != nil ? "\(name) · \(6 - studio.guideTaps) left"
                    : studio.upcomingPad != nil ? "Next: " + name : name
                guide = (polygon.boundingRect, text, text, tint, .black)
                continue
            }
            if prompted {
                // Dark while waiting, bright at the moment to tap. The box is sized for
                // the longer text so it stays still between the two.
                let name = String(studio.checkName(zone.id).prefix(18))
                let tap = studio.prompt.hasPrefix("Tap softly") ? "Tap softly · " : "Tap · "
                guide = (polygon.boundingRect, cue ? tap + name : name,
                    (studio.checkingScrapes ? "Tap softly · " : "Tap · ") + name,
                    cue ? tint : .black.opacity(0.83), cue ? .black : .white)
                continue
            }
            if rest == nil { labels.append((xy(zone.center), String(zone.name.prefix(18)), tint, light > 0.1)) }
        }
        // A single vocabulary at every scale. Lay the labels over all the
        // polygons, then nudge crowded names by the smallest clear offset.
        let small = size.width < 470
        var occupied = [CGRect]()
        for item in labels {
            let text = Text(item.name).font(
                .system(size: small ? 10 : size.width < 760 ? 11 : 13, weight: .bold, design: .rounded)
            )
            .foregroundColor(item.active ? .black : .white)
            let label = ctx.resolve(text)
            let measured = label.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
            let width = measured.width + (small ? 8 : 12)
            let height = measured.height + (small ? 4 : 5)
            func rect(_ x: CGFloat, _ y: CGFloat) -> CGRect {
                CGRect(
                    x: max(1, min(size.width - width - 1, item.center.x + x - width / 2)),
                    y: max(1, min(size.height - height - 1, item.center.y + y - height / 2)),
                    width: width, height: height)
            }
            var box = rect(0, 0)
            let options: [(CGFloat, CGFloat)] = [
                (0, 0), (0, 5), (0, -5), (5, 0), (-5, 0), (0, 10), (0, -10), (0, height + 1), (0, -height - 1),
                (width, 0), (-width, 0),
            ]
            for (x, y) in options {
                let candidate = rect(x, y)
                if !occupied.contains(where: { $0.insetBy(dx: -1.5, dy: -1.5).intersects(candidate) }) {
                    box = candidate
                    break
                }
            }
            occupied.append(box)
            let center = CGPoint(x: box.midX, y: box.midY)
            if !box.contains(item.center) {
                var leader = Path()
                leader.move(to: item.center)
                leader.addLine(to: center)
                ctx.stroke(leader, with: .color(.black.opacity(0.8)), lineWidth: 3)
                ctx.stroke(leader, with: .color(item.color), lineWidth: 1)
            }
            let badge = Path(roundedRect: box, cornerRadius: small ? 4 : 6)
            ctx.fill(badge, with: .color(item.active ? item.color : Color.black.opacity(0.83)))
            ctx.draw(label, at: center)
        }
        if let guide {
            // Only one pad shows during the guide and the checks. Make its cue readable
            // from the couch, and keep it off the pad so the hand stays visible.
            let label = ctx.resolve(bigText(guide.text, size).foregroundColor(guide.ink))
            let text = ctx.resolve(bigText(guide.widest, size))
                .measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
            let box = CGSize(width: text.width + 20, height: text.height + 8)
            let above = guide.pad.minY - box.height - 6
            let origin = CGPoint(
                x: max(6, min(size.width - box.width - 6, guide.pad.midX - box.width / 2)),
                y: above >= 6 ? above : min(size.height - box.height - 6, guide.pad.maxY + 6))
            let badge = CGRect(origin: origin, size: box)
            ctx.fill(Path(roundedRect: badge, cornerRadius: 9), with: .color(guide.fill))
            ctx.draw(label, at: CGPoint(x: badge.midX, y: badge.midY))
        }
        if studio.drawing {
            var path = Path()
            path.addLines(studio.vertices.map(xy))
            ctx.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
            studio.vertices.forEach { handle($0, .ember) }
        }
    }
    private func bigText(_ text: String, _ size: CGSize) -> Text {
        Text(text).font(
            .system(size: max(17, min(34, size.width * 0.045)), weight: .bold, design: .rounded).monospacedDigit())
    }
    private func banner(_ ctx: inout GraphicsContext, _ text: String, _ size: CGSize) {
        let label = ctx.resolve(bigText(text, size).foregroundColor(.white))
        let measured = label.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
        let box = CGRect(x: (size.width - measured.width) / 2 - 12, y: 8,
            width: measured.width + 24, height: measured.height + 10)
        ctx.fill(Path(roundedRect: box, cornerRadius: 10), with: .color(.black.opacity(0.83)))
        ctx.draw(label, at: CGPoint(x: box.midX, y: box.midY))
    }
    private func gesture(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0).onChanged { drag in
            guard !studio.drawing, size.width > 0, size.height > 0 else { return }
            if studio.editing && studio.movingAll {
                studio.moveAll(by: Point(
                    (studio.preferences.mirrored ? -1 : 1) * drag.translation.width / size.width,
                    drag.translation.height / size.height))
                return
            }
            let p = Point(drag.startLocation.x / size.width, drag.startLocation.y / size.height).reflected(
                studio.preferences.mirrored)
            let zones = studio.editing ? studio.setup.zones : studio.anchored
            if dragging == nil {
                let active = studio.selected
                guard zones.indices.contains(active) else { return }
                let vertex = zones[active].points.indices.min { a, b in
                    let u = zones[active].points[a] - p
                    let v = zones[active].points[b] - p
                    return hypot(u.x * size.width, u.y * size.height) < hypot(v.x * size.width, v.y * size.height)
                }
                let near = vertex.flatMap { i -> Int? in
                    let d = zones[active].points[i] - p
                    return hypot(d.x * size.width, d.y * size.height) <= 17 ? i : nil
                }
                guard
                    let index = studio.editing && near != nil
                        ? active : zones.lastIndex(where: { $0.contains(p) })
                else { return }
                dragging = (index, near, zones[index].points)
                if studio.editing { studio.selected = index } else { studio.tap(index) }
            }
            if studio.editing, let move = dragging, studio.setup.zones.indices.contains(move.index) {
                let delta = Point(
                    (studio.preferences.mirrored ? -1 : 1) * drag.translation.width / size.width,
                    drag.translation.height / size.height)
                studio.setup.zones[move.index].points = move.points.enumerated().map { i, point in
                    move.vertex == nil || move.vertex == i ? (point + delta).clipped : point
                }
            }
        }.onEnded { drag in
            if studio.drawing, size.width > 0, size.height > 0 {
                studio.vertices.append(
                    Point(drag.location.x / size.width, drag.location.y / size.height).reflected(
                        studio.preferences.mirrored
                    ).clipped)
            }
            studio.endMoveAll()
            dragging = nil
        }
    }
}

private func previewLayer(_ session: AVCaptureSession) -> AVCaptureVideoPreviewLayer {
    let layer = AVCaptureVideoPreviewLayer(session: session)
    layer.videoGravity = .resize
    if let c = layer.connection {
        if c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = false
        }
        #if os(iOS)
        if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
        #endif
    }
    return layer
}

#if os(macOS)
private struct Preview: NSViewRepresentable {
    let camera: DrumCamera
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.layer = previewLayer(camera.session)
        view.wantsLayer = true
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}
#else
private final class CameraView: UIView {
    private var coordinator: AVCaptureDevice.RotationCoordinator?
    private var observation: NSKeyValueObservation?
    private weak var camera: DrumCamera?
    private var currentID: String?
    private var preview: AVCaptureVideoPreviewLayer?
    func bind(_ camera: DrumCamera) {
        guard let device = (camera.session.inputs.first as? AVCaptureDeviceInput)?.device,
            device.uniqueID != currentID
        else { return }
        self.camera = camera
        currentID = device.uniqueID
        observation = nil
        preview?.removeFromSuperlayer()
        let feed = previewLayer(camera.session)
        preview = feed
        layer.addSublayer(feed)
        let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: feed)
        coordinator = rotation
        observation = rotation.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) {
            [weak self] _, _ in
            DispatchQueue.main.async { self?.align() }
        }
        setNeedsLayout()
    }
    private func align() {
        guard let angle = coordinator?.videoRotationAngleForHorizonLevelPreview,
            let c = preview?.connection, c.isVideoRotationAngleSupported(angle)
        else { return }
        if c.videoRotationAngle != angle { c.videoRotationAngle = angle }
        camera?.rotate(to: angle)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        preview?.frame = bounds
        CATransaction.commit()
        align()
    }
}
private struct Preview: UIViewRepresentable {
    let camera: DrumCamera
    func makeUIView(context: Context) -> CameraView {
        let view = CameraView()
        view.bind(camera)
        return view
    }
    func updateUIView(_ view: CameraView, context: Context) { view.bind(camera) }
}
#endif
