import Foundation

/// The `home_layout` settings document: the home page's sections and the tab bar's tabs, each
/// whole with the time it was set and the number of the format that wrote it, as in
/// `{"layout": {"value": [{"id": "today-courses", "type": "todayCourses", "visible": true,
/// "shortcuts": [{"id": "1", "feature": "library", "size": "small"}]}], "format": 1, "at":
/// "2026-12-09T02:00:00.000Z"}, "tabs": {"value": ["home", "classTable"], "format": 1, "at":
/// "2026-12-09T02:05:00.000Z"}}`. A section's `title` is left out while it is the one its type
/// has, so that each device shows it in its own language.
nonisolated struct HomeLayoutDocument: StampedDocument {
    static let namespace = "home_layout"
    /// The format this build writes, and the newest it reads. A build that adds a kind of
    /// section, a tab or a field an older one would lose raises it.
    static let format = 1

    enum Part: String, CaseIterable, Sendable {
        case layout, tabs

        /// Whether `json` is the part's value as this build reads it.
        func reads(_ json: Data) -> Bool {
            switch self {
            case .layout: (try? JSONDecoder().decode([HomeSectionWire].self, from: json)) != nil
            case .tabs: (try? JSONDecoder().decode([String].self, from: json)) != nil
            }
        }
    }

    enum Held: Equatable, Sendable {
        /// The value as JSON with sorted keys, so that two copies of one value are equal, and the
        /// format that wrote it.
        case read(StampedValue<Data>, format: Int)
        /// An entry this build cannot read, whole as it came: a newer format's, or one whose
        /// value is not the part's.
        case foreign(Data)

        var read: StampedValue<Data>? {
            if case .read(let value, _) = self { value } else { nil }
        }
    }

    var parts: [Part: Held] = [:]

    func stamp(at now: Date) -> DocumentStamp {
        .after(parts.values.map { $0.read?.at.date }, at: now)
    }

    /// The later one wins whole. An entry this build cannot read stays, whatever its time:
    /// writing over it would lose what the other build put there.
    static func merged(local: Self, server: Self) -> Self {
        var merged = Self()
        for part in Part.allCases {
            let theirs = server.parts[part]
            guard let mine = local.parts[part], let theirTime = theirs?.read?.at.date, let myTime = mine.read?.at.date else {
                merged.parts[part] = theirs ?? local.parts[part].flatMap { $0.read == nil ? nil : $0 }
                continue
            }
            merged.parts[part] = myTime > theirTime ? mine : theirs
        }
        return merged
    }

    func kept(over own: Self) -> Self {
        var kept = self
        for (part, held) in parts where held.read == nil {
            kept.parts[part] = own.parts[part].flatMap { $0.read == nil ? nil : $0 }
        }
        return kept
    }

    /// The part's value as JSON, or nil when there is none this build can read.
    func readable(_ part: Part) -> Data? {
        parts[part]?.read?.value
    }

    mutating func set<Value: Encodable>(_ part: Part, to value: Value, at stamp: DocumentStamp) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let json = try? encoder.encode(value) else { return }
        parts[part] = .read(StampedValue(value: json, at: stamp), format: Self.format)
    }
}

extension HomeLayoutDocument {
    /// An entry without a format, or one of a format this build reads that lacks its value or
    /// time, reads as absent. A format that is not a whole number counts as a newer one.
    init(json: Data) {
        for (name, entry) in SettingsDocument.object(from: json) {
            guard let part = Part(rawValue: name), let entry = entry as? [String: Any], let written = entry["format"] else { continue }
            let format = written as? Int ?? .max
            let value = entry["value"].flatMap { value in
                JSONSerialization.isValidJSONObject(value) ? try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) : nil
            }
            let stamp = (entry["at"] as? String).flatMap(DocumentStamp.init)
            if format <= Self.format, let value, let stamp, part.reads(value) {
                parts[part] = .read(StampedValue(value: value, at: stamp), format: format)
            } else if format > Self.format || (entry["value"] != nil && stamp != nil),
                      let whole = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]) {
                parts[part] = .foreign(whole)
            }
        }
    }

    func json() -> Data {
        var object: [String: Any] = [:]
        for (part, held) in parts {
            switch held {
            case .read(let value, let format):
                guard let json = try? JSONSerialization.jsonObject(with: value.value) else { continue }
                object[part.rawValue] = ["value": json, "format": format, "at": value.at.text]
            case .foreign(let whole):
                object[part.rawValue] = try? JSONSerialization.jsonObject(with: whole)
            }
        }
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
    }
}

/// A home page section as the document holds it.
nonisolated struct HomeSectionWire: Codable, Equatable {
    struct Shortcut: Codable, Equatable {
        var id: String
        var feature: AppFeature
        var size: WidgetItem.WidgetSize
    }

    var id: String
    var type: HomeSection.HomeSectionType
    var title: String?
    var visible: Bool
    var shortcuts: [Shortcut]

    init(_ section: HomeSection) {
        id = section.id
        type = section.type
        title = section.title == section.type.defaultTitle ? nil : section.title
        visible = section.isVisible
        shortcuts = section.widgets.map { Shortcut(id: $0.id, feature: $0.feature, size: $0.size) }
    }

    func section(at index: Int) -> HomeSection {
        HomeSection(
            id: id, type: type, title: title ?? type.defaultTitle, sortOrder: index, isVisible: visible,
            widgets: shortcuts.map { WidgetItem(id: $0.id, feature: $0.feature, size: $0.size) }
        )
    }
}
