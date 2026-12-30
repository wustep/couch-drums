import Accelerate
import Foundation
import simd

/// A guide-independent distribution over contact locations. No fixed camera
/// coordinates or sound assignments enter the fully convolutional network.
/// See eval/train_impacts.py for the four time differences and training labels.
struct ImpactLocator {
    static let columns = 20, rows = 12
    static let count = columns * rows
    private var frames: [GrayFrame] = []
    private(set) var density: [Float] = []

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
        let a = frame.pixels
        let b = pixels(1.0 / 30)
        let c = pixels(0.1)
        let d = pixels(0.2)
        var cells = [SIMD4<Float>](repeating: .zero, count: Self.count)
        let w = frame.width
        let h = frame.height
        for y in 0..<h {
            let row = y * Self.rows / h * Self.columns
            for x in 0..<w {
                let i = y * w + x
                let now = Int(a[i])
                let before = Int(b[i])
                let old = Int(d[i])
                let delta = SIMD4<Int32>(
                    Int32(abs(now - before)), Int32(abs(now - Int(c[i]))),
                    Int32(abs(before - old)), Int32(abs(now - old)))
                let clipped = simd_clamp(delta &- 6, .zero, SIMD4(repeating: 80))
                cells[row + x * Self.columns / w] += SIMD4<Float>(clipped)
            }
        }
        let total = cells.reduce(.zero, +)
        guard total.sum() > 0 else {
            density = []
            return
        }
        let scale = Float(Self.count) / simd_max(total, SIMD4(repeating: 1))
        for i in cells.indices { cells[i] = (cells[i] * scale).squareRoot() }
        density = Self.infer(cells)
    }

    /// Form contiguous rows of 7 × 7 × 4 patches for Accelerate. Keep the
    /// weights in the executable and the scratch buffers on the video queue.
    static func infer(_ cells: [SIMD4<Float>]) -> [Float] {
        let side = 7
        let radius = 3
        let hidden = 16
        let pitch = columns + 2 * radius
        var padded = [SIMD4<Float>](repeating: .zero, count: pitch * (rows + 2 * radius))
        for i in cells.indices {
            padded[(i / columns + radius) * pitch + radius + i % columns] = cells[i]
        }
        var patches = [Float](repeating: 0, count: count * side * side * 4)
        patches.withUnsafeMutableBytes { dst in
            padded.withUnsafeBytes { src in
                let bytes = MemoryLayout<SIMD4<Float>>.stride
                for i in 0..<count {
                    let offset = i / columns * pitch + i % columns
                    for k in 0..<side {
                        dst.baseAddress!.advanced(by: (i * side + k) * side * bytes).copyMemory(
                            from: src.baseAddress!.advanced(by: (offset + k * pitch) * bytes),
                            byteCount: side * bytes)
                    }
                }
            }
        }
        var activations = [Float](repeating: 0, count: count * hidden)
        vDSP_mmul(
            patches, 1, ImpactWeights.kernel, 1, &activations, 1,
            vDSP_Length(count), vDSP_Length(hidden), vDSP_Length(side * side * 4))
        var logits = [Float](repeating: 0, count: count)
        for i in logits.indices {
            var logit: Float = 0
            for k in 0..<hidden {
                let unit = max(0, activations[i * hidden + k] + ImpactWeights.bias[k])
                logit += unit * ImpactWeights.output[k]
            }
            logits[i] = logit
        }
        let top = logits.max()!
        let weights = logits.map { exp($0 - top) }
        let sum = weights.reduce(0, +)
        return weights.map { $0 / sum }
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
