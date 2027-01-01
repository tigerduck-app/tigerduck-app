import Foundation
import TigerDuckCore

nonisolated enum MoodleWebserviceClient {
    static let webservicePath = "/webservice/rest/server.php"
    static let connections = 6
    static let session: URLSession = {
        let userAgent = (
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) "
            + "AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 "
            + "MoodleMobile 5.1.1 (51100)"
        )
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.httpMaximumConnectionsPerHost = connections
        config.httpAdditionalHeaders = [
            "User-Agent": userAgent,
            "Accept-Language": "zh-TW,zh;q=0.9,en-US;q=0.8,en;q=0.7",
        ]
        return SchoolSessions.pinned(config)
    }()

    /// The sign-in whose token the running request body holds, set by `withRenewingToken`. `call`
    /// sends nothing once it has ended.
    @TaskLocal static var signIn: SignIn?

    struct TokenSource: Sendable {
        let stored: @Sendable () async -> String?
        let renew: @Sendable (_ rejected: String?) async throws -> String
        var signIn: SignIn? = nil

        static func keychain(for signIn: SignIn) -> TokenSource {
            TokenSource(
                stored: { await MoodleTokenService.shared.currentToken(for: signIn) },
                renew: { try await MoodleTokenService.shared.refreshTokenIfNeeded(replacing: $0, for: signIn) },
                signIn: signIn
            )
        }

        /// Renewal signs in whichever account is current, so a caller whose sign-in ended stops
        /// before reading or renewing a token.
        func bound(to signIn: SignIn) -> TokenSource {
            TokenSource(
                stored: { signIn.isCurrent ? await stored() : nil },
                renew: { rejected in
                    guard signIn.isCurrent else { throw CancellationError() }
                    return try await renew(rejected)
                },
                signIn: signIn
            )
        }

        /// For a request that is asked again when it fails: a renewal posts the stored password,
        /// and a post whose answer was lost must not be followed by another.
        var withoutRenewal: TokenSource {
            TokenSource(stored: stored, renew: { _ in throw MoodleWebserviceError.invalidToken }, signIn: signIn)
        }
    }

    /// An access error gets one more try with the same token: Moodle answers an expired token
    /// with `accessexception` once and deletes it, then answers `invalidtoken`. A function the
    /// site does not allow fails the same way twice and starts no renewal.
    static func withRenewingToken<T>(
        _ tokens: TokenSource,
        _ body: (String) async throws -> T
    ) async throws -> T {
        try await $signIn.withValue(tokens.signIn) { try await renewingToken(tokens, body) }
    }

    private static func renewingToken<T>(
        _ tokens: TokenSource,
        _ body: (String) async throws -> T
    ) async throws -> T {
        let token = if let stored = await tokens.stored() { stored } else { try await tokens.renew(nil) }
        do {
            do {
                return try await body(token)
            } catch MoodleWebserviceError.accessDenied {
                return try await body(token)
            }
        } catch MoodleWebserviceError.invalidToken {
            return try await body(try await tokens.renew(token))
        }
    }

    /// A Moodle error body throws its case whatever the HTTP status, since Moodle sends most
    /// errors with a 200. A 503 with `Retry-After` is Moodle's CLI maintenance page, which an
    /// upgrade shows for every request.
    static func call<T: Decodable & Sendable>(
        _ function: String,
        params: [(String, String)] = [],
        token: String,
        as type: T.Type,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> T {
        guard var components = URLComponents(url: siteURL, resolvingAgainstBaseURL: false) else {
            throw MoodleWebserviceError.malformedResponse(detail: "invalid base URL")
        }
        components.path = webservicePath
        components.queryItems = [
            URLQueryItem(name: "moodlewsrestformat", value: "json"),
            URLQueryItem(name: "wsfunction", value: function),
        ]
        guard let url = components.url else {
            throw MoodleWebserviceError.malformedResponse(detail: "invalid webservice URL for \(function)")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formCarrying(token: token, params)

        let data: Data
        let response: URLResponse
        if let signIn, !signIn.isCurrent { throw CancellationError() }
        do {
            (data, response) = try await MoodleTraffic.shared.track { try await session.data(for: request, delegate: CredentialPostDelegate()) }
        } catch let urlError as URLError {
            throw MoodleWebserviceError.network(urlError)
        }
        guard let http = response as? HTTPURLResponse else {
            throw MoodleWebserviceError.malformedResponse(detail: "No HTTP response")
        }
        let status = http.statusCode
        guard status != 429 else { throw MoodleWebserviceError.httpStatus(code: status) }
        let underMaintenance = status == 503 && http.value(forHTTPHeaderField: "Retry-After") != nil
        return try await Task.detached(priority: .userInitiated) {
            if let moodleError = MoodleWebserviceError.from(jsonData: data) { throw moodleError }
            if underMaintenance { throw MoodleWebserviceError.siteMaintenance }
            guard status == 200 else { throw MoodleWebserviceError.httpStatus(code: status) }
            do {
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                throw MoodleWebserviceError.malformedResponse(detail: "Unable to decode \(function): \(error)")
            }
        }.value
    }

    static let togetherFunction = "tool_mobile_call_external_functions"

    /// One call of `function` for each of `arguments`, all in one request, and the answers in that
    /// order; nil for one Moodle refused. Moodle runs none after a refused one, so those go again,
    /// and stay nil when that fails.
    static func callTogether<Arguments: Encodable & Sendable, T: Decodable & Sendable>(
        _ function: String,
        arguments: [Arguments],
        token: String,
        as type: T.Type,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> [T?] {
        let encoded = try arguments.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
        var answers: [T?] = []
        while answers.count < encoded.count {
            let params = encoded.dropFirst(answers.count).enumerated().flatMap { index, arguments in
                [("requests[\(index)][function]", function), ("requests[\(index)][arguments]", arguments)]
            }
            do {
                let answered = try await call(
                    togetherFunction, params: params, token: token, as: TogetherAnswer<T>.self, session: session, siteURL: siteURL
                ).responses
                guard !answered.isEmpty else {
                    throw MoodleWebserviceError.malformedResponse(detail: "no answer to \(function) in \(togetherFunction)")
                }
                answers += answered.map(\.answer)
            } catch where !answers.isEmpty {
                return answers + Array(repeating: nil, count: encoded.count - answers.count)
            }
        }
        return answers
    }

    /// Server and proxy access logs keep URLs, so a token goes only in a form body.
    static func formCarrying(token: String, as field: String = "wstoken", _ params: [(String, String)] = []) -> Data {
        Data(formBody([(field, token)] + params).utf8)
    }

    static func formBody(_ params: [(String, String)]) -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~")
        return params.map { key, value in
            let encodedKey = key.addingPercentEncoding(withAllowedCharacters: unreserved) ?? key
            let encodedValue = value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
            return "\(encodedKey)=\(encodedValue)"
        }
        .joined(separator: "&")
    }
}

/// Each call's own answer comes as JSON in a string.
nonisolated private struct TogetherAnswer<T: Decodable & Sendable>: Decodable, Sendable {
    struct Response: Decodable, Sendable {
        let answer: T?

        private enum CodingKeys: String, CodingKey {
            case error, data
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let data = try container.decode(Bool.self, forKey: .error) ? nil : container.decodeIfPresent(String.self, forKey: .data)
            answer = data.flatMap { try? JSONDecoder().decode(T.self, from: Data($0.utf8)) }
        }
    }

    let responses: [Response]
}

nonisolated struct MoodleEnrolledCourse: Codable, Sendable {
    let id: Int
    let fullname: String
    let shortname: String
    let idnumber: String
    let startDate: Date?
    let endDate: Date?

    var courseNo: String {
        guard semester.isEmpty == false else { return "" }
        return String(idnumber.dropFirst(4))
    }

    var semester: String {
        AcademicTerm.codePrefix(ofMoodleId: idnumber) ?? ""
    }

    fileprivate var rawSemesterPrefix: String {
        semester.isEmpty ? "" : String(idnumber.prefix(4))
    }
}

extension MoodleEnrolledCourse {
    private static let courseNoToken = /(?:3?[A-Z]{2,3}|3[A-Z])[0-9][A-Z0-9]{5,6}/

    var courseNos: [String] {
        guard !courseNo.isEmpty else { return [] }
        var seen: Set<String> = [courseNo]
        return [courseNo] + fullname
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .compactMap { $0.wholeMatch(of: Self.courseNoToken).map { String($0.output) } }
            .filter { seen.insert($0).inserted }
    }

    var idnumbers: [String] { courseNos.map { rawSemesterPrefix + $0 } }
}
