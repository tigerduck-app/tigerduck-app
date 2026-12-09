import Foundation

extension ImportedPerson {
    /// What makes a person in the class table list a pen pal: what the backend last said of the
    /// pairing, and the version of each thing last read of the other student.
    nonisolated struct PenPal: Codable, Equatable, Sendable {
        nonisolated struct Applied: Codable, Equatable, Sendable {
            var classTable: String?
            var clubs: String?
            var assignments: String?
        }

        var name: String?
        var pairedAt: Date
        var allowsMe: PenPalAPI.Allows
        var iAllow: PenPalAPI.Allows
        var paused = false
        var pausedBy: PenPalAPI.PausedBy?
        var applied = Applied()
    }
}

extension ImportedPerson.PenPal {
    /// A record lacking what a later build added, or holding a value this build cannot read
    /// there, still decodes: the store never writes over a file it could not decode.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try? container.decodeIfPresent(String.self, forKey: .name)
        pairedAt = try container.decode(Date.self, forKey: .pairedAt)
        allowsMe = try container.decode(PenPalAPI.Allows.self, forKey: .allowsMe)
        iAllow = try container.decode(PenPalAPI.Allows.self, forKey: .iAllow)
        paused = (try? container.decodeIfPresent(Bool.self, forKey: .paused)) ?? false
        pausedBy = try? container.decodeIfPresent(PenPalAPI.PausedBy.self, forKey: .pausedBy)
        applied = (try? container.decodeIfPresent(Applied.self, forKey: .applied)) ?? Applied()
    }
}
