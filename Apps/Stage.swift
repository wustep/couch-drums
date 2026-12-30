import AVFoundation
import CouchDrumsCore
import SwiftUI

struct PadBank: View {
    @ObservedObject var studio: Studio
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var layout: [Int] {
        let order: [Instrument] = [
            .crash1, .ride, .crash2, .hiHat, .rackTom, .floorTom, .leftKick, .snare, .rightKick,
        ]
        return studio.setup.zones.indices.sorted {
            let a = order.firstIndex(of: studio.setup.zones[$0].instrument) ?? 0
            let b = order.firstIndex(of: studio.setup.zones[$1].instrument) ?? 0
            return a == b ? $0 < $1 : a < b
        }
    }
    var body: some View {
        GeometryReader { proxy in
            let gap: CGFloat = proxy.size.width > 600 ? 12 : 7
            let rows = max(1, min(3, (layout.count + 2) / 3))
            let height = max(96, (proxy.size.height - gap * CGFloat(rows - 1)) / CGFloat(rows))
            if layout.count <= 9 && proxy.size.height >= CGFloat(rows) * 96 + CGFloat(rows - 1) * gap {
                grid(gap: gap, height: height)
            } else {
                ScrollView { grid(gap: gap, height: height) }.scrollIndicators(.hidden)
            }
        }
    }
    private func grid(gap: CGFloat, height: CGFloat) -> some View {
        let indices = layout
        return VStack(spacing: gap) {
            ForEach(0..<((indices.count + 2) / 3), id: \.self) { row in
                HStack(spacing: gap) {
                    ForEach(Array(indices.dropFirst(row * 3).prefix(3)), id: \.self) { index in
                        let zone = studio.setup.zones[index]
                        Pad(
                            zone: zone, instrument: studio.setup.sound.mix(for: zone).instrument,
                            last: studio.history.last { $0.zone == zone.id }?.id
                        ) { studio.tap(index) }
                        .frame(height: height)
                        .contextMenu { Button("Edit \(zone.name)") { studio.select(index) } }
                    }
                }
            }
        }
    }
}

private struct Pad: View {
    let zone: Zone, instrument: Instrument, last: UUID?, play: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var down = false
    @State private var lit = false
    var body: some View {
        GeometryReader { proxy in
            let big = proxy.size.width > 190
            let shape = RoundedRectangle(cornerRadius: big ? 18 : 14, style: .continuous)
            ZStack {
                shape.fill(
                    LinearGradient(
                        colors: [.white.opacity(0.106), .white.opacity(0.045)],
                        startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(.white.opacity(0.07), lineWidth: 1)
                shape.fill(instrument.tint.opacity(lit || down ? 0.32 : 0))
                shape.strokeBorder(instrument.tint.opacity(lit || down ? 0.85 : 0), lineWidth: 1.5)
                VStack(spacing: 4) {
                    DrumFace(instrument: instrument)
                        .padding(.horizontal, 12).padding(.top, big ? 8 : 11)
                    Text(zone.name).font(.system(size: big ? 14 : 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.88)).lineLimit(1).minimumScaleFactor(0.74)
                        .padding(.horizontal, 6).padding(.bottom, big ? 14 : 12)
                }
            }
            .scaleEffect(down && !reduce ? 0.981 : 1)
            .animation(reduce ? nil : .easeOut(duration: 0.075), value: down)
            .contentShape(shape)
            .onLongPressGesture(
                minimumDuration: .infinity, maximumDistance: 36,
                pressing: { pressed in
                    if pressed && !down { play() }
                    down = pressed
                }, perform: {}
            )
            .accessibilityElement(children: .ignore).accessibilityLabel(zone.name)
            .accessibilityAddTraits(.isButton).accessibilityAction { play() }
            .task(id: last) {
                guard last != nil else { return }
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
            let scale = min(size.width / 148, size.height / 108)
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
            disk(124, 58, 17, .black.opacity(0.28))
            if instrument.isKick {
                let side = instrument == .leftKick ? -1.0 : 1.0
                context.scaleBy(x: side, y: 1)
                context.rotate(by: .degrees(-12))
                let base = CGRect(x: -25, y: -26, width: 50, height: 80)
                context.fill(Path(roundedRect: base, cornerRadius: 19), with: .color(.black.opacity(0.65)))
                context.fill(
                    Path(roundedRect: base.offsetBy(dx: 0, dy: -5), cornerRadius: 19),
                    with: .linearGradient(
                        Gradient(colors: [color.opacity(0.85), color.opacity(0.38)]),
                        startPoint: .init(x: -24, y: -25), endPoint: .init(x: 25, y: 46)))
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
                disk(8, 8, -12, .black.opacity(0.65))
            } else if [.crash1, .crash2, .hiHat, .ride].contains(instrument) {
                context.rotate(by: .degrees(instrument == .crash1 ? 10 : instrument == .crash2 ? -10 : 0))
                let w = instrument == .hiHat ? 106.0 : 132.0
                if instrument == .hiHat {
                    disk(w, 60, 11, color.opacity(0.68))
                    disk(w, 60, 8, .black.opacity(0.8))
                }
                disk(w, 64, 3, Color(red: 0.51, green: 0.31, blue: 0.12))
                let sheen: [Color] = [color, .brown, color, .yellow.opacity(0.5), color, .brown, color]
                context.fill(
                    oval(w, 64), with: .conicGradient(Gradient(colors: sheen), center: .zero, angle: .degrees(40))
                )
                for j in stride(from: 3.0, to: 39.0, by: 3.5) {
                    rim(w - j, 64 - j * 64 / w, 0, .black.opacity(0.17), 0.75)
                }
                rim(w, 64, 0, .white.opacity(0.48), 1)
                disk(39, 21, -5, color.opacity(0.8))
                rim(40, 21, -5, .white.opacity(0.35), 1)
                disk(15, 9, -9, .black.opacity(0.72))
                context.fill(
                    Path(roundedRect: CGRect(x: -2, y: -23, width: 4, height: 13), cornerRadius: 2),
                    with: .color(.white.opacity(0.74)))
            } else {
                let w = instrument == .rackTom ? 103.0 : 120.0
                let depth = instrument == .snare ? 16.0 : 31.0
                for j in stride(from: depth / 2, through: -depth / 2, by: -1) {
                    disk(w, 61, j, color.opacity(0.45))
                }
                rim(w, 61, depth / 2, .white.opacity(0.34), 2)
                for n in -2...2 {
                    let x = Double(n) * w / 5.0
                    let y = sqrt(1 - pow(x / (w / 2), 2)) * 30 - depth / 2
                    context.fill(
                        Path(roundedRect: CGRect(x: x - 2, y: y, width: 4, height: depth), cornerRadius: 2),
                        with: .color(.black.opacity(0.55)))
                    context.fill(
                        Path(
                            roundedRect: CGRect(x: x - 1, y: y + 2, width: 2, height: depth * 0.6),
                            cornerRadius: 1), with: .color(.white.opacity(0.62)))
                }
                let y = -depth / 2
                disk(w, 61, y, .black)
                rim(w, 61, y, color, 3)
                context.fill(
                    oval(w - 9, 53, y),
                    with: .linearGradient(
                        Gradient(colors: [color.opacity(0.92), color.opacity(0.52)]),
                        startPoint: .init(x: -30, y: y - 30), endPoint: .init(x: 30, y: y + 28)))
                rim(w - 16, 47, y, .white.opacity(0.3), 1)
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
            let width = min(proxy.size.width, proxy.size.height * studio.aspect)
            let height = width / studio.aspect
            let size = CGSize(width: width, height: height)
            ZStack {
                Color.black.opacity(0.6)
                if studio.videoReady {
                    Preview(session: studio.camera.session).allowsHitTesting(false)
                } else if studio.live {
                    ProgressView()
                }
                TimelineView(.animation(minimumInterval: reduce ? 0.08 : 1 / 60)) { _ in
                    Canvas { ctx, size in draw(&ctx, size: size) }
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
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }
    private func draw(_ ctx: inout GraphicsContext, size: CGSize) {
        func xy(_ p: Point) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }
        func handle(_ p: Point, _ color: Color) {
            let v = xy(p)
            let dot = Path(ellipseIn: CGRect(x: v.x - 5, y: v.y - 5, width: 10, height: 10))
            ctx.fill(dot, with: .color(color))
            ctx.stroke(dot, with: .color(.black), lineWidth: 1.3)
        }
        let zones = studio.editing ? studio.setup.zones : studio.anchored
        let now = CMClockGetTime(CMClockGetHostTimeClock()).seconds
        for (index, zone) in zones.enumerated() {
            let selected = studio.editing && studio.selected == index
            let age = now - (studio.history.last { $0.zone == zone.id }?.time ?? -1)
            let light = reduce ? (age < 0.14 ? 1.0 : 0.0) : max(0, 1 - age / 0.22)
            var polygon = Path()
            polygon.addLines(zone.points.map(xy))
            polygon.closeSubpath()
            let tint = zone.instrument.tint
            ctx.fill(polygon, with: .color(tint.opacity(0.18 + 0.62 * light)), style: FillStyle(eoFill: true))
            ctx.stroke(polygon, with: .color(selected ? .white : tint), lineWidth: selected ? 3 : 1.7)
            if selected { zone.points.forEach { handle($0, .white) } }
            let center = xy(zone.center)
            let title = Text(zone.name).font(.system(size: size.width < 520 ? 9 : 12, weight: .bold))
                .foregroundColor(.white)
            let label = ctx.resolve(title)
            let measured = label.measure(in: CGSize(width: 110, height: 30))
            let box = CGRect(
                x: center.x - measured.width / 2 - 4, y: center.y - measured.height / 2 - 2,
                width: measured.width + 8, height: measured.height + 4)
            ctx.fill(Path(roundedRect: box, cornerRadius: 5), with: .color(.black.opacity(0.65)))
            ctx.draw(label, at: center)
        }
        if studio.drawing {
            var path = Path()
            path.addLines(studio.vertices.map(xy))
            ctx.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
            studio.vertices.forEach { handle($0, .ember) }
        }
    }
    private func gesture(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0).onChanged { drag in
            guard !studio.drawing else { return }
            let p = Point(drag.startLocation.x / size.width, drag.startLocation.y / size.height)
            let zones = studio.editing ? studio.setup.zones : studio.anchored
            if dragging == nil {
                let active = studio.selected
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
            if studio.editing, let move = dragging {
                let delta = Point(drag.translation.width / size.width, drag.translation.height / size.height)
                studio.setup.zones[move.index].points = move.points.enumerated().map { i, point in
                    move.vertex == nil || move.vertex == i ? (point + delta).clipped : point
                }
            }
        }.onEnded { drag in
            if studio.drawing {
                studio.vertices.append(Point(drag.location.x / size.width, drag.location.y / size.height).clipped)
            }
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
    let session: AVCaptureSession
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.layer = previewLayer(session)
        view.wantsLayer = true
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}
#else
private final class CameraView: UIView {
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.sublayers?.first?.frame = bounds
    }
}
private struct Preview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> CameraView {
        let view = CameraView()
        view.layer.addSublayer(previewLayer(session))
        return view
    }
    func updateUIView(_ view: CameraView, context: Context) {}
}
#endif
