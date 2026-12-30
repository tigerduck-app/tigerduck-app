import Foundation

/// An order of pen pals as both pen pal documents hold it: pairing ids in lower case, whole with
/// the time it was set.
nonisolated extension StampedValue where Value == [String] {
    /// `ids` in this order, the ones it does not name last.
    func ordering(_ ids: [String]) -> [String] {
        let given = Set(ids)
        var listed = Set<String>()
        let first = value.filter { given.contains($0) && listed.insert($0).inserted }
        return first + ids.filter { !listed.contains($0) }
    }

    /// `ids` as the order in place of `earlier`, whose other pairings another device of the student
    /// may hold.
    static func order(_ ids: [String], insteadOf earlier: Self?, at stamp: DocumentStamp) -> Self {
        Self(value: ids + (earlier?.value ?? []).filter { !ids.contains($0) }, at: stamp)
    }
}

/// `{"ids": ["<pairing id>"], "at": "2026-12-09T02:05:00.000Z"}`. A value of another shape reads as absent.
nonisolated struct PenPalOrderWire: Codable {
    var ids: [String]?
    var at: String?

    enum CodingKeys: String, CodingKey {
        case ids, at
    }

    init(_ order: StampedValue<[String]>) {
        ids = order.value
        at = order.at.text
    }

    init(from decoder: any Decoder) throws {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        ids = try? container?.decodeIfPresent([String].self, forKey: .ids)
        at = try? container?.decodeIfPresent(String.self, forKey: .at)
    }

    var order: StampedValue<[String]>? {
        guard let ids, let at = at.flatMap(DocumentStamp.init) else { return nil }
        return StampedValue(value: ids.map { $0.lowercased() }, at: at)
    }
}
