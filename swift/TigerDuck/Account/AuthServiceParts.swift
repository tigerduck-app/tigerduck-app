import Foundation
#if os(iOS)
import UserNotifications
#endif

struct AuthServiceDependencies {
    let keychainHasCredentials: () -> Bool
    let moodleTokens: MoodleTokenService
    let schoolSignIn: (_ studentId: String, _ password: String, _ signIn: SignIn) async throws -> Bool
    let schoolSessionIsLive: (_ signIn: SignIn) async -> Bool
    let renewSchoolSignIn: (_ studentId: String, _ password: String, _ signIn: SignIn) async throws -> Bool
    let retrySchoolSignIn: (
        _ studentId: String, _ password: String, _ signIn: SignIn, _ mayPost: () -> Bool
    ) async throws -> Bool
    let endSchoolSession: @MainActor (_ departingStudentId: String?) -> Void
    let now: () -> Date
    let retrySleep: @Sendable (Duration) async -> Void
    let demo: DemoAccount
}

struct AuthStatus {
    var isReauthenticating = false
    var reauthErrorMessage: String?
    var isLoggingIn = false
    var loginError: String?
}

struct CredentialMirror {
    var revision = KeychainRevision()
    var lastKnown: Bool?
}

struct AuthServiceHooks {
    var authTokenManager: AuthTokenManager?
    var onV3SignedIn: (() -> Void)?
    var signOutStoredAccount: (() async -> Void)?
    #if os(iOS)
    var accountNotifications: any DeliveredNotificationCenter = UNUserNotificationCenter.current()
    #endif
    var beginSignOutBackgroundTask: @Sendable () async -> @Sendable () async -> Void = {
        await AuthTokenManager.beginBackgroundTask(named: "Sign-out")
    }
    var clearAllCachedPages: @MainActor () async -> Void = {}
}

enum SchoolSignIn {
    /// ssoam2's own page, which shows its form only without a session; each school site then signs
    /// itself in through that session.
    static let ssoSignInPage = URL.knownGood("https://ssoam2.ntust.edu.tw/")

    /// The password takes the school over a second to check, time enough to open what follows it.
    static func signIn(studentId: String, password: String, for signIn: SignIn) async throws -> Bool {
        await MoodleSignInOpening.shared.start()
        return try await SSOLoginService.ensureServiceLogin(
            session: NTUSTSessionManager.shared.session,
            serviceURL: ssoSignInPage,
            studentId: studentId,
            password: password,
            for: signIn,
            interactive: true
        )
    }

    static func renew(studentId: String, password: String, for signIn: SignIn) async throws -> Bool {
        try await SSOLoginService.ensureServiceLogin(
            session: NTUSTSessionManager.shared.session,
            serviceURL: ssoSignInPage,
            studentId: studentId,
            password: password,
            for: signIn
        )
    }

    static func retry(
        studentId: String, password: String, for signIn: SignIn, mayPost: () -> Bool
    ) async throws -> Bool {
        try await SSOLoginService.signInAgain(
            session: NTUSTSessionManager.shared.session,
            serviceURL: ssoSignInPage,
            studentId: studentId,
            password: password,
            for: signIn,
            mayPost: mayPost
        ).leavesSchoolSignedIn
    }
}
