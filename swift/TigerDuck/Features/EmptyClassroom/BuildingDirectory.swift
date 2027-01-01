import Foundation

/// The building section for a day and period: every building with rooms that day, built from
/// the rooms returned rather than the site's list, which also names buildings without rooms in
/// the booking system.
nonisolated struct BuildingDirectory: Equatable, Sendable {
    struct Building: Equatable, Sendable, Identifiable {
        let code: String
        /// Nil until the building's rooms have been read.
        let free: [RoomUsage]?

        var id: String { code }
    }

    struct Floor: Equatable, Sendable, Identifiable {
        let level: Int
        let rooms: [RoomUsage]

        var id: Int { level }
        var label: String { RoomPlace.floorLabel(level: level) }
    }

    static let usualOrder = ["TR", "IB", "T4", "T3", "EE", "E1", "E2"]

    let buildings: [Building]

    init(rooms: [RoomUsage], isComplete: Bool = true, period: Int, order: [String] = []) {
        var byBuilding = Dictionary(grouping: rooms, by: Self.building)
        var codes = Set(byBuilding.keys)
        if !isComplete {
            codes.formUnion(Self.usualOrder)
            // The site lists rooms by code, so the next page may go on with the last one's building.
            if let last = rooms.last { byBuilding[Self.building(of: last)] = nil }
        }
        buildings = Self.ordered(codes, by: order).map { code in
            Building(code: code, free: byBuilding[code]?.filter { $0.isFree(at: period) })
        }
    }

    private static func building(of room: RoomUsage) -> String {
        RoomPlace(room: room.room)?.building ?? room.room
    }

    static func ordered(_ codes: Set<String>, by order: [String]) -> [String] {
        let known = order + usualOrder
        let rank = { (code: String) in known.firstIndex(of: code) ?? known.count }
        return codes.sorted { (rank($0), $0) < (rank($1), $1) }
    }

    func floors(of code: String) -> [Floor] {
        guard let building = buildings.first(where: { $0.code == code }) else { return [] }
        let placed = (building.free ?? []).map { (room: $0, place: RoomPlace(room: $0.room)) }
        let byLevel = Dictionary(grouping: placed) { $0.place?.level ?? 1 }
        return byLevel.keys.sorted().map { level in
            let rooms = byLevel[level, default: []].sorted { lhs, rhs in
                let left = lhs.place?.number ?? 0
                let right = rhs.place?.number ?? 0
                return left != right ? left < right : lhs.room.room < rhs.room.room
            }
            return Floor(level: level, rooms: rooms.map(\.room))
        }
    }

    func nearby(_ code: String, limit: Int = 2) -> [Building] {
        let distance = { (other: Building) in CampusWalk.metres(from: code, to: other.code) ?? .infinity }
        let candidates = buildings.filter { $0.code != code && $0.free?.isEmpty == false }
        return Array(candidates.sorted { lhs, rhs in
            let left = distance(lhs)
            let right = distance(rhs)
            return left != right ? left < right : lhs.code < rhs.code
        }.prefix(limit))
    }

    func defaultBuilding(picked: String?, near place: String?) -> String? {
        if let picked, buildings.contains(where: { $0.code == picked }) { return picked }
        let open = buildings.filter { $0.free?.isEmpty != true }
        let distance = { (building: Building) in place.flatMap { CampusWalk.metres(from: $0, to: building.code) } ?? .infinity }
        return (open.isEmpty ? buildings : open).min { distance($0) < distance($1) }?.code
    }
}

/// The main campus's buildings by the names the school publishes, in the user's language. A
/// building has a Chinese and an English name only, so other languages show the English one, and
/// one with no official English name goes by its code (`app-translation/CONVENTIONS.md`).
nonisolated enum CampusBuildingName {
    static func of(_ code: String) -> String? {
        switch code {
        case "AD": String(localized: "empty_classroom_building_ad")
        case "AU": String(localized: "empty_classroom_building_au")
        case "E1": String(localized: "empty_classroom_building_e1")
        case "E2": String(localized: "empty_classroom_building_e2")
        case "EE": String(localized: "empty_classroom_building_ee")
        case "IA": String(localized: "empty_classroom_building_ia")
        case "IB": String(localized: "empty_classroom_building_ib")
        case "LB": String(localized: "empty_classroom_building_lb")
        case "MA": String(localized: "empty_classroom_building_ma")
        case "RB": String(localized: "empty_classroom_building_rb")
        case "T1": String(localized: "empty_classroom_building_t1")
        case "T2": String(localized: "empty_classroom_building_t2")
        case "T3": String(localized: "empty_classroom_building_t3")
        case "T4": String(localized: "empty_classroom_building_t4")
        case "TR": String(localized: "empty_classroom_building_tr")
        default: nil
        }
    }
}
