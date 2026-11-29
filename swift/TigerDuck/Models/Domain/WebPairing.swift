import Foundation

/// The code a TigerDuck Web sign-in's QR code carries, which names its pairing. It goes to the
/// backend in a request's body alone, never in a URL the app loads, and every printed form of it
/// leaves the code out, so a log line or a state that holds one does not show it.
nonisolated struct WebLoginCode: Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible,
    CustomReflectable {
    let value: String

    var description: String { "WebLoginCode(…)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// What the browser asking to sign in told the backend about itself. Every field may be nil: the
/// place and the map point come only from the backend's location headers, which it may leave off.
nonisolated struct WebClient: Equatable, Sendable {
    var browser: String?
    var os: String?
    var city: String?
    var region: String?
    /// ISO 3166-1 alpha-2.
    var country: String?
    /// Degrees to one decimal place, about 11 km.
    var latitude: Double?
    var longitude: Double?
    /// The browser's address cut to its /24 (IPv4) or /48 (IPv6), as `203.0.113.0/24`.
    var network: String?
}

/// A pending pairing, as inspecting or approving it answers.
nonisolated struct WebPairing: Equatable, Sendable {
    /// Four digits the browser shows beside its QR code.
    var confirmationNumber: String
    var client: WebClient
    var createdAt: Date?
    var expiresAt: Date?
    /// Seconds left when the backend answered.
    var expiresIn: Int?
}

/// Why a pairing call got no pairing.
nonisolated enum WebPairingError: Error, Equatable {
    /// No session of the sign-in the call was made for, or the backend refused it.
    case notSignedIn
    /// The backend's refusal, with its `/v4` error code.
    case refused(status: Int, code: String?)
    /// The backend could not be reached, or the session could not be refreshed just now.
    case unreachable
    /// An answer that is no pairing, such as a proxy's page.
    case unreadable
}

/// The app's three pairing calls, each under the sign-in the page was opened for. Each throws a
/// `WebPairingError`.
protocol WebPairings {
    /// What is asking, with no side effects.
    func inspect(_ code: WebLoginCode, for signIn: SignIn) async throws -> WebPairing
    /// Signs the browser in. The same device may send it again for an answer it lost.
    func approve(_ code: WebLoginCode, for signIn: SignIn) async throws -> WebPairing
    /// Refuses it. The same device may send it again too.
    func deny(_ code: WebLoginCode, for signIn: SignIn) async throws
}

nonisolated extension WebPairing: Decodable {
    private enum Key: String, CodingKey {
        case confirmationNumber = "confirmation_number"
        case client, createdAt = "created_at", expiresAt = "expires_at", expiresIn = "expires_in"
        case browser, os, city, region, country, latitude, longitude, network
    }

    /// Lenient past the number: a field that is null, out of range or unreadable is left out.
    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: Key.self)
        guard let number = Self.text(answer, .confirmationNumber) else {
            throw DecodingError.keyNotFound(Key.confirmationNumber, .init(codingPath: [], debugDescription: "no number"))
        }
        let client = try? answer.nestedContainer(keyedBy: Key.self, forKey: .client)
        self.init(
            confirmationNumber: number,
            client: WebClient(
                browser: client.flatMap { Self.text($0, .browser) },
                os: client.flatMap { Self.text($0, .os) },
                city: client.flatMap { Self.text($0, .city) },
                region: client.flatMap { Self.text($0, .region) },
                country: client.flatMap { Self.text($0, .country) },
                latitude: client.flatMap { Self.degrees($0, .latitude, within: 90) },
                longitude: client.flatMap { Self.degrees($0, .longitude, within: 180) },
                network: client.flatMap { Self.text($0, .network) }
            ),
            createdAt: Self.time(answer, .createdAt),
            expiresAt: Self.time(answer, .expiresAt),
            expiresIn: (try? answer.decodeIfPresent(Int.self, forKey: .expiresIn)).flatMap { $0 }.map { max(0, $0) }
        )
    }

    private static func text(_ container: KeyedDecodingContainer<Key>, _ key: Key) -> String? {
        let text = (try? container.decodeIfPresent(String.self, forKey: key))??.trimmingCharacters(in: .whitespacesAndNewlines)
        return text?.isEmpty == false ? text : nil
    }

    private static func degrees(_ container: KeyedDecodingContainer<Key>, _ key: Key, within limit: Double) -> Double? {
        guard let value = (try? container.decodeIfPresent(Double.self, forKey: key)) ?? nil,
              value.isFinite, (-limit...limit).contains(value) else { return nil }
        return value
    }

    private static func time(_ container: KeyedDecodingContainer<Key>, _ key: Key) -> Date? {
        guard let text = text(container, key) else { return nil }
        return TigerDuckDateFormatters.withFractional.date(from: text) ?? TigerDuckDateFormatters.withoutFractional.date(from: text)
    }
}
