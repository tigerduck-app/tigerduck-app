import Foundation

/// The `schedule_display` settings document: how the class table is drawn, each setting with the
/// time it was set, as in `{"room": {"value": false, "at": "2026-12-09T02:00:00.000Z"},
/// "card_text_scale": {"value": 0.9, "at": "2026-12-09T02:05:00.000Z"}}`. A setting never changed
/// has no entry and shows its default.
nonisolated struct ScheduleDisplayDocument: StampedDocument {
    static let namespace = "schedule_display"

    enum Flag: String, CaseIterable, Sendable {
        case allPeriods = "periods_abc"
        case room
        case pinToday = "pin_today"
        case outlineRequired = "outline_required"
        case withdrawnCourses = "withdrawn"

        var defaultValue: Bool { self == .room }
    }

    var flags: [Flag: StampedValue<Bool>] = [:]
    /// A `CourseCardFontScale`.
    var cardTextScale: StampedValue<Double>?

    func stamp(at now: Date) -> DocumentStamp {
        .after(flags.values.map(\.at.date) + [cardTextScale?.at.date], at: now)
    }

    static func merged(local: Self, server: Self) -> Self {
        Self(
            flags: server.flags.merging(local.flags) { theirs, mine in StampedValue.later(mine, theirs) ?? theirs },
            cardTextScale: StampedValue.later(local.cardTextScale, server.cardTextScale)
        )
    }
}

// The wire form: `JSONDecoder` reads a Bool only from `true` or `false`, where `JSONSerialization`
// would take a number.
extension ScheduleDisplayDocument {
    private static let scaleKey = "card_text_scale"

    init(json: Data) {
        guard let wire = try? JSONDecoder().decode(Wire.self, from: json) else { return }
        flags = wire.flags
        cardTextScale = wire.cardTextScale
    }

    func json() -> Data {
        (try? JSONEncoder().encode(Wire(flags: flags, cardTextScale: cardTextScale))) ?? Data("{}".utf8)
    }

    private struct Name: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }

        init(_ name: String) { stringValue = name }
        init?(stringValue: String) { self.init(stringValue) }
        init?(intValue: Int) { nil }
    }

    private struct Wire: Codable {
        var flags: [Flag: StampedValue<Bool>]
        var cardTextScale: StampedValue<Double>?

        init(flags: [Flag: StampedValue<Bool>], cardTextScale: StampedValue<Double>?) {
            self.flags = flags
            self.cardTextScale = cardTextScale
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: Name.self)
            flags = [:]
            for flag in Flag.allCases {
                flags[flag] = (try? container.decodeIfPresent(StampedWire<Bool>.self, forKey: Name(flag.rawValue)))?.stamped
            }
            cardTextScale = (try? container.decodeIfPresent(StampedWire<Double>.self, forKey: Name(scaleKey)))?.stamped
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: Name.self)
            for (flag, value) in flags { try container.encode(StampedWire(value), forKey: Name(flag.rawValue)) }
            try container.encodeIfPresent(cardTextScale.map(StampedWire.init), forKey: Name(scaleKey))
        }
    }
}
