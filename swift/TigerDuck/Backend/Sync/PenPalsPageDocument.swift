import Foundation

/// The `pen_pals_page` settings document: the order of the pen pals page, as in `{"order": {"ids":
/// ["<pairing id>"], "at": "2026-12-09T02:05:00.000Z"}}`. It is not a field of `pen_pals`, which
/// released apps write back without the fields they do not know.
nonisolated struct PenPalsPageDocument: StampedDocument {
    static let namespace = "pen_pals_page"

    var order: StampedValue<[String]>?

    func stamp(at now: Date) -> DocumentStamp { .after([order?.at.date], at: now) }

    static func merged(local: Self, server: Self) -> Self {
        Self(order: .later(local.order, server.order))
    }
}

nonisolated extension PenPalsPageDocument {
    private struct Wire: Codable {
        var order: PenPalOrderWire?
    }

    init(json: Data) {
        self.init(order: (try? JSONDecoder().decode(Wire.self, from: json))?.order?.order)
    }

    func json() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(Wire(order: order.map(PenPalOrderWire.init)))) ?? Data("{}".utf8)
    }
}
