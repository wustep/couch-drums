import CoreGraphics
import Foundation

/// Deterministic evaluation material. No recorded kit or fixture samples.
public enum Synthetic {
    public static func scene(_ variant: Int, challenge: Bool = false, guide: Bool = false) throws -> Replay {
        let w = 320
        let h = 180
        let fps = 60.0
        let rate = 48000.0
        var setup = Setup.desk
        setup.bleedDelay = 0.009
        setup.bleedGain = 0.42
        let slope = [-0.14, 0.0, 0.17][variant % 3]
        func project(_ p: Point) -> Point { Point(p.x, p.y + (p.x - 0.5) * slope) }
        for i in setup.zones.indices { setup.zones[i].points = setup.zones[i].points.map(project) }
        var meta = Session(setup: setup, rate: rate)
        meta.speakerIsPCM = true
        meta.width = w
        meta.height = h
        meta.source = (challenge ? "chords-" : "synthetic-") + String(variant)
        var t = 0.45
        var contacts = [(time: Double, zone: Int, velocity: Int)]()
        if guide {
            // Separate prompted performance. Never reuse an evaluated tap.
            for i in setup.zones.indices {
                for tap in 0..<6 {
                    contacts.append((t, i, 52 + 11*tap))
                    t += 0.36
                }
            }
        } else if challenge {
            // A separate test for changes of tempo and non-repeating sticking.
            // Keep the original regression scenes and their waveforms intact.
            var rhythm = UInt32(39 + variant)
            func draw(_ count: Int) -> Int {
                rhythm = rhythm &* 1_664_525 &+ 1_013_904_223
                return Int(rhythm >> 8) % count
            }
            for beat in 0..<48 {
                let chord = beat % 3 == 1
                contacts.append((t, draw(chord ? 4 : 5), 40 + draw(86)))
                if chord { contacts.append((t, 4, 48 + draw(78))) }
                t += Double((beat < 24 ? 155 : 75) + draw(58)) / 1000
            }
        } else {
            for i in 0..<64 {
                let zone = i < 24 ? (i * 3 + variant) % 5 : i < 44 ? 3 : [4, 0, 3, 4, 2, 3][i % 6]
                let velocity = 41 + (i * 37 + variant * 11) % 86
                contacts.append((t, zone, velocity))
                t += i < 24 ? 0.26 : i < 44 ? 0.075 : 0.0625
            }
        }
        meta.labels = contacts.map { Hit($0.time, setup.zones[$0.zone].id, $0.velocity) }
        let duration = t + 0.35
        var mic = [Float](repeating: 0, count: Int(duration * rate))
        var speaker = mic
        var seed = UInt32((guide ? 7381 : 253) + variant)
        func noise() -> Float {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Float(seed) / Float(UInt32.max) * 2 - 1
        }
        for i in mic.indices { mic[i] = noise() * 0.001 }
        for strike in contacts {
            let start = Int(strike.time * rate)
            let gain = Float(strike.velocity) / 127 * 0.52
            for j in 0..<3600 {
                let sec = Float(j) / Float(rate)
                mic[start + j] +=
                    gain * (0.6 * noise() + 0.7 * cos(sec * Float(700 + 420 * strike.zone))) * exp(-sec * 124)
                // Deliberately delayed monitor makes the reflected attack land
                // outside the onset detector's refractory interval.
                speaker[start + 2400 + j] += (sin(sec * 1380) + 0.36 * noise()) * 0.41 * exp(-sec * 73)
            }
        }
        let echo = Int(setup.bleedDelay * rate)
        for i in echo..<mic.count { mic[i] += speaker[i - echo] * 0.28 }
        var frames = Data()
        let light = [0.64, 1.0, 0.82][variant % 3]
        let space = CGColorSpaceCreateDeviceGray()
        var pixels = [UInt8](repeating: 0, count: w * h)
        for k in 0..<Int(duration * fps) {
            let now = Double(k) / fps
            meta.frameTimes.append(now)
            pixels.withUnsafeMutableBytes { raw in
                let g = CGContext(
                    data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                    space: space, bitmapInfo: CGImageAlphaInfo.none.rawValue)!
                g.translateBy(x: 0, y: CGFloat(h))
                g.scaleBy(x: 1, y: -1)
                g.scaleBy(x: CGFloat(w), y: CGFloat(h))
                func ink(_ v: Double) { g.setFillColor(gray: v * light, alpha: 1) }
                ink(0.15)
                g.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
                for (i, zone) in setup.zones.enumerated() {
                    // Book spines, wood grain, stitched cushions, a floor mat.
                    let c = zone.center
                    g.saveGState()
                    g.addLines(between: zone.points.map { CGPoint(x: $0.x, y: $0.y) })
                    g.closePath()
                    g.clip()
                    ink([0.52, 0.28, 0.61, 0.39, 0.25][i])
                    g.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
                    for n in 0..<13 {
                        ink(0.24 + 0.019 * Double(n))
                        g.fill(
                            CGRect(x: c.x - 0.19, y: c.y - 0.14 + Double(n) * 0.022, width: 0.38, height: 0.005))
                    }
                    g.restoreGState()
                }
                for (j, strike) in contacts.enumerated() {
                    let dt = now - strike.time
                    let half = guide ? 0.085 : (j < (challenge ? 32 : 24) ? 0.10 : 0.037)
                    guard abs(dt) < half else { continue }
                    let target = setup.zones[strike.zone].center
                    let x = target.x + sin(Double(j) * 9) * 0.035
                    let y = target.y - pow(abs(dt) / half, 1.3) * 0.20
                    ink(0.98)
                    if strike.zone == 4 {
                        g.fillEllipse(in: CGRect(x: x - 0.064, y: y - 0.035, width: 0.128, height: 0.075))
                        g.fill(CGRect(x: x - 0.055, y: y - 0.116, width: 0.05, height: 0.12))
                    } else if (variant + j) % 3 == 1 {
                        g.fillEllipse(in: CGRect(x: x - 0.048, y: y - 0.11, width: 0.096, height: 0.09))
                        for f in 0..<4 {
                            g.fill(
                                CGRect(
                                    x: x - 0.038 + 0.021 * Double(f), y: y - 0.052, width: 0.014, height: 0.064))
                        }
                    } else {
                        g.setStrokeColor(gray: 0.99 * light, alpha: 1)
                        g.setLineCap(.round)
                        g.setLineWidth(0.017)
                        g.move(to: CGPoint(x: x + (j % 2 == 0 ? -0.075 : 0.075), y: y - 0.164))
                        g.addLine(to: CGPoint(x: x, y: y))
                        g.strokePath()
                    }
                }
            }
            frames.append(contentsOf: pixels)
        }
        var replay = try Replay(session: meta, frames: frames, mic: mic)
        replay.speaker = speaker
        return replay
    }
}
