import Foundation
import Testing
@testable import TigerDuck

extension SSOServiceLoginTests {
    private static let moodle = "https://moodle2.ntust.edu.tw"

    @Test("Moodle's own steps run up to the school's sign-in, which is not opened", arguments: [
        ("https://ssoam2.ntust.edu.tw/connect/authorize?state=1", "https://ssoam2.ntust.edu.tw/connect/authorize?state=1"),
        ("https://sso.example.com/connect/authorize", nil),
        (nil, nil),
    ] as [(String?, String?)])
    func moodleOpensUpToTheSchoolsSignIn(sendsTo: String?, opened: String?) async throws {
        let oidc = try #require(URL(string: Self.moodle + "/auth/oidc/"))
        SSOServerStub.reset()
        SSOServerStub.respond { request in
            switch request.url.path {
            case "/admin/tool/mobile/launch.php": .follow(to: oidc)
            case "/auth/oidc", "/auth/oidc/": sendsTo.flatMap { URL(string: $0) }.map { .follow(to: $0) } ?? .page("a token page")
            default: .page("the school's sign-in")
            }
        }

        #expect(await MoodleSignInOpening.open(in: SSOServerStub.session())?.absoluteString == opened)
        #expect(!SSOServerStub.requests.contains { $0.url.host == "ssoam2.ntust.edu.tw" })
    }
}
