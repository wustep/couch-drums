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

    /// "Starter", then "Starter 2", so two new setups never look the same in the list.
    public static func freeName(_ name: String, in setups: [Setup]) -> String {
        let taken = Set(setups.map(\.name))
        guard taken.contains(name) else { return name }
        var base = name
        var number = 2
        // A copy of "Starter 2" is "Starter 3", not "Starter 2 2".
        if let space = name.lastIndex(of: " "), let last = Int(name[name.index(after: space)...]), (1..<1000).contains(last) {
            base = String(name[..<space])
            number = last + 1
        }
        while taken.contains("\(base) \(number)") { number += 1 }
        return "\(base) \(number)"
    }

    /// The setup to use once this one is deleted. Nil for the last one, which stays.
    public static func next(without id: UUID, in setups: [Setup]) -> Setup? {
        guard setups.count > 1, let i = setups.firstIndex(where: { $0.id == id }) else { return nil }
        return setups[i + 1 < setups.count ? i + 1 : i - 1]
    }
}
