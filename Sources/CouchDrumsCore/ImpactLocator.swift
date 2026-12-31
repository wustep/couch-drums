import Accelerate
import Foundation
import simd

/// A guide-independent distribution over contact locations. No fixed camera
/// coordinates or sound assignments enter the fully convolutional network.
/// See eval/train_contact.py for the signed history planes and training labels.
struct ImpactLocator {
    static let columns = 40, rows = 24
    static let count = columns * rows
    private var frames: [GrayFrame] = []
    private(set) var density: [Float] = []

    init(density: [Float] = []) {
        self.density = density
    }

    mutating func advance(_ frame: GrayFrame, previous: GrayFrame) {
        if let last = frames.last,
            last.time != previous.time || last.width != frame.width
                || last.height != frame.height
        {
            frames.removeAll()
        }
        if frames.isEmpty { frames.append(previous) }
        frames.removeAll { frame.time - $0.time > 0.25 }
        if frames.count > 48 { frames.removeFirst() }
        defer { frames.append(frame) }
        guard let first = frames.first, frame.time - first.time >= 0.16 else {
            density = []
            return
        }
        func pixels(_ age: Double) -> [UInt8] {
            let t = frame.time - age
            return frames.min { abs($0.time - t) < abs($1.time - t) }!.pixels
        }
        let cells = Self.features(
            width: frame.width, height: frame.height, frame.pixels, pixels(1.0 / 30), pixels(0.1), pixels(0.2))
        density = cells.isEmpty ? [] : Self.infer(cells)
    }

    /// Pool each sign separately so adjacent leading and trailing edges of
    /// a moving stick cannot cancel. Normalize a pair by its combined mass.
    static func features(
        width: Int, height: Int, _ a: [UInt8], _ b: [UInt8], _ c: [UInt8], _ d: [UInt8]
    ) -> [SIMD8<Float>] {
        var cells = [SIMD8<Float>](repeating: .zero, count: count)
        for y in 0..<height {
            let row = y * rows / height * columns
            for x in 0..<width {
                let i = y * width + x
                let now = Int32(a[i]), recent = Int32(b[i]), past = Int32(c[i])
                let delta = SIMD4<Int32>(now - recent, now - past, recent - past, past - Int32(d[i]))
                let both = SIMD8<Int32>(lowHalf: delta, highHalf: .zero &- delta)
                let clipped = simd_clamp(both &- 6, .zero, SIMD8(repeating: 80))
                cells[row + x * columns / width] += SIMD8<Float>(clipped)
            }
        }
        let total = cells.reduce(.zero, +)
        guard total.sum() > 0 else { return [] }
        let norm = Float(count) / simd_max(total.lowHalf + total.highHalf, SIMD4(repeating: 1))
        let scale = SIMD8<Float>(lowHalf: norm, highHalf: norm)
        for i in cells.indices { cells[i] = (cells[i] * scale).squareRoot() }
        return cells
    }

    /// Six same-resolution, zero-padded convolutions. Dilation expands the
    /// field of view to 25 × 25 cells without another downsampling step.
    /// Bias includes frozen batch normalization. Scratch is per inference.
    static func infer(_ cells: [SIMD8<Float>]) -> [Float] {
        precondition(cells.count == count)
        let weights = ContactNetworkWeights.values
        var patches = [Float](repeating: 0, count: count * 9 * 32)
        var current = cells.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        var channels = 8
        var offset = 0
        for (out, dilation) in [(32, 1), (32, 1), (32, 2), (32, 3), (32, 4), (16, 1)] {
            let pitch = (columns + 2 * dilation) * channels
            var padded = [Float](repeating: 0, count: (rows + 2 * dilation) * pitch)
            let stride = 9 * channels
            var next = [Float](repeating: 0, count: count * out)
            padded.withUnsafeMutableBufferPointer { pad in
                vDSP_mmov(
                    current, pad.baseAddress! + dilation * (pitch + channels), vDSP_Length(columns * channels),
                    vDSP_Length(rows), vDSP_Length(columns * channels), vDSP_Length(pitch))
                patches.withUnsafeMutableBufferPointer { dst in
                    for k in 0..<9 {
                        let start = dilation * ((k / 3) * pitch + (k % 3) * channels)
                        for y in 0..<rows {
                            vDSP_mmov(
                                pad.baseAddress! + start + y * pitch,
                                dst.baseAddress! + y * columns * stride + k * channels,
                                vDSP_Length(channels), vDSP_Length(columns), vDSP_Length(channels),
                                vDSP_Length(stride))
                        }
                    }
                }
            }
            weights.withUnsafeBufferPointer { w in
                vDSP_mmul(
                    patches, 1, w.baseAddress! + offset, 1, &next, 1,
                    vDSP_Length(count), vDSP_Length(out), vDSP_Length(stride))
                offset += stride * out
                next.withUnsafeMutableBufferPointer { v in
                    for k in 0..<out {
                        let column = v.baseAddress! + k
                        vDSP_vsadd(column, out, w.baseAddress! + offset + k, column, out, vDSP_Length(count))
                    }
                    var zero: Float = 0
                    vDSP_vthr(v.baseAddress!, 1, &zero, v.baseAddress!, 1, vDSP_Length(v.count))
                }
                offset += out
            }
            current = next
            channels = out
        }
        precondition(offset + channels == weights.count)
        var logits = [Float](repeating: 0, count: count)
        weights.withUnsafeBufferPointer { w in
            vDSP_mmul(current, 1, w.baseAddress! + offset, 1, &logits, 1,
                      vDSP_Length(count), 1, vDSP_Length(channels))
        }
        let top = logits.max()!
        let mass = logits.map { exp($0 - top) }
        let sum = mass.reduce(0, +)
        return mass.map { $0 / sum }
    }

    /// Soft edges make a one-cell miss less brittle on small pads.
    func support(_ zone: Zone) -> Float {
        guard !density.isEmpty else { return 0 }
        let c = zone.center
        let rx = 0.055 + 0.76 * (zone.points.map { abs($0.x - c.x) }.max() ?? 0)
        let ry = 0.08 + 0.76 * (zone.points.map { abs($0.y - c.y) }.max() ?? 0)
        var value: Float = 0
        for i in density.indices {
            let x = ((Double(i % Self.columns) + 0.5) / Double(Self.columns) - c.x) / rx
            let y = ((Double(i / Self.columns) + 0.5) / Double(Self.rows) - c.y) / ry
            value += density[i] * exp(-0.5 * Float(x * x + y * y))
        }
        return value
    }
}
