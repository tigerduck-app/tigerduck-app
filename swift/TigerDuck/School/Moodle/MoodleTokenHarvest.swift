import Foundation

nonisolated enum MoodleTokenHarvest {
    static let ssoBaseURL = URL(string: "https://ssoam2.ntust.edu.tw")!
    private static let service = "moodle_mobile_app"
    private static let urlScheme = "moodlemobile"
    private static let mobileUA = (
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 "
        + "MoodleMobile 5.1.1 (51100)"
    )

    /// The shared cookie store keeps SSO anti-forgery and correlation cookies across the
    /// launch.php -> login -> authorize redirects; a private jar on Apple's URLSession stack drops
    /// them, and the credential POST bounces to /account/login as a false rejection.
    static func harvestConfiguration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = SchoolSessions.resourceTimeout
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpAdditionalHeaders = [
            "User-Agent": mobileUA,
            "Accept":
                "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            "Accept-Language": "zh-TW,zh;q=0.9,en-US;q=0.8,en;q=0.7",
        ]
        return config
    }

    static func performOidcLogin(
        studentId: String,
        password: String
    ) async throws -> MoodleTokenService.TokenTriple {
        let schoolJar = await NTUSTSessionManager.shared.ntustCookieJar
        return try await SchoolDevice.signingIn(from: .shared, sharedWith: schoolJar) {
            try await harvest(studentId: studentId, password: password)
        }
    }

    fileprivate static func launchURL() throws -> URL {
        let passport = Int.random(in: 0..<1000)
        var launchComps = URLComponents(
            url: AppConstants.moodleBaseURL.appendingPathComponent("admin/tool/mobile/launch.php"),
            resolvingAgainstBaseURL: false,
        )!
        launchComps.queryItems = [
            URLQueryItem(name: "service", value: service),
            URLQueryItem(name: "passport", value: String(passport)),
            URLQueryItem(name: "urlscheme", value: urlScheme),
        ]
        guard let launchURL = launchComps.url else {
            throw MoodleWebserviceError.malformedResponse(detail: "invalid launch URL")
        }
        return launchURL
    }

    private static func harvest(studentId: String, password: String) async throws -> MoodleTokenService.TokenTriple {
        let session = SchoolSessions.pinned(harvestConfiguration())
        defer { session.invalidateAndCancel() }
        let start = if let opened = await MoodleSignInOpening.shared.take() { opened } else { try launchURL() }
        let (initialData, initialResp) = try await dataTask(
            session: session,
            request: URLRequest(url: start),
        )
        try assertOK(response: initialResp, data: initialData)
        guard let initialURL = (initialResp as? HTTPURLResponse)?.url else {
            throw MoodleWebserviceError.malformedResponse(detail: "missing initial response URL")
        }
        return try await resolveTokenTriple(
            session: session,
            data: initialData,
            responseURL: initialURL,
            studentId: studentId,
            password: password,
            remainingSteps: 6,
        )
    }

    private static func dataTask(
        session: URLSession,
        request: URLRequest,
        delegate: (any URLSessionTaskDelegate & Sendable)? = nil,
    ) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request, delegate: delegate)
        } catch let urlError as URLError {
            throw MoodleWebserviceError.network(urlError)
        }
    }

    private static func assertOK(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw MoodleWebserviceError.transientNetwork(
                underlying: "No HTTP response",
            )
        }
        if http.statusCode != 200 {
            if let moodleError = MoodleWebserviceError.from(jsonData: data) {
                throw moodleError
            }
            throw MoodleWebserviceError.httpStatus(code: http.statusCode)
        }
    }

    private static func urlEncodedForm(_ fields: [String: String]) -> Data? {
        urlEncodedForm(fields.map { ($0.key, $0.value) })
    }

    private static func urlEncodedForm(_ fields: [(String, String)]) -> Data? {
        let unreserved = CharacterSet(
            charactersIn:
                "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~",
        )
        let pairs: [String] = fields.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: unreserved) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
            return "\(k)=\(v)"
        }
        return pairs.joined(separator: "&").data(using: .utf8)
    }

    static func resolveTokenTriple(
        session: URLSession,
        data: Data,
        responseURL: URL,
        studentId: String,
        password: String,
        remainingSteps: Int,
        hasPostedPassword: Bool = false,
    ) async throws -> MoodleTokenService.TokenTriple {
        guard remainingSteps > 0 else {
            throw MoodleWebserviceError.malformedResponse(
                detail: "OIDC flow exceeded maximum step count",
            )
        }

        let html = String(data: data, encoding: .utf8) ?? ""

        if let b64 = MoodleSSOPage.extractMoodleMobileToken(from: html) {
            return try MoodleTokenService.decodeTokenTriple(from: b64)
        }

        if let bridge = MoodleSSOPage.parseOIDCBridge(from: html) {
            guard CredentialPost.isSchoolTarget(bridge.action) else {
                throw MoodleWebserviceError.malformedResponse(detail: "OIDC bridge posts over plain HTTP")
            }
            var bridgeReq = URLRequest(url: bridge.action)
            bridgeReq.httpMethod = "POST"
            bridgeReq.setValue(
                "application/x-www-form-urlencoded",
                forHTTPHeaderField: "Content-Type",
            )
            bridgeReq.httpBody = urlEncodedForm(bridge.payload)
            let (nextData, nextResp) = try await dataTask(
                session: session, request: bridgeReq, delegate: CredentialPostDelegate()
            )
            try assertOK(response: nextResp, data: nextData)
            guard let nextURL = (nextResp as? HTTPURLResponse)?.url else {
                throw MoodleWebserviceError.malformedResponse(detail: "missing bridge response URL")
            }
            return try await resolveTokenTriple(
                session: session,
                data: nextData,
                responseURL: nextURL,
                studentId: studentId,
                password: password,
                remainingSteps: remainingSteps - 1,
                hasPostedPassword: hasPostedPassword,
            )
        }

        if responseURL.host == "ssoam2.ntust.edu.tw" {
            guard !hasPostedPassword else {
                throw MoodleWebserviceError.malformedResponse(detail: "SSO asked again for a password it had taken")
            }
            let fields = MoodleSSOPage.parseSSOLoginFields(from: html)
            if fields.antiforgery.isEmpty {
                throw MoodleWebserviceError.malformedResponse(
                    detail: "SSO login form missing anti-forgery token",
                )
            }

            let postURL = URL(string: fields.action, relativeTo: responseURL)?
                .absoluteURL ?? ssoBaseURL
            guard CredentialPost.isSignInTarget(postURL) else {
                throw MoodleWebserviceError.malformedResponse(
                    detail: "SSO login form posts outside ssoam2",
                )
            }
            var postReq = URLRequest(url: postURL)
            postReq.httpMethod = "POST"
            postReq.setValue(
                "application/x-www-form-urlencoded",
                forHTTPHeaderField: "Content-Type",
            )
            postReq.setValue(responseURL.absoluteString, forHTTPHeaderField: "Referer")
            postReq.setValue(
                ssoBaseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")),
                forHTTPHeaderField: "Origin",
            )
            postReq.httpBody = urlEncodedForm([
                ("__RequestVerificationToken", fields.antiforgery),
                ("Username", studentId),
                ("Password", password),
                ("captcha", ""),
                ("cf-turnstile-response", ""),
                ("h-captcha-response", ""),
                ("g-recaptcha-response", ""),
                ("ClientId", fields.clientId),
                ("ReturnUrl", fields.returnUrl),
                ("Uri", fields.uri),
            ])
            SchoolPasswordPosts.noteStoredPasswordPosted()
            let (nextData, nextResp) = try await dataTask(
                session: session, request: postReq, delegate: SchoolPasswordPosts.postDelegate()
            )
            let nextHTML = String(data: nextData, encoding: .utf8) ?? ""
            if SchoolPasswordPosts.tookPassword(nextResp, page: nextHTML) { SchoolPasswordPosts.noteTaken() }
            try assertOK(response: nextResp, data: nextData)
            guard let nextURL = (nextResp as? HTTPURLResponse)?.url else {
                throw MoodleWebserviceError.malformedResponse(detail: "missing login response URL")
            }
            // The school refuses a password at /account/login, or with a redirect to / that shows the
            // form again with its error.
            if nextURL.absoluteString.contains("/account/login") || HTMLParser.isSSOLoginPage(html: nextHTML, url: nextURL),
               MoodleSSOPage.extractMoodleMobileToken(from: nextHTML) == nil,
               MoodleSSOPage.parseOIDCBridge(from: nextHTML) == nil {
                let reason = HTMLParser.loginErrorMessage(in: nextHTML)
                throw HTMLParser.namesWrongPassword(reason)
                    ? MoodleWebserviceError.ssoLoginRejected(reason: reason) : MoodleWebserviceError.signInNotAccepted
            }
            var triple = try await resolveTokenTriple(
                session: session,
                data: nextData,
                responseURL: nextURL,
                studentId: studentId,
                password: password,
                remainingSteps: remainingSteps - 1,
                hasPostedPassword: true,
            )
            triple.postedPassword = true
            return triple
        }

        throw MoodleWebserviceError.malformedResponse(
            detail: "unexpected OIDC page: \(responseURL.absoluteString)",
        )
    }
}

/// Moodle's own steps of a sign-in, from its launch page to the redirect to ssoam2, which need
/// nothing from the school's sign-in and so run while the school checks the password.
actor MoodleSignInOpening {
    static let shared = MoodleSignInOpening()

    private var opened: (task: Task<URL?, Never>, at: ContinuousClock.Instant)?
    /// Moodle forgets the sign-in it opened after five minutes.
    private static let lifetime: Duration = .seconds(120)

    func forget() {
        opened?.task.cancel()
        opened = nil
    }

    func start() {
        forget()
        opened = (Task {
            let session = SchoolSessions.pinned(MoodleTokenHarvest.harvestConfiguration())
            defer { session.finishTasksAndInvalidate() }
            return await Self.open(in: session)
        }, .now)
    }

    func take() async -> URL? {
        guard let opened else { return nil }
        self.opened = nil
        guard ContinuousClock.now - opened.at < Self.lifetime else { return nil }
        return await opened.task.value
    }

    /// The address at ssoam2 Moodle sends the sign-in to; nil when it asked for none.
    static func open(in session: URLSession) async -> URL? {
        let stop = NoRedirectSessionDelegate { $0?.host == SchoolDevice.host }
        guard let launch = try? MoodleTokenHarvest.launchURL(),
              let (_, response) = try? await session.data(from: launch, delegate: stop),
              let http = response as? HTTPURLResponse, (300..<400).contains(http.statusCode),
              let next = http.value(forHTTPHeaderField: "Location").flatMap({ URL(string: $0, relativeTo: http.url) }),
              CredentialPost.isSignInTarget(next) else { return nil }
        return next.absoluteURL
    }
}
