import Foundation

/// The saved setups. One that can't be read must not take the others with it.
public enum SetupLibrary {
    private struct Entry: Decodable {
        let setup: Setup?
        init(from decoder: Decoder) { setup = try? Setup(from: decoder) }
    }

    /// `complete` is false when anything in the file was left out. The next save
    /// replaces the file, so keep a copy of it first.
    public static func read(_ data: Data) -> (setups: [Setup], complete: Bool) {
        guard let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return ([], false) }
        let setups = entries.compactMap(\.setup).filter { (try? $0.validate()) != nil }
        return (setups, setups.count == entries.count)
    }
}
