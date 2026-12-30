import Foundation

/// Local-only ENST-Drums event list. Preserve the drummer's instrument code
/// verbatim, including cymbal numbers and multiple events at the same time.
public struct ENSTRecording {
    public let audio, annotation: URL
    public let video: URL?
    public let hits: [Hit]

    public enum Failure: Error, LocalizedError, Equatable {
        case malformed(Int)
        case empty
        case missing(String)
        public var errorDescription: String? {
            switch self {
            case .malformed(let n):
                return "Invalid ENST event on line \(n). Expected seconds and an instrument code."
            case .empty: return "No ENST events in the annotation file."
            case .missing(let path): return "Missing local ENST file at \(path)"
            }
        }
    }
    public static func parse(_ contents: String) throws -> [Hit] {
        var hits = [Hit]()
        for (index, line) in contents.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .enumerated()
        {
            let row = line.prefix { $0 != "#" }.split(whereSeparator: \.isWhitespace)
            if row.isEmpty { continue }
            guard row.count == 2, let time = Double(row[0]), time.isFinite, time >= 0 else {
                throw Failure.malformed(index + 1)
            }
            hits.append(Hit(time, String(row[1]), 0))
        }
        guard !hits.isEmpty else { throw Failure.empty }
        return hits.sorted { $0.time < $1.time }
    }

    public init(audio: URL, annotation: URL, video: URL? = nil) throws {
        for url in [audio, annotation, video].compactMap({ $0 }) {
            var directory: ObjCBool = false
            guard url.isFileURL, FileManager.default.fileExists(atPath: url.path, isDirectory: &directory),
                !directory.boolValue
            else { throw Failure.missing(url.path) }
        }
        self.audio = audio
        self.annotation = annotation
        self.video = video
        hits = try Self.parse(String(contentsOf: annotation, encoding: .utf8))
    }
}
