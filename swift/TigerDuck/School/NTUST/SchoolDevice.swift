import Foundation

/// ssoam2 tells browsers apart by a cookie its sign-in page sets for a year, and mails the student
/// about each sign-in from one the account has not used. It keeps its session in another, on
/// `.ntust.edu.tw`, and skips its form on that alone.
nonisolated enum SchoolDevice {
    static let cookieName = "__Host-sso_device"
    static let host = "ssoam2.ntust.edu.tw"

    static func isIdentity(_ cookie: HTTPCookie) -> Bool {
        cookie.name == cookieName && cookie.domain == host
    }

    static func isSession(_ cookie: HTTPCookie) -> Bool { cookie.name == "AuthServer" }

    /// Runs a sign-in whose cookies go to `jar` on the session and as the device `school` holds, so
    /// that it posts no password while that session lives, and leaves both with one identity: the
    /// one another sign-in gave `school` meanwhile, else the one this one ends with.
    static func signingIn<T>(
        from jar: HTTPCookieStorage, sharedWith school: HTTPCookieStorage, _ signIn: () async throws -> T
    ) async rethrows -> T {
        let known = identity(in: school)?.value
        share(from: school, with: jar)
        school.cookies?.filter(isSession).forEach(jar.setCookie)
        defer {
            if identity(in: school)?.value == known {
                share(from: jar, with: school)
            } else {
                share(from: school, with: jar)
            }
        }
        return try await signIn()
    }

    private static func identity(in jar: HTTPCookieStorage) -> HTTPCookie? {
        jar.cookies?.first(where: isIdentity)
    }

    private static func share(from jar: HTTPCookieStorage, with other: HTTPCookieStorage) {
        if let identity = identity(in: jar) { other.setCookie(identity) }
    }
}
