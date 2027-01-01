import CouchDrumsCore
import Foundation

/// Runs the speaker check on prepared 48 kHz float takes. Each take holds the mic after
/// 12 clicks, 11,520 samples per click, starting at the click. Nothing is played.
/// Prints one line per take: clicks used, then delay in seconds and gain, or "none".
func clickCheck(_ path: String) throws {
    let data = try Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
    let window = 11520, take = ClickReturn.limit * window
    guard data.count > 0, data.count % (take * 4) == 0 else { throw CocoaError(.fileReadCorruptFile) }
    let takes = data.count / (take * 4)
    var lines = [String](repeating: "", count: takes)
    lines.withUnsafeMutableBufferPointer { out in
        nonisolated(unsafe) let out = out
        data.withUnsafeBytes { raw in
            nonisolated(unsafe) let all = raw.bindMemory(to: Float.self)
            DispatchQueue.concurrentPerform(iterations: takes) { i in
                var check = ClickReturn(inputRate: 48000, outputRate: 48000)
                for n in 0..<ClickReturn.limit where !check.finished {
                    let start = i * take + n * window
                    // The app reads about 226 ms after each click.
                    check.add(Array(all[start..<(start + 10848)]), offset: 0)
                }
                out[i] = check.result.map { String(format: "%d %.5f %.4f", check.clicks, $0.delay, $0.gain) }
                    ?? "\(check.clicks) none"
            }
        }
    }
    print(lines.joined(separator: "\n"))
}
