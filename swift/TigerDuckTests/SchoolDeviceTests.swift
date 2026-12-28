import Foundation
import Testing
@testable import TigerDuck

struct SchoolDeviceTests {
    static func identity(_ value: String) throws -> HTTPCookie {
        try #require(HTTPCookie(properties: [
            .domain: "ssoam2.ntust.edu.tw", .path: "/", .name: SchoolDevice.cookieName, .value: value,
            .secure: "TRUE", .expires: Date(timeIntervalSinceNow: 86_400),
        ]))
    }

    static func ssoSession(_ value: String = "live") throws -> HTTPCookie {
        try #require(HTTPCookie(properties: [
            .domain: ".ntust.edu.tw", .path: "/", .name: "AuthServer", .value: value,
        ]))
    }

    private static func jar(_ identities: [String]) throws -> HTTPCookieStorage {
        let jar = HTTPCookieStorage.sharedCookieStorage(forGroupContainerIdentifier: "test.\(UUID().uuidString)")
        jar.cookieAcceptPolicy = .always
        for value in identities { jar.setCookie(try identity(value)) }
        return jar
    }

    @Test("Moodle's sign-in goes as the device the school's jar holds, and both keep the one it ends with", arguments: [
        (["school"], [], nil, "school"), (["school"], ["moodle"], nil, "school"),
        ([], [], "issued", "issued"), (["school"], ["moodle"], "issued", "issued"),
    ] as [([String], [String], String?, String)])
    func bothJarsEndWithOneIdentity(school: [String], moodle: [String], issued: String?, expected: String) async throws {
        let (schoolJar, moodleJar) = (try Self.jar(school), try Self.jar(moodle))

        try await SchoolDevice.signingIn(from: moodleJar, sharedWith: schoolJar) {
            #expect(moodleJar.cookies?.map(\.value) == school)
            if let issued { moodleJar.setCookie(try Self.identity(issued)) }
        }

        #expect([schoolJar, moodleJar].map { $0.cookies?.map(\.value) } == [[expected], [expected]])
    }

    @Test("an identity another sign-in gave the school's jar meanwhile is kept", arguments: [["school"], []])
    func aSignInMeanwhileKeepsItsIdentity(school: [String]) async throws {
        let (schoolJar, moodleJar) = (try Self.jar(school), try Self.jar(["moodle"]))

        try await SchoolDevice.signingIn(from: moodleJar, sharedWith: schoolJar) {
            schoolJar.setCookie(try Self.identity("newer"))
        }

        #expect([schoolJar, moodleJar].map { $0.cookies?.map(\.value) } == [["newer"], ["newer"]])
    }

    @Test("Moodle's sign-in goes on the school's live session, which another account's never replaces")
    func moodleSignsInOnTheSchoolsSession() async throws {
        let (schoolJar, moodleJar) = (try Self.jar(["school"]), try Self.jar([]))
        moodleJar.setCookie(try Self.ssoSession("another account's"))
        schoolJar.setCookie(try Self.ssoSession())

        try await SchoolDevice.signingIn(from: moodleJar, sharedWith: schoolJar) {
            #expect(moodleJar.cookies?.filter(SchoolDevice.isSession).map(\.value) == ["live"])
            moodleJar.setCookie(try Self.ssoSession("Moodle's"))
        }

        #expect(schoolJar.cookies?.filter(SchoolDevice.isSession).map(\.value) == ["live"])
    }

    @Test("dropping Moodle's sign-in keeps the device the school knows")
    func droppingMoodlesSignInKeepsTheIdentity() throws {
        let jar = try Self.jar(["known"])
        jar.setCookie(try Self.ssoSession())

        MoodleTokenService.dropSignInCookies(from: jar)

        #expect(jar.cookies?.map(\.value) == ["known"])
    }

    @Test("a sign-out empties the jar but keeps the device the school knows")
    func aSignOutKeepsTheIdentity() async throws {
        let jar = try Self.jar(["known"])
        jar.setCookie(try Self.ssoSession())
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }

        NTUSTSessionManager.cancelTasks(of: session, thenEmpty: jar)

        #expect(jar.cookies?.map(\.value) == ["known"])
    }
}
