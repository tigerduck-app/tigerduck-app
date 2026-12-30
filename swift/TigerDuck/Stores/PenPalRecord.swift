import Foundation
import TigerDuckCore

extension ImportedPerson {
    /// What makes a person in the class table list a pen pal: what the backend last said of the
    /// pairing, and what was last read of the other student with the version each read named.
    nonisolated struct PenPal: Codable, Equatable, Sendable {
        /// What is read of a pen pal.
        nonisolated enum Shared: CaseIterable, Sendable {
            case classTable, clubs, assignments
        }

        /// What one student lets the other see.
        nonisolated enum Switch: CaseIterable, Sendable {
            case latestClassTable, pastClassTables, clubs, assignments
        }

        nonisolated struct Applied: Codable, Equatable, Sendable {
            var classTable: String?
            var clubs: String?
        }

        var name: String?
        var moodleUserId: Int?
        var pairedAt: Date
        /// Whether the pairing is no news to the student; nil until a list read by this version said.
        var pairedByMe: Bool?
        var allowsMe: PenPalAPI.Allows
        var iAllow: PenPalAPI.Allows
        var paused = false
        var pausedBy: PenPalAPI.PausedBy?
        var listed: PenPalAPI.Versions?
        var applied = Applied()
        var clubs: [PenPalAPI.Clubs.Club] = []
        /// The owner's colours as `#RRGGBB`, by semester and then course number.
        var colors: [String: [String: String]] = [:]
    }
}

extension ImportedPerson.PenPal {
    /// A record lacking what a later build added, or holding a value this build cannot read
    /// there, still decodes: the store never writes over a file it could not decode.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try? container.decodeIfPresent(String.self, forKey: .name)
        moodleUserId = try? container.decodeIfPresent(Int.self, forKey: .moodleUserId)
        pairedAt = try container.decode(Date.self, forKey: .pairedAt)
        pairedByMe = try? container.decodeIfPresent(Bool.self, forKey: .pairedByMe)
        allowsMe = try container.decode(PenPalAPI.Allows.self, forKey: .allowsMe)
        iAllow = try container.decode(PenPalAPI.Allows.self, forKey: .iAllow)
        paused = (try? container.decodeIfPresent(Bool.self, forKey: .paused)) ?? false
        pausedBy = try? container.decodeIfPresent(PenPalAPI.PausedBy.self, forKey: .pausedBy)
        listed = try? container.decodeIfPresent(PenPalAPI.Versions.self, forKey: .listed)
        applied = (try? container.decodeIfPresent(Applied.self, forKey: .applied)) ?? Applied()
        clubs = (try? container.decodeIfPresent([PenPalAPI.Clubs.Club].self, forKey: .clubs)) ?? []
        colors = (try? container.decodeIfPresent([String: [String: String]].self, forKey: .colors)) ?? [:]
    }

    init(_ listed: PenPalAPI.PenPal) {
        self.init(name: listed.name, pairedAt: listed.pairedAt, allowsMe: listed.allowsMe, iAllow: listed.iAllow)
        take(listed)
    }

    mutating func take(_ listed: PenPalAPI.PenPal) {
        name = listed.name
        moodleUserId = listed.moodleUserId
        pairedAt = listed.pairedAt
        pairedByMe = listed.pairedByMe
        allowsMe = listed.allowsMe
        iAllow = listed.iAllow
        paused = listed.paused
        pausedBy = listed.pausedBy
        self.listed = listed.versions
        if !mayRead(.clubs) { dropClubs() }
    }

    /// A stored record may hold a class table without its applied version; the colours tell of it then.
    var holdsReadClassTable: Bool { applied.classTable != nil || !colors.isEmpty }

    /// Has everything read again, with the class table still known as one that was read.
    mutating func forgetApplied() {
        applied = Applied(classTable: applied.classTable.map { _ in "" })
    }

    mutating func dropReadClassTable() {
        colors = [:]
        applied.classTable = nil
    }

    /// The version read no longer fits what is left, so the class tables are read again.
    mutating func dropReadClassTables(of semesters: [String]) {
        for semester in semesters { colors[semester] = nil }
        applied.classTable = ""
    }

    mutating func dropClubs() {
        clubs = []
        applied.clubs = nil
    }

    /// Whether the backend would answer a read of `shared`, as the list last said. Assignments
    /// go with the class tables as with their own switch.
    func mayRead(_ shared: Shared) -> Bool {
        guard !paused, let listed else { return false }
        switch shared {
        case .classTable: return allowsMe.sharesClassTables && listed.classTable != PenPalAPI.Versions.refused
        case .clubs: return allowsMe.clubs && listed.clubs != PenPalAPI.Versions.refused
        case .assignments:
            return allowsMe.sharesClassTables && allowsMe.assignments && listed.assignments != PenPalAPI.Versions.refused
        }
    }
}

extension ImportedPerson {
    var isClassTableOnThisDeviceAlone: Bool {
        guard let penPal else { return true }
        return !terms.isEmpty && !penPal.holdsReadClassTable && !penPal.mayRead(.classTable)
    }

    /// Lets go of the class tables the pen pal shared `before` and no longer does. One imported
    /// from a share code stays.
    mutating func dropUnsharedClassTables(sharedBefore before: PenPalAPI.Allows?, currentTerm: String) {
        guard let penPal, penPal.holdsReadClassTable else { return }
        guard penPal.allowsMe.sharesClassTables else {
            terms = []
            self.penPal?.dropReadClassTable()
            return
        }
        guard let before else { return }
        let ended = terms.map(\.semester).filter { semester in
            let shared: PenPal.Switch = AcademicTerm.precedes(semester, currentTerm) ? .pastClassTables : .latestClassTable
            return before[shared] && !penPal.allowsMe[shared]
        }
        guard !ended.isEmpty else { return }
        terms.removeAll { ended.contains($0.semester) }
        self.penPal?.dropReadClassTables(of: ended)
    }

    func ownerColors(in semester: String) -> [String: UInt32] {
        (penPal?.colors[semester] ?? [:]).compactMapValues(ClubSubscriptionsDocument.color(hex:))
    }

    func lacksDetails(in semester: String) -> Bool {
        guard let term = terms.first(where: { $0.semester == semester }) else { return false }
        return !Set(term.courseNos).isSubset(of: term.courses.map(\.courseNo))
    }
}

extension ImportedPerson {
    /// The clubs a class table of this person draws: a pen pal's as last read, in the term clubs
    /// are drawn for. Only the iPhone's class table draws clubs.
    func sharedClubs(in semester: String) -> [(id: Int, color: UInt32)] {
        #if os(iOS)
        guard semester == SchoolTerms.current else { return [] }
        return (penPal?.clubs ?? []).map { club in
            let color = club.color.flatMap(ClubSubscriptionsDocument.color(hex:))
            return (club.id, color ?? ClubSubscriptions.defaultColor(of: club.id, palette: TigerDuckTheme.coursePaletteHexes))
        }
        #else
        return []
        #endif
    }
}
