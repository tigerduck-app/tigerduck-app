import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct SchoolSignInPromptTests {
    private static func shown(afterRenewalThrows error: any Error) async throws -> (banner: String?, loginError: String?) {
        var shown: (banner: String?, loginError: String?) = (nil, nil)
        try await StoredPasswordRetryTests.signedIn(refusals: 0, last: nil) { _ in
            let auth = AuthService(
                keychainHasCredentials: { true },
                notificationCenter: NotificationCenter(),
                schoolSessionIsLive: { _ in false },
                renewSchoolSignIn: { _, _, _ in throw error },
                endSchoolSession: { _ in }
            )
            let renewed = await auth.ensureAuthenticated(for: testSignIn)
            #expect(!renewed)
            shown = (auth.reauthErrorMessage, auth.loginError)
        }
        return shown
    }

    @Test("only the school saying the password is wrong asks to sign in again; a network failure, a cancellation or another answer stays quiet")
    func onlyAWrongPasswordAsksAgain() async throws {
        let refusal = SSOLoginError.loginFailed(reason: SSOPageFixtures.ssoam2WrongPassword)
        let wrong = try await Self.shown(afterRenewalThrows: refusal)
        #expect(wrong.banner == refusal.localizedDescription)
        let quiet: [any Error] = [
            URLError(.timedOut), URLError(.cancelled), URLError(.notConnectedToInternet), CancellationError(),
            SSOLoginError.signInNotAccepted, SSOLoginError.signInWaiting, SSOLoginError.invalidResponse,
            SSOLoginError.loginFormNotFound,
        ]
        for error in quiet {
            let shown = try await Self.shown(afterRenewalThrows: error)
            #expect(shown.banner == nil, "\(error)")
            #expect(shown.loginError == nil, "\(error)")
        }
    }

    @Test("the school's wrong-password message counts in either language; one that only mentions the password, a lock or no message does not")
    func wrongPasswordMessages() {
        #expect(HTMLParser.namesWrongPassword(SSOPageFixtures.ssoam2WrongPassword))
        #expect(HTMLParser.namesWrongPassword("帳號或密碼輸入錯誤。"))
        #expect(HTMLParser.namesWrongPassword("The username or password is incorrect."))
        #expect(!HTMLParser.namesWrongPassword("請先完成驗證碼再輸入密碼"))
        #expect(!HTMLParser.namesWrongPassword("Please complete the captcha before submitting your password"))
        #expect(!HTMLParser.namesWrongPassword("帳號已鎖定，請 15 分鐘後再試"))
        #expect(!HTMLParser.namesWrongPassword(""))
        #expect(!HTMLParser.namesWrongPassword(nil))
    }

    @Test("a wait or an answer that is not a wrong password reads as a failed automatic sign-in, not as a password problem")
    func quietErrorsDoNotMentionThePassword() {
        let quiet = String(localized: "common_auto_sign_in_failed")
        #expect(SSOLoginError.signInNotAccepted.localizedDescription == quiet)
        #expect(SSOLoginError.signInWaiting.localizedDescription == quiet)
        #expect(MoodleWebserviceError.signInWaiting.localizedDescription == quiet)
        #expect(MoodleWebserviceError.signInNotAccepted.recoverySuggestion == nil)
        #expect(MoodleWebserviceError.isRefusal(MoodleWebserviceError.signInNotAccepted))
        #expect(!MoodleWebserviceError.isRefusal(MoodleWebserviceError.signInWaiting))
    }
}
