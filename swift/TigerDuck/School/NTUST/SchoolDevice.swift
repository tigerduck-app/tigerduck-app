import Foundation

/// ssoam2 tells browsers apart by a cookie its sign-in page sets for a year, and mails the student
/// about each sign-in from one the account has not used.
nonisolated enum SchoolDevice {
    static let cookieName = "__Host-sso_device"
    static let host = "ssoam2.ntust.edu.tw"

    static func isIdentity(_ cookie: HTTPCookie) -> Bool {
        cookie.name == cookieName && cookie.domain == host
    }

    /// Runs a sign-in whose cookies go to `jar` as the device `school` holds, and leaves both with
    /// the identity the sign-in ends with.
    static func signingIn<T>(
        from jar: HTTPCookieStorage, sharedWith school: HTTPCookieStorage, _ signIn: () async throws -> T
    ) async rethrows -> T {
        share(from: school, with: jar)
        defer { share(from: jar, with: school) }
        return try await signIn()
    }

    private static func share(from jar: HTTPCookieStorage, with other: HTTPCookieStorage) {
        guard let identity = jar.cookies?.first(where: isIdentity) else { return }
        other.setCookie(identity)
    }
}
