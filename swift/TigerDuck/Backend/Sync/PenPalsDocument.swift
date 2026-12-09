import Foundation

/// The `pen_pals` settings document: the viewer's nickname and list section for each pen pal, the
/// pen pals' order and the viewer's own nickname, each with the time it was set, as in
/// `{"pen_pals": {"<pairing id>": {"nickname": "Ming", "nickname_at": "2026-12-09T02:00:00.000Z",
/// "section": "rotation", "section_at": "2026-12-09T02:00:00.000Z"}}, "order": {"ids":
/// ["<pairing id>"], "at": "2026-12-09T02:05:00.000Z"}, "own": {"nickname": "", "nickname_at":
/// "2026-12-09T02:00:00.000Z"}}`. Pairing IDs are read in any letter case and written in lower
/// case. The entry of a pen pal this device does not know is kept as it came.
nonisolated struct PenPalsDocument: StampedDocument {
    static let namespace = "pen_pals"

    nonisolated struct Entry: Equatable, Sendable {
        var nickname: StampedValue<String>?
        /// An `ImportedPerson.Placement` by its raw value.
        var section: StampedValue<String>?
    }

    var penPals: [String: Entry] = [:]
    var order: StampedValue<[String]>?
    var ownNickname: StampedValue<String>?

    static let firstSection = "rotation"

    static func key(_ id: UUID) -> String {
        id.uuidString.lowercased()
    }

    func stamp(at now: Date) -> DocumentStamp {
        let dates = penPals.values.flatMap { [$0.nickname?.at.date, $0.section?.at.date] }
        return .after(dates + [order?.at.date, ownNickname?.at.date], at: now)
    }

    static func merged(local: Self, server: Self) -> Self {
        var penPals = server.penPals
        for (id, mine) in local.penPals {
            let theirs = server.penPals[id]
            penPals[id] = Entry(
                nickname: StampedValue.later(mine.nickname, theirs?.nickname),
                section: StampedValue.later(mine.section, theirs?.section)
            )
        }
        return Self(
            penPals: penPals,
            order: StampedValue.later(local.order, server.order),
            ownNickname: StampedValue.later(local.ownNickname, server.ownNickname)
        )
    }

    /// An empty nickname stands for none, which a pen pal never given one already has.
    mutating func setNickname(_ nickname: String, of id: UUID, at stamp: DocumentStamp) {
        guard (penPals[Self.key(id)]?.nickname?.value ?? "") != nickname else { return }
        penPals[Self.key(id), default: Entry()].nickname = StampedValue(value: nickname, at: stamp)
    }

    /// A pen pal never moved is in the first section, which is how one without a section reads.
    mutating func setSection(_ section: String, of id: UUID, at stamp: DocumentStamp) {
        guard (penPals[Self.key(id)]?.section?.value ?? Self.firstSection) != section else { return }
        penPals[Self.key(id), default: Entry()].section = StampedValue(value: section, at: stamp)
    }

    mutating func setOwnNickname(_ nickname: String, at stamp: DocumentStamp) {
        guard (ownNickname?.value ?? "") != nickname else { return }
        ownNickname = StampedValue(value: nickname, at: stamp)
    }

    /// The document with the entries of the pairings in `ids` only. A write stores nothing of a
    /// pairing that ended, so an entry sent for one would be sent again after every read.
    func keepingEntries(of ids: Set<String>) -> Self {
        var kept = self
        kept.penPals = penPals.filter { ids.contains($0.key) }
        return kept
    }

    /// `ids` as the document orders them: the ones its order lists first, then the rest as given.
    func ordered(_ ids: [String]) -> [String] {
        let given = Set(ids)
        var listed = Set<String>()
        let first = (order?.value ?? []).filter { given.contains($0) && listed.insert($0).inserted }
        return first + ids.filter { !listed.contains($0) }
    }
}

nonisolated extension PenPalsDocument {
    init(json: Data) {
        let wire = (try? JSONDecoder().decode(Wire.self, from: json)) ?? Wire()
        for (id, entry) in wire.penPals ?? [:] {
            var read = Entry()
            if let value = entry.nickname, let at = entry.nicknameAt.flatMap(DocumentStamp.init) {
                read.nickname = StampedValue(value: value, at: at)
            }
            if let value = entry.section, let at = entry.sectionAt.flatMap(DocumentStamp.init) {
                read.section = StampedValue(value: value, at: at)
            }
            guard read != Entry() else { continue }
            let other = penPals[id.lowercased()]
            penPals[id.lowercased()] = Entry(
                nickname: StampedValue.later(read.nickname, other?.nickname),
                section: StampedValue.later(read.section, other?.section)
            )
        }
        if let ids = wire.order?.ids, let at = wire.order?.at.flatMap(DocumentStamp.init) {
            order = StampedValue(value: ids.map { $0.lowercased() }, at: at)
        }
        if let value = wire.own?.nickname, let at = wire.own?.nicknameAt.flatMap(DocumentStamp.init) {
            ownNickname = StampedValue(value: value, at: at)
        }
    }

    func json() -> Data {
        let wire = Wire(
            penPals: penPals.mapValues { entry in
                WireEntry(
                    nickname: entry.nickname?.value, nicknameAt: entry.nickname?.at.text,
                    section: entry.section?.value, sectionAt: entry.section?.at.text
                )
            },
            order: order.map { WireOrder(ids: $0.value, at: $0.at.text) },
            own: ownNickname.map { WireEntry(nickname: $0.value, nicknameAt: $0.at.text) }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(wire)) ?? Data("{}".utf8)
    }

    private struct Wire: Codable {
        var penPals: [String: WireEntry]?
        var order: WireOrder?
        var own: WireEntry?

        enum CodingKeys: String, CodingKey {
            case penPals = "pen_pals", order, own
        }

        init(penPals: [String: WireEntry]? = nil, order: WireOrder? = nil, own: WireEntry? = nil) {
            self.penPals = penPals
            self.order = order
            self.own = own
        }

        init(from decoder: any Decoder) throws {
            let container = try? decoder.container(keyedBy: CodingKeys.self)
            penPals = try? container?.decodeIfPresent([String: WireEntry].self, forKey: .penPals)
            order = try? container?.decodeIfPresent(WireOrder.self, forKey: .order)
            own = try? container?.decodeIfPresent(WireEntry.self, forKey: .own)
        }
    }

    private struct WireEntry: Codable {
        var nickname: String?
        var nicknameAt: String?
        var section: String?
        var sectionAt: String?

        enum CodingKeys: String, CodingKey {
            case nickname, section
            case nicknameAt = "nickname_at", sectionAt = "section_at"
        }

        init(nickname: String?, nicknameAt: String?, section: String? = nil, sectionAt: String? = nil) {
            self.nickname = nickname
            self.nicknameAt = nicknameAt
            self.section = section
            self.sectionAt = sectionAt
        }

        init(from decoder: any Decoder) throws {
            let container = try? decoder.container(keyedBy: CodingKeys.self)
            nickname = try? container?.decodeIfPresent(String.self, forKey: .nickname)
            nicknameAt = try? container?.decodeIfPresent(String.self, forKey: .nicknameAt)
            section = try? container?.decodeIfPresent(String.self, forKey: .section)
            sectionAt = try? container?.decodeIfPresent(String.self, forKey: .sectionAt)
        }
    }

    private struct WireOrder: Codable {
        var ids: [String]?
        var at: String?

        init(ids: [String]?, at: String?) {
            self.ids = ids
            self.at = at
        }

        init(from decoder: any Decoder) throws {
            let container = try? decoder.container(keyedBy: CodingKeys.self)
            ids = try? container?.decodeIfPresent([String].self, forKey: .ids)
            at = try? container?.decodeIfPresent(String.self, forKey: .at)
        }

        enum CodingKeys: String, CodingKey {
            case ids, at
        }
    }
}
