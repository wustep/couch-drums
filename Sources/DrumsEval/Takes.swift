#if CURRENT_REPLAY
import CouchDrumsCore
import Foundation

/// Score every slow-and-fast take in a folder, with one total.
///
/// Takes in a "Kept back" subfolder are only counted. They are the fair test for a
/// tracking change, so nobody should see their scores while choosing one.
func scoreTakes(in folder: URL, keptBack: Bool) throws {
    let files = FileManager.default
    func takes(_ url: URL) -> [URL] {
        ((try? files.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "drumsession" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }
    guard files.fileExists(atPath: folder.path) else { throw CocoaError(.fileNoSuchFile) }
    let held = folder.appending(path: "Kept back")
    let scored = takes(keptBack ? held : folder)

    var total = (takes: 0, expected: 0, live: 0, usual: 0, small: 0, extras: 0), other = 0
    var rows = [(name: String, text: String)]()
    for url in scored {
        let name = url.deletingPathExtension().lastPathComponent
        guard let replay = try? Replay(url: url) else {
            rows.append((name, "can't be read"))
            continue
        }
        guard let phrases = replay.session.playtest?.phrases else {
            other += 1
            continue
        }
        guard !phrases.isEmpty else {
            let heard = (replay.session.playtest?.attempts ?? []).map { String($0.heard) }
            rows.append((name, "no fast phrase was heard in full"
                + (heard.isEmpty ? "" : " · heard \(heard.joined(separator: ", ")) of 8 taps")))
            continue
        }
        let usual = try FastTake(replay, quantum: 64), small = try FastTake(replay, quantum: 32)
        guard usual.finishedGuide, small.finishedGuide else {
            rows.append((name, "live \(usual.live)/\(usual.expected) · guide unfinished, "
                + "\(usual.accepted.map(String.init).joined(separator: " and ")) of 6 taps"))
            continue
        }
        rows.append((name, "live \(usual.live)/\(usual.expected) · relearned \(usual.relearned)/\(usual.expected)"
            + " · 32 frames \(small.relearned)/\(small.expected) · \(usual.extras) extra"))
        total.takes += 1
        total.expected += usual.expected
        total.live += usual.live
        total.usual += usual.relearned
        total.small += small.relearned
        total.extras += usual.extras
    }

    let width = rows.map(\.name.count).max() ?? 0
    for row in rows { print(row.name.padding(toLength: width, withPad: " ", startingAt: 0) + "  " + row.text) }
    if total.takes > 0 {
        print("\nTotal, \(count(total.takes, "take")) · live \(total.live)/\(total.expected)"
            + " · relearned \(total.usual)/\(total.expected) · 32 frames \(total.small)/\(total.expected)"
            + " · \(total.extras) extra")
    } else {
        print("No \(keptBack ? "kept back " : "")take has a finished guide and a labelled fast phrase.")
    }
    if other > 0 { print("Left out \(count(other, "recording")) without fast phrases.") }
    if !keptBack {
        let waiting = takes(held).count
        print(waiting > 0 ? "\(count(waiting, "take")) kept back, not scored. Use --kept-back once a change is final."
            : "Nothing is kept back. Move the takes from a table or two into a folder named Kept back before tuning.")
    }
}
#endif
