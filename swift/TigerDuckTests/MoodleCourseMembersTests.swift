import Foundation
import os
#if os(iOS)
import SwiftUI
import UIKit
#endif
import Testing
@testable import TigerDuck

@MainActor
struct MoodleCourseMembersTests {
    private nonisolated static let courseId = 20119
    private nonisolated static let ownId = 42

    private nonisolated static func member(
        _ id: Int,
        _ fullName: String,
        idNumber: String? = nil,
        roles: [String] = ["student"],
        email: String? = nil,
        groups: [String] = [],
        fields: [MoodleMember.Field] = []
    ) -> MoodleMember {
        member(
            id, fullName, idNumber: idNumber, email: email, groups: groups, fields: fields,
            roleDetails: roles.enumerated().map { MoodleMember.Role(shortName: $0.element, name: "", sortOrder: $0.offset) }
        )
    }

    private nonisolated static func member(
        _ id: Int,
        _ fullName: String,
        idNumber: String? = nil,
        email: String? = nil,
        groups: [String] = [],
        fields: [MoodleMember.Field] = [],
        roleDetails: [MoodleMember.Role]
    ) -> MoodleMember {
        MoodleMember(
            id: id, fullName: fullName, idNumber: idNumber, email: email, groups: groups,
            roles: roleDetails, pictureURL: nil, description: "", interests: [], fields: fields
        )
    }

    private nonisolated static let png = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=")!
    private nonisolated static let largePNG = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGO4YGAAAAMEATF0v3V3AAAAAElFTkSuQmCC")!

    private nonisolated static let me = member(ownId, "B11399001 @ Tiger Duck", idNumber: "B11399001")
    private nonisolated static let classmate = member(43, "B11399002 @ Duck Tiger", idNumber: "B11399002")

    private final class Site: @unchecked Sendable {
        private let lock = NSLock()
        private var _functions: Set<String> = [MoodleCourseMembersService.membersFunction]
        private var _list = MoodleMemberList(ownId: MoodleCourseMembersTests.ownId, members: [me, classmate])
        private var _calls: [Int] = []
        private var _picture = MoodleCourseMembersTests.png
        private var _largePicture: Data? = MoodleCourseMembersTests.largePNG
        private var _pictureCalls: [URL] = []

        func set(functions: Set<String>? = nil, members: [MoodleMember]? = nil, picture: Data? = nil) {
            lock.withLock {
                if let functions { _functions = functions }
                if let members { _list.members = members }
                if let picture { _picture = picture }
            }
        }

        func setLargePicture(_ data: Data?) {
            lock.withLock { _largePicture = data }
        }

        var calls: [Int] { lock.withLock { _calls } }
        var pictureCalls: [URL] { lock.withLock { _pictureCalls } }

        func api(before: @escaping @Sendable () async throws -> Void = {}) -> MoodleCourseAPI {
            MoodleCourseAPI(
                functions: { self.lock.withLock { self._functions } },
                forums: { _ in [] },
                discussions: { _, _ in [] },
                markViewed: { _, _ in },
                members: { courseId in
                    self.lock.withLock { self._calls.append(courseId) }
                    try await before()
                    return self.lock.withLock { self._list }
                },
                picture: { url in
                    self.lock.withLock { self._pictureCalls.append(url) }
                    try await before()
                    let answer = self.lock.withLock { url.lastPathComponent.hasPrefix("f3") ? self._largePicture : self._picture }
                    guard let answer else { throw MoodleWebserviceError.transientNetwork(underlying: "offline") }
                    return answer
                }
            )
        }
    }

    @MainActor
    private final class Folder {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MoodleCourseMembersTests-\(UUID().uuidString)", isDirectory: true)
        lazy var cache = TestCache(
            cacheDir: root.appendingPathComponent("cache", isDirectory: true),
            persistentDir: root.appendingPathComponent("persistent", isDirectory: true)
        )

        deinit { try? FileManager.default.removeItem(at: root) }
    }

    private static func store(
        _ folder: Folder,
        site: Site,
        account: String = "B11399001",
        signedIn: TestSignIn = TestSignIn(),
        before: @escaping @Sendable () async throws -> Void = {},
        now: @escaping () -> Date = { Date() }
    ) -> MoodleCourseStore {
        MoodleCourseStore(
            courseId: courseId,
            termCourseIds: [courseId],
            context: MoodleCacheContext(
                account: account, cache: folder.cache.moodle, signIn: signedIn.signIn, now: now
            ),
            api: site.api(before: before)
        )
    }

    private func cached(_ folder: Folder, account: String = "B11399001") -> MoodleMemberList? {
        folder.cache.moodle.loadMoodleData(MoodleMemberList.self, name: "courses/\(Self.courseId)/members", account: account)?.value
    }

    @Test("the members a refresh brings show from the cache the next time, for that account only")
    func cacheFirst() async {
        let folder = Folder()
        let site = Site()
        await Self.store(folder, site: site).refreshMembers()
        #expect(site.calls == [Self.courseId])

        let again = Self.store(folder, site: Site())
        #expect(again.members.value?.members.map(\.id) == [Self.ownId, 43])
        #expect(again.sectionRows == [MoodleSectionRow(kind: .members, count: 2, hasUnread: false)])
        #expect(Self.store(folder, site: Site(), account: "B11399002").members.value == nil)
    }

    @Test("an answer that lands after a sign-out is neither shown nor kept")
    func signOutWhileFetching() async throws {
        let folder = Folder()
        let signedIn = TestSignIn()
        let answer = ManualSleeper()
        let store = Self.store(folder, site: Site(), signedIn: signedIn) { await answer.sleep(for: .zero) }

        let refresh = Task { await store.refreshMembers() }
        try await answer.waitUntilArmed()
        #expect(store.members.isRefreshing)
        signedIn.signOut()
        await answer.fire()
        await refresh.value

        #expect(store.members.value == nil)
        #expect(cached(folder) == nil)
    }

    @Test("a post's author is found among the cached members by their Moodle user")
    func authorAmongMembers() async {
        let folder = Folder()
        let store = Self.store(folder, site: Site())
        #expect(store.member(43) == nil)

        await store.refreshMembers()

        #expect(store.member(43) == Self.classmate)
        #expect(store.member(999) == nil)
        #expect(store.member(nil) == nil)
    }

    @Test("signing out deletes the members")
    func signOutClearsThem() async {
        let folder = Folder()
        await Self.store(folder, site: Site()).refreshMembers()
        #expect(cached(folder) != nil)

        await withExclusiveRealDefaults { folder.cache.forgetAccount() }

        #expect(cached(folder) == nil)
        #expect(Self.store(folder, site: Site()).sectionRows.isEmpty)
    }

    @Test("a site that does not allow the members call hides the row without asking for members")
    func gatedByFunctions() async {
        let folder = Folder()
        let site = Site()
        site.set(functions: [MoodleForumService.forumsFunction])
        let store = Self.store(folder, site: site)

        await store.refreshMembers()

        #expect(site.calls.isEmpty)
        #expect(store.sectionRows.isEmpty)
        #expect(store.members.status == .ok)
    }

    @Test("a course that keeps its participants from the account hides the row instead of failing each time")
    func participantsHidden() async {
        let folder = Folder()
        let hidden = Self.store(folder, site: Site()) {
            throw MoodleWebserviceError.malformedResponse(detail: MoodleCourseMembersService.hiddenCode)
        }
        await hidden.refreshMembers()
        #expect(hidden.members.status == .ok)
        #expect(hidden.members.value?.members == [])
        #expect(hidden.sectionRows.isEmpty)

        let broken = Self.store(folder, site: Site()) {
            throw MoodleWebserviceError.malformedResponse(detail: "errorcoursecontextnotvalid")
        }
        await broken.refreshMembers()
        #expect(broken.members.status == .failed)
    }

    @Test("the row counts everyone the account can see, itself included, and hides with no one else", arguments: [
        ([
            MoodleCourseMembersTests.me, MoodleCourseMembersTests.classmate,
            MoodleCourseMembersTests.member(44, "Tiger Teacher", roles: ["editingteacher"]),
        ], 3),
        ([MoodleCourseMembersTests.me, MoodleCourseMembersTests.classmate], 2),
        ([MoodleCourseMembersTests.classmate], 1),
        ([MoodleCourseMembersTests.me], nil),
        ([], nil),
    ] as [([MoodleMember], Int?)])
    func rowCount(members: [MoodleMember], count: Int?) async {
        let folder = Folder()
        let site = Site()
        site.set(members: members)
        let store = Self.store(folder, site: site)

        await store.refreshMembers()

        #expect(store.sectionRows == count.map { [MoodleSectionRow(kind: .members, count: $0, hasUnread: false)] } ?? [])
    }

    @Test("a refresh that empties the list takes the row with it and leaves the screen empty")
    func emptiedListHidesTheRow() async {
        let folder = Folder()
        let site = Site()
        let store = Self.store(folder, site: site)
        await store.refreshMembers()
        #expect(!store.sectionRows.isEmpty)

        site.set(members: [])
        await store.refreshMembers()

        #expect(store.sectionRows.isEmpty)
        guard case .sections(let sections) = MoodleMembersView.Content(
            list: store.members.value, isRefreshing: false, failure: nil, query: ""
        ) else {
            Issue.record("an emptied list is not an empty state")
            return
        }
        #expect(sections.isEmpty)
    }

    @Test("members count as fresh for 30 minutes, then the section fetches them again")
    func freshFor30Minutes() async {
        let folder = Folder()
        let fetched = Date(timeIntervalSince1970: 1_800_000_000)
        await Self.store(folder, site: Site(), now: { fetched }).refreshMembers()

        for (age, fresh) in [(0.0, true), (29 * 60, true), (30 * 60, false), (2 * 3_600, false)] {
            let now = fetched + age
            let reopened = Self.store(folder, site: Site(), now: { now })
            let wait = MoodleRefreshTimer.wait(
                fetchedAt: reopened.membersFetchedAt, lastTry: nil, ttl: reopened.members.ttl, now: now
            )
            #expect(reopened.members.ttl == 30 * 60)
            #expect((wait > 0) == fresh, "age \(age)")
            #expect(reopened.members.status == (fresh ? .ok : .unknown), "age \(age)")
        }
    }

    @Test("a failed refresh keeps the list it had, and marks it failed")
    func failureKeepsTheList() async {
        let folder = Folder()
        await Self.store(folder, site: Site()).refreshMembers()
        let store = Self.store(folder, site: Site()) {
            throw MoodleWebserviceError.transientNetwork(underlying: "offline")
        }

        await store.refreshMembers()

        #expect(store.members.status == .failed)
        #expect(store.sectionRows == [MoodleSectionRow(kind: .members, count: 2, hasUnread: false)])
        guard case .sections(let sections) = MoodleMembersView.Content(
            list: store.members.value, isRefreshing: false, failure: store.members.failure, query: ""
        ) else {
            Issue.record("a failed refresh hides the cached list")
            return
        }
        #expect(sections.flatMap(\.members).map(\.id) == [Self.ownId, 43])
    }

    private nonisolated static func withPicture(_ member: MoodleMember, rev: Int) -> MoodleMember {
        MoodleMember(
            id: member.id, fullName: member.fullName, idNumber: member.idNumber,
            email: member.email, groups: member.groups, roles: member.roles,
            pictureURL: URL(string: "https://moodle2.ntust.edu.tw/pluginfile.php/\(member.id + 1000)/user/icon/moove/f1?rev=\(rev)"),
            description: member.description, interests: member.interests, fields: member.fields
        )
    }

    private func pictures(_ folder: Folder, account: String = "B11399001") -> [String] {
        let dir = folder.cache.moodleFilesDir.appendingPathComponent(account).appendingPathComponent("pictures")
        return ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
    }

    private func picture(_ folder: Folder, _ name: String, account: String = "B11399001") throws -> Data {
        try Data(contentsOf: folder.cache.moodleFilesDir.appendingPathComponent(account)
            .appendingPathComponent("pictures").appendingPathComponent(name))
    }

    @Test("a member's own picture downloads once a visit and is kept by student ID in the account's Moodle files")
    func pictureDownloadsOnceAVisit() async throws {
        let folder = Folder()
        let site = Site()
        let member = Self.withPicture(Self.classmate, rev: 5)
        let store = Self.store(folder, site: site)

        await store.loadPicture(of: member)
        await store.loadPicture(of: member)

        #expect(store.pictures[try #require(member.pictureURL)] != nil)
        #expect(site.pictureCalls == [member.pictureURL])
        #expect(pictures(folder) == ["B11399002"])

        let reopened = Self.store(folder, site: site)
        await reopened.loadPicture(of: member)
        await reopened.loadPicture(of: member)
        #expect(reopened.pictures[try #require(member.pictureURL)] != nil)
        #expect(site.pictureCalls.count == 2)
    }

    @Test("a pen pal's picture is that of the user the backend knows, else of the course member with their student ID")
    func penPalPicture() async throws {
        let folder = Folder(), site = Site(), signIn = TestSignIn().signIn
        await Self.store(folder, site: site).refreshMembers()
        folder.cache.moodle.replaceMoodleCourseIdMap([:], enrolled: [Self.courseId], for: signIn)
        let pictures = PenPalPictures()
        #expect(pictures.userId(42, studentId: "B11399002") == nil)

        await pictures.connect(api: site.api(), context: MoodleCacheContext(account: "B11399001", cache: folder.cache.moodle, signIn: signIn))
        #expect(pictures.userId(42, studentId: "B11399002") == 42)
        #expect(pictures.userId(nil, studentId: "B11399009") == nil)
        let found = try #require(pictures.userId(nil, studentId: "B11399002"))
        #expect(found == Self.classmate.id)

        await pictures.load(found, studentId: "B11399002")
        #expect(pictures.picture(of: found) != nil)
        #expect(site.pictureCalls == [MoodleCourseMembersService.publicPicture(of: found)])
        #expect(self.pictures(folder) == ["B11399002"])

        let preview = try #require(await pictures.preview(of: found, studentId: "B11399002", name: "Duck Tiger"))
        #expect(preview.lastPathComponent == "Duck Tiger.png")
        #expect(try Data(contentsOf: preview) == Self.largePNG)
        #expect(site.pictureCalls.last?.lastPathComponent == "f3.jpg")

        // A new picture takes the kept large one of the old picture with it.
        site.set(picture: Self.largePNG)
        site.setLargePicture(Self.png)
        let reopened = PenPalPictures()
        await reopened.connect(api: site.api(), context: MoodleCacheContext(account: "B11399001", cache: folder.cache.moodle, signIn: signIn))
        await reopened.load(found, studentId: "B11399002")
        let newer = try #require(await reopened.preview(of: found, studentId: "B11399002", name: "Duck Tiger"))
        #expect(try Data(contentsOf: newer) == Self.png)
    }

    @Test("a kept picture goes when Moodle has none of the student's own any more")
    func pictureRemoved() async throws {
        let folder = Folder(), site = Site()
        let member = Self.withPicture(Self.classmate, rev: 5)
        await Self.store(folder, site: site).loadPicture(of: member)
        #expect(pictures(folder) == ["B11399002"])

        let reopened = Self.store(folder, site: site) { throw MoodleCourseMembersService.NoOwnPicture() }
        await reopened.loadPicture(of: member)
        #expect(reopened.pictures.isEmpty)
        #expect(pictures(folder).isEmpty)
    }

    @Test("a kept picture shows while Moodle's is asked for, and Moodle's replaces it when it differs")
    func keptPictureShowsFirst() async throws {
        let folder = Folder()
        let site = Site()
        let member = Self.withPicture(Self.classmate, rev: 5)
        let url = try #require(member.pictureURL)
        await Self.store(folder, site: site).loadPicture(of: member)
        site.set(picture: Self.largePNG)
        let answer = ManualSleeper()
        let reopened = Self.store(folder, site: site) { await answer.sleep(for: .zero) }

        let load = Task { await reopened.loadPicture(of: member) }
        try await answer.waitUntilArmed()
        #expect(reopened.pictures[url]?.colorSpace?.model == .monochrome)
        await answer.fire()
        await load.value

        #expect(reopened.pictures[url]?.colorSpace?.model == .rgb)
        #expect(site.pictureCalls == [url, url])
        #expect(try picture(folder, "B11399002") == Self.largePNG)
    }

    @Test("an answer the same as the kept picture leaves it, its 512 px size and its preview as they are")
    func unchangedPictureStays() async throws {
        let folder = Folder()
        let site = Site()
        let member = Self.withPicture(Self.classmate, rev: 5)
        let store = Self.store(folder, site: site)
        await store.loadPicture(of: member)
        let preview = try #require(await store.picturePreview(of: member))

        await Self.store(folder, site: site).loadPicture(of: member)

        #expect(site.pictureCalls.count == 3)
        #expect(pictures(folder) == ["B11399002", "B11399002-5-f3", "B11399002-preview"])
        #expect(FileManager.default.fileExists(atPath: preview.path))
    }

    @Test("a course whose download lands after another course kept the same picture still shows it")
    func pictureKeptByAnotherCourseMeanwhileShows() async throws {
        let folder = Folder()
        let site = Site()
        let answer = ManualSleeper()
        let member = Self.withPicture(Self.classmate, rev: 5)
        let url = try #require(member.pictureURL)
        let slow = Self.store(folder, site: site) { await answer.sleep(for: .zero) }

        let load = Task { await slow.loadPicture(of: member) }
        try await answer.waitUntilArmed()
        await Self.store(folder, site: site).loadPicture(of: member)
        await answer.fire()
        await load.value

        #expect(slow.pictures[url] != nil)
        #expect(site.pictureCalls == [url, url])
        #expect(pictures(folder) == ["B11399002"])
    }

    @Test("rows that show one picture ask Moodle for it once a visit, even while the first ask is out")
    func onePictureAskAVisit() async throws {
        let folder = Folder()
        let site = Site()
        let answer = ManualSleeper()
        let asks = OSAllocatedUnfairLock(initialState: 0)
        let store = Self.store(folder, site: site) {
            if asks.withLock({ $0 += 1; return $0 }) == 1 { await answer.sleep(for: .zero) }
        }
        let member = Self.withPicture(Self.classmate, rev: 5)

        let first = Task { await store.loadPicture(of: member) }
        try await answer.waitUntilArmed()
        let second = Task { await store.loadPicture(of: member) }
        for _ in 0..<5 { await Task.yield() }
        await answer.fire()
        await first.value
        await second.value
        await store.loadPicture(of: member)

        #expect(site.pictureCalls == [member.pictureURL])
    }

    @Test("a picture Moodle fails to send is asked for once a visit, and again on the next")
    func failedPictureAskedOnceAVisit() async throws {
        let folder = Folder()
        let site = Site()
        let member = Self.withPicture(Self.classmate, rev: 5)
        let offline: @Sendable () async throws -> Void = { throw MoodleWebserviceError.transientNetwork(underlying: "offline") }
        let store = Self.store(folder, site: site, before: offline)

        await store.loadPicture(of: member)
        await store.loadPicture(of: member)
        #expect(site.pictureCalls == [member.pictureURL])

        await Self.store(folder, site: site, before: offline).loadPicture(of: member)
        #expect(site.pictureCalls.count == 2)
    }

    @Test("a picture whose row went away during its request is asked for again when the row comes back")
    func cancelledPictureAskedAgain() async throws {
        let folder = Folder()
        let site = Site()
        let answer = ManualSleeper()
        let store = Self.store(folder, site: site) {
            await answer.sleep(for: .zero)
            try Task.checkCancellation()
        }
        let member = Self.withPicture(Self.classmate, rev: 5)
        let url = try #require(member.pictureURL)

        let gone = Task { await store.loadPicture(of: member) }
        try await answer.waitUntilArmed()
        gone.cancel()
        await gone.value
        #expect(store.pictures[url] == nil)

        let back = Task { await store.loadPicture(of: member) }
        try await answer.waitUntilArmed(atLeast: 2)
        await answer.fire()
        await back.value
        #expect(site.pictureCalls == [url, url])
        #expect(store.pictures[url] != nil)
    }

    @Test("a row or profile that asks while a cancelled request for its picture is still out asks again")
    func pictureAskedAgainAfterACancelledRequestEnds() async throws {
        let folder = Folder()
        let site = Site()
        let answer = ManualSleeper()
        let store = Self.store(folder, site: site) {
            await answer.sleep(for: .zero)
            try Task.checkCancellation()
        }
        let member = Self.withPicture(Self.classmate, rev: 5)
        let url = try #require(member.pictureURL)

        let gone = Task { await store.loadPicture(of: member) }
        try await answer.waitUntilArmed()
        let back = Task { await store.loadPicture(of: member) }
        for _ in 0..<5 { await Task.yield() }
        gone.cancel()
        await gone.value
        try await answer.waitUntilArmed(atLeast: 2)
        await answer.fire()
        await back.value

        #expect(site.pictureCalls == [url, url])
        #expect(store.pictures[url] != nil)
    }

    @Test("after a new upload the preview opens that upload's 512 px size, even where no row loaded it")
    func previewFollowsANewUpload() async throws {
        let folder = Folder()
        let site = Site()
        let store = Self.store(folder, site: site)
        await store.loadPicture(of: Self.withPicture(Self.classmate, rev: 5))
        _ = try #require(await store.picturePreview(of: Self.withPicture(Self.classmate, rev: 5)))
        site.setLargePicture(Self.png)

        let preview = try #require(await Self.store(folder, site: site).picturePreview(of: Self.withPicture(Self.classmate, rev: 6)))

        #expect(try Data(contentsOf: preview) == Self.png)
        #expect(site.pictureCalls.last == URL(string: "https://moodle2.ntust.edu.tw/pluginfile.php/1043/user/icon/moove/f3?rev=6"))
    }

    @Test("a member without a student ID keeps their picture under their Moodle id and its revision")
    func pictureWithoutStudentId() async {
        let folder = Folder()
        let store = Self.store(folder, site: Site())

        await store.loadPicture(of: Self.withPicture(Self.member(45, "Tiger Teacher", roles: ["editingteacher"]), rev: 5))

        #expect(pictures(folder) == ["45-5"])
    }

    @Test("fetching the members asks for no picture; a row asks for its own")
    func membersAskForNoPicture() async {
        let folder = Folder()
        let site = Site()
        let members = [Self.withPicture(Self.me, rev: 1), Self.withPicture(Self.classmate, rev: 1)]
        site.set(members: members)
        let store = Self.store(folder, site: site)

        await store.refreshMembers()
        #expect(store.members.value?.members == members)
        #expect(site.pictureCalls.isEmpty)

        await store.loadPicture(of: members[1])
        #expect(site.pictureCalls == [members[1].pictureURL])
    }

    @Test("a picture kept on the device is read off the main actor")
    func cachedPictureIsReadOffTheMainActor() async throws {
        let folder = Folder()
        let site = Site()
        let member = Self.withPicture(Self.classmate, rev: 5)
        await Self.store(folder, site: site).loadPicture(of: member)
        let reads = OSAllocatedUnfairLock<[Bool]>(initialState: [])
        let reopened = Self.store(folder, site: site)
        reopened.readPictureFile = { file in
            reads.withLock { $0.append(Thread.isMainThread) }
            return try? Data(contentsOf: file)
        }

        await reopened.loadPicture(of: member)

        #expect(reads.withLock { $0 } == [false, false])
        #expect(reopened.pictures[try #require(member.pictureURL)] != nil)
        #expect(site.pictureCalls.count == 2)
    }

    /// The decode draws the whole picture (`kCGImageSourceShouldCacheImmediately`).
    @Test("a downloaded picture is decoded off the main actor")
    func downloadedPictureIsDecodedOffTheMainActor() async throws {
        let folder = Folder()
        let site = Site()
        let member = Self.withPicture(Self.classmate, rev: 5)
        let store = Self.store(folder, site: site)
        let decodes = OSAllocatedUnfairLock<[Bool]>(initialState: [])
        let decode = store.decodePicture
        store.decodePicture = { data in
            decodes.withLock { $0.append(Thread.isMainThread) }
            return decode(data)
        }

        await store.loadPicture(of: member)

        #expect(site.pictureCalls == [member.pictureURL])
        #expect(decodes.withLock { $0 } == [false])
        #expect(store.pictures[try #require(member.pictureURL)] != nil)
    }

    @Test("a picture kept on the device whose read ends after a sign-out is not shown")
    func cachedPictureReadAfterASignOut() async throws {
        let folder = Folder()
        let site = Site()
        let member = Self.withPicture(Self.classmate, rev: 5)
        await Self.store(folder, site: site).loadPicture(of: member)
        let signedIn = TestSignIn()
        let reopened = Self.store(folder, site: site, signedIn: signedIn)
        reopened.readPictureFile = { file in
            signedIn.signOut()
            return try? Data(contentsOf: file)
        }

        await reopened.loadPicture(of: member)

        #expect(reopened.pictures[try #require(member.pictureURL)] == nil)
    }

    @Test("Moodle's default picture is never downloaded, and a new upload replaces the old file")
    func pictureVersions() async throws {
        let folder = Folder()
        let site = Site()
        let store = Self.store(folder, site: site)

        await store.loadPicture(of: Self.classmate)
        #expect(site.pictureCalls.isEmpty)
        #expect(store.pictures.isEmpty)

        await store.loadPicture(of: Self.withPicture(Self.classmate, rev: 5))
        site.set(picture: Self.largePNG)
        await store.loadPicture(of: Self.withPicture(Self.classmate, rev: 6))
        #expect(pictures(folder) == ["B11399002"])
        #expect(try picture(folder, "B11399002") == Self.largePNG)
    }

    @Test("an older upload whose download ends after a newer one's replaces neither its picture nor its 512 px size")
    func olderPictureLandingLateIsDropped() async throws {
        let folder = Folder()
        let site = Site()
        let store = Self.store(folder, site: site)
        let held = OSAllocatedUnfairLock(initialState: false)
        let release = DispatchSemaphore(value: 0)
        let decode = store.decodePicture
        store.decodePicture = { data in
            if data == Self.png {
                held.withLock { $0 = true }
                release.wait()
            }
            return decode(data)
        }
        let older = Self.withPicture(Self.classmate, rev: 5)
        let newer = Self.withPicture(Self.classmate, rev: 6)

        let late = Task { await store.loadPicture(of: older) }
        try await waitUntil { held.withLock { $0 } }
        site.set(picture: Self.largePNG)
        await store.loadPicture(of: newer)
        let preview = await store.picturePreview(of: newer)
        release.signal()
        await late.value

        #expect(preview != nil)

        #expect(try picture(folder, "B11399002") == Self.largePNG)
        #expect(pictures(folder) == ["B11399002", "B11399002-6-f3", "B11399002-preview"])
        #expect(store.pictures[try #require(newer.pictureURL)] != nil)
        #expect(store.pictures[try #require(older.pictureURL)] == nil)
    }

    @Test("a picture that is not an image, fails, or lands after a sign-out is neither shown nor kept")
    func pictureNotKept() async throws {
        let member = Self.withPicture(Self.classmate, rev: 5)
        let url = try #require(member.pictureURL)

        let folder = Folder()
        let site = Site()
        site.set(picture: Data("<html></html>".utf8))
        let store = Self.store(folder, site: site)
        await store.loadPicture(of: member)
        #expect(store.pictures[url] == nil)

        let failing = Self.store(folder, site: Site()) { throw MoodleWebserviceError.transientNetwork(underlying: "offline") }
        await failing.loadPicture(of: member)
        #expect(failing.pictures[url] == nil)

        let signedIn = TestSignIn()
        let answer = ManualSleeper()
        let late = Self.store(folder, site: Site(), signedIn: signedIn) { await answer.sleep(for: .zero) }
        let load = Task { await late.loadPicture(of: member) }
        try await answer.waitUntilArmed()
        signedIn.signOut()
        await answer.fire()
        await load.value
        #expect(late.pictures[url] == nil)
        #expect(pictures(folder).isEmpty)
    }

    @Test("pictures download one at a time in the order rows ask, and one whose row went away is skipped")
    func picturesInTurn() async throws {
        let folder = Folder()
        let site = Site()
        let answer = ManualSleeper()
        let store = Self.store(folder, site: site) { await answer.sleep(for: .zero) }
        let first = Self.withPicture(Self.me, rev: 1)
        let gone = Self.withPicture(Self.classmate, rev: 1)
        let last = Self.withPicture(Self.member(44, "B11399003 @ Duck Duck", idNumber: "B11399003"), rev: 1)

        let loadFirst = Task { await store.loadPicture(of: first) }
        try await answer.waitUntilArmed()
        let loadGone = Task { await store.loadPicture(of: gone) }
        let loadLast = Task { await store.loadPicture(of: last) }
        for _ in 0..<5 { await Task.yield() }
        #expect(site.pictureCalls == [first.pictureURL])

        loadGone.cancel()
        await answer.fire()
        try await answer.waitUntilArmed(atLeast: 2)
        await answer.fire()
        await loadFirst.value
        await loadGone.value
        await loadLast.value

        #expect(site.pictureCalls == [first.pictureURL, last.pictureURL])
        #expect(store.pictures[try #require(first.pictureURL)] != nil)
        #expect(store.pictures[try #require(gone.pictureURL)] == nil)
        #expect(store.pictures[try #require(last.pictureURL)] != nil)
    }

    @Test("signing out deletes the pictures, and the copies that opened, with every other Moodle file")
    func signOutClearsPictures() async throws {
        let folder = Folder()
        let store = Self.store(folder, site: Site())
        let member = Self.withPicture(Self.classmate, rev: 5)
        await store.loadPicture(of: member)
        let preview = try #require(await store.picturePreview(of: member))
        #expect(!pictures(folder).isEmpty)

        await withExclusiveRealDefaults { folder.cache.forgetAccount() }

        #expect(!FileManager.default.fileExists(atPath: folder.cache.moodleFilesDir.path))
        #expect(!FileManager.default.fileExists(atPath: preview.path))
    }

    @Test("a member's own picture opens as an image file named for them, kept with the account's Moodle files")
    func picturePreview() async throws {
        let folder = Folder()
        let site = Site()
        let signedIn = TestSignIn()
        let store = Self.store(folder, site: site, signedIn: signedIn)
        let member = Self.withPicture(Self.classmate, rev: 5)
        await store.loadPicture(of: member)

        let preview = try #require(await store.picturePreview(of: member))

        #expect(preview.lastPathComponent == "Duck Tiger.png")
        #expect(await store.picturePreview(of: Self.classmate) == nil)
        signedIn.signOut()
        #expect(await store.picturePreview(of: member) == nil)

        let next = Self.store(folder, site: site)
        site.set(picture: Self.largePNG)
        await next.loadPicture(of: Self.withPicture(Self.classmate, rev: 6))
        #expect(pictures(folder) == ["B11399002", "B11399002-preview"])
        #expect(FileManager.default.fileExists(atPath: preview.path))
    }

    @Test("a member's picture opens at Moodle's 512 px size, downloaded on the first open and kept")
    func picturePreviewOpensTheLargeSize() async throws {
        let folder = Folder()
        let site = Site()
        let member = Self.withPicture(Self.classmate, rev: 5)
        let store = Self.store(folder, site: site)
        await store.loadPicture(of: member)

        _ = await store.picturePreview(of: member)
        let preview = try #require(await store.picturePreview(of: member))

        let large = try #require(URL(string: "https://moodle2.ntust.edu.tw/pluginfile.php/1043/user/icon/moove/f3?rev=5"))
        #expect(site.pictureCalls == [member.pictureURL, large])
        #expect(try Data(contentsOf: preview) == Self.largePNG)
    }

    @Test("a 512 px download that fails or is not an image opens the 100 px picture, and the next open tries again",
          arguments: [nil, Data("<html></html>".utf8)] as [Data?])
    func picturePreviewFallsBack(largeAnswer: Data?) async throws {
        let folder = Folder()
        let site = Site()
        site.setLargePicture(largeAnswer)
        let member = Self.withPicture(Self.classmate, rev: 5)
        let store = Self.store(folder, site: site)
        await store.loadPicture(of: member)

        let small = try #require(await store.picturePreview(of: member))
        #expect(try Data(contentsOf: small) == Self.png)

        site.setLargePicture(Self.largePNG)
        let large = try #require(await store.picturePreview(of: member))
        #expect(try Data(contentsOf: large) == Self.largePNG)
        #expect(site.pictureCalls.filter { $0.lastPathComponent == "f3" }.count == 2)
    }

    @Test("a 512 px picture that lands after a sign-out is neither opened nor kept")
    func largePictureAfterASignOut() async throws {
        let folder = Folder()
        let member = Self.withPicture(Self.classmate, rev: 5)
        await Self.store(folder, site: Site()).loadPicture(of: member)
        let signedIn = TestSignIn()
        let answer = ManualSleeper()
        let store = Self.store(folder, site: Site(), signedIn: signedIn) { await answer.sleep(for: .zero) }

        let open = Task { await store.picturePreview(of: member) }
        try await answer.waitUntilArmed()
        signedIn.signOut()
        await answer.fire()

        #expect(await open.value == nil)
        #expect(pictures(folder) == ["B11399002"])
    }

    @Test("with nothing fetched the list shows the first fetch's spinner, then its error, then the spinner on a retry")
    func firstLoad() {
        let error = MoodleWebserviceError.transientNetwork(underlying: "offline")
        guard case .firstLoad(let loading) = MoodleMembersView.Content(list: nil, isRefreshing: true, failure: nil, query: ""),
              case .firstLoad(let failed) = MoodleMembersView.Content(list: nil, isRefreshing: false, failure: error, query: ""),
              case .firstLoad(let retrying) = MoodleMembersView.Content(list: nil, isRefreshing: true, failure: error, query: "")
        else {
            Issue.record("a list never fetched shows something else")
            return
        }
        #expect(loading == nil)
        #expect(failed != nil)
        #expect(retrying == nil)
    }

    @Test("the search field shows over a fetched list and its no-match line, never over the first fetch")
    func searchNeedsAList() {
        let error = MoodleWebserviceError.transientNetwork(underlying: "offline")
        let list = MoodleMemberList(ownId: nil, members: [])
        #expect(!MoodleMembersView.Content(list: nil, isRefreshing: true, failure: nil, query: "").hasList)
        #expect(!MoodleMembersView.Content(list: nil, isRefreshing: false, failure: error, query: "").hasList)
        #expect(MoodleMembersView.Content(list: list, isRefreshing: false, failure: nil, query: "").hasList)
        #expect(MoodleMembersView.Content(list: list, isRefreshing: false, failure: nil, query: "nobody").hasList)
    }

    @Test("sections run instructors, assistants, other roles by Moodle's order, auditors, then students")
    func sectionOrder() {
        let sections = MoodleMemberSection.sections(of: [
            Self.member(1, "B11399005 @ Student", idNumber: "B11399005"),
            Self.member(2, "B11299044 @ Auditor", idNumber: "B11299044", roles: ["auditor_student"]),
            Self.member(9, "Observer", roleDetails: [MoodleMember.Role(shortName: "observer", name: "Course observer", sortOrder: 9)]),
            Self.member(4, "M11399012 @ Assistant", idNumber: "M11399012", roles: ["teacher"]),
            Self.member(5, "Instructor", roles: ["editingteacher"]),
            // Moodle sends no name for a role that keeps its language pack's name.
            Self.member(8, "Guide", roleDetails: [MoodleMember.Role(shortName: "guide", name: "", sortOrder: 7)]),
            Self.member(7, "No role", roleDetails: []),
        ])

        #expect(sections.map(\.placement.title) == [
            String(localized: "course_detail_instructor_label"),
            String(localized: "course_members_tas"),
            "guide",
            "Course observer",
            String(localized: "course_members_auditors"),
            String(localized: "course_members_students"),
        ])
        #expect(sections.map { $0.members.map(\.id) } == [[5], [4], [8], [9], [2], [1, 7]])
    }

    @Test("a person with several roles shows once, in the first of their sections")
    func severalRoles() {
        let both = Self.member(1, "B11399001 @ Tiger Duck", idNumber: "B11399001", roles: ["student", "teacher"])

        let sections = MoodleMemberSection.sections(of: [both, Self.classmate])

        #expect(sections.map(\.placement) == [.assistants, .students])
        #expect(sections.map { $0.members.map(\.id) } == [[1], [43]])
    }

    @Test("staff list by name and students by student ID, with a student without one last")
    func order() {
        let sections = MoodleMemberSection.sections(of: [
            Self.member(1, "Zed", roles: ["editingteacher"]),
            Self.member(2, "Amy", roles: ["editingteacher"]),
            Self.member(3, "B11399010 @ Ann", idNumber: "B11399010"),
            Self.member(4, "B11399002 @ Zoe"),
            Self.member(5, "Nobody"),
            Self.member(6, "B11299001 @ Bo", idNumber: "B11299001"),
        ])

        #expect(sections.map { $0.members.map(\.id) } == [[2, 1], [6, 4, 3, 5]])
        #expect(sections[1].members.map(\.studentId) == ["B11299001", "B11399002", "B11399010", nil])
        #expect(sections[1].members.map(\.name) == ["Bo", "Zoe", "Ann", "Nobody"])
    }

    @Test("the own row shows the school's department, and only guesses fill in for it or for anyone else")
    func departmentsShown() {
        let me = Self.member(Self.ownId, "B19915001 @ Tiger Duck", idNumber: "B19915001")
        let classmate = Self.member(43, "B19901002 @ Duck Tiger", idNumber: "B19901002")
        func shown(_ schoolName: String?, guesses: Bool) -> [String?] {
            let departments = MoodleMemberDepartments(ownId: Self.ownId, ownSchoolName: schoolName, showsGuesses: guesses)
            return [me, classmate].map { departments.name(of: $0)?.short }
        }
        let (cs, im) = (NTUSTDepartment.cs.shortName, NTUSTDepartment.im.shortName)

        #expect(shown("電機工程系", guesses: false) == [NTUSTDepartment.ee.shortName, nil])
        #expect(shown("電機工程系", guesses: true) == [NTUSTDepartment.ee.shortName, im])
        #expect(shown("新設立的系", guesses: false) == ["新設立的系", nil])
        #expect(shown(nil, guesses: false) == [nil, nil])
        #expect(shown(nil, guesses: true) == [cs, im])
    }

    @Test("search matches a name, a student ID or the department as the list shows it, and a search no one matches says so")
    func search() {
        let members = [
            Self.member(1, "B19915001 @ 王小明", idNumber: "B19915001"),
            Self.member(2, "B19901002 @ Duck Tiger", idNumber: "B19901002"),
            Self.member(3, "Tiger Teacher", roles: ["editingteacher"]),
            Self.member(4, "M19901003 @ Grad Duck", idNumber: "M19901003"),
        ]
        func ids(_ query: String, guesses: Bool = true) -> [Int] {
            MoodleMemberSection.sections(
                of: members, matching: query, departments: MoodleMemberDepartments(showsGuesses: guesses)
            ).flatMap { $0.members.map(\.id) }
        }

        #expect(ids("小明") == [1])
        #expect(ids("b199") == [2, 1])
        #expect(ids(NTUSTDepartment.im.shortName) == [2, 4])
        #expect(ids(NTUSTDepartment.im.shortName, guesses: false) == [])
        #expect(ids("tiger") == [3, 2])
        #expect(ids("  ") == [3, 2, 1, 4])
        let fullOnly = NTUSTDepartment.im.name.replacingOccurrences(of: NTUSTDepartment.im.shortName, with: "")
        if !fullOnly.trimmingCharacters(in: .whitespaces).isEmpty {
            #expect(ids(fullOnly) == [])
        }
        guard case .noMatches(let query) = MoodleMembersView.Content(
            list: MoodleMemberList(ownId: nil, members: members), isRefreshing: false, failure: nil, query: " nobody "
        ) else {
            Issue.record("a search with no match shows something else")
            return
        }
        #expect(query == "nobody")
    }

    @Test("the detail lists the student ID, the department shown for it, email, groups and custom fields, each only when there is one, and the student ID once")
    func detailRows() {
        let full = Self.member(
            1, "B19915001 @ Tiger Duck", idNumber: "B19915001",
            email: "b19915001@example.edu.tw", groups: ["Group 3", "Group 4"],
            fields: [
                MoodleMember.Field(name: "Student number", value: "b19915001"),
                MoodleMember.Field(name: "Office", value: "TR-412"),
            ]
        )

        #expect(MoodleMemberProfile.rows(of: full, department: NTUSTDepartment.cs.name) == [
            .init(label: String(localized: "sign_in_student_id"), value: .text("B19915001")),
            .init(label: String(localized: "course_member_department"), value: .text(NTUSTDepartment.cs.name)),
            .init(label: String(localized: "course_member_email"), value: .email("b19915001@example.edu.tw")),
            .init(label: String(localized: "course_member_groups"), value: .text("Group 3、Group 4")),
            .init(label: "Office", value: .text("TR-412")),
        ])
        #expect(MoodleMemberProfile.rows(of: Self.member(2, "Tiger Teacher")).isEmpty)
        #expect(MoodleMemberProfile.rows(of: Self.member(3, "B11315003 @ Duck")) == [
            .init(label: String(localized: "sign_in_student_id"), value: .text("B11315003")),
        ])
    }

    @Test("a bachelor's, master's or doctoral student ID names the department of its code, in either case", arguments: [
        ("01", "im"), ("02", "et"), ("03", "me"), ("04", "tx"), ("05", "ct"), ("06", "ch"), ("07", "ee"),
        ("08", "ba"), ("09", "mi"), ("10", "dt"), ("11", "ve"), ("12", "ac"), ("13", "ad"), ("15", "cs"),
        ("16", "mg"), ("17", "fl"), ("18", "fn"), ("19", "eo"), ("20", "tm"), ("21", "ma"), ("22", "en"),
        ("23", "be"), ("24", "pa"), ("25", "ci"), ("27", "ic"), ("30", "hc"), ("31", "ce"), ("32", "ec"),
        ("33", "mb"), ("37", "gd"), ("51", "si"), ("52", "ai"), ("53", "es"), ("54", "as"),
    ])
    func department(code: String, courseCode: String) throws {
        let department = try #require(NTUSTDepartment(studentId: "B199\(code)042"))

        #expect("\(department)" == courseCode)
        for letter in ["b", "M", "m", "D", "d"] {
            #expect(NTUSTDepartment(studentId: "\(letter)199\(code)042") == department, "\(letter)")
        }
        let key = "course_member_department_\(courseCode)"
        #expect(department.name == Bundle.main.localizedString(forKey: key, value: nil, table: nil))
        #expect(department.shortName == Bundle.main.localizedString(forKey: key + "_short", value: nil, table: nil))
        #expect(department.name != key)
    }

    @Test("no department for another kind of ID, a code the table lacks, an ID of another form, or none", arguments: [
        "B19999042", "M19926042", "B19934042", "M19935042", "D19914042", "B19941042", "A19915042",
        "B1991504", "B199150042", "B19915O42", "B１９９１５０４２", " B19915042", "", nil,
    ] as [String?])
    func noDepartment(studentId: String?) {
        #expect(NTUSTDepartment(studentId: studentId) == nil)
    }

    @Test("a name splits into the part after the @ and the student ID before it")
    func names() {
        #expect(Self.member(1, "B11399001 @ 王小明").name == "王小明")
        #expect(Self.member(1, "B11399001 @ 王小明").studentId == "B11399001")
        #expect(Self.member(1, "B11399001 @ 王小明", idNumber: "B11399009").studentId == "B11399009")
        #expect(Self.member(1, "B11399001 @ 王小明", idNumber: "b11399009").studentId == "B11399009")
        #expect(Self.member(1, "m11399001 @ 王小明").studentId == "M11399001")
        #expect(Self.member(1, "Tiger Teacher").name == "Tiger Teacher")
        #expect(Self.member(1, "Tiger Teacher").studentId == nil)
        #expect(Self.member(1, " @ 王小明").studentId == nil)
    }
}

#if os(iOS)
extension MoodleCourseMembersTests {
    @Test("a key that matches nobody keeps the search field and its keyboard")
    func aKeyThatMatchesNobodyKeepsTheSearchField() async throws {
        let folder = Folder()
        let store = Self.store(folder, site: Site())
        await store.refreshMembers()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = UIHostingController(rootView: NavigationStack {
            MoodleMembersView(store: store, policy: VisualStylePolicy(preset: .default)) { _ in }
        })
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await waitUntil { window.descendants(ofType: UICollectionView.self).first.map { $0.contentSize.height > 0 } ?? false }
        let list = try #require(window.descendants(ofType: UICollectionView.self).first)
        let field = try await pullSearchOpen(in: window)
        field.becomeFirstResponder()
        try await waitUntil { field.isFirstResponder }
        let height = list.contentSize.height

        field.insertText("ㄅ")
        try await waitUntil { list.contentSize.height != height }

        #expect(field.isFirstResponder)
        #expect(window.descendants(ofType: UITextField.self).map(ObjectIdentifier.init) == [ObjectIdentifier(field)])
    }

    private func show(_ view: some View) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        return window
    }

    @Test("only the rows on screen ask for their pictures, and a row asks once it scrolls in")
    func onlyRowsOnScreenAskForTheirPictures() async throws {
        let folder = Folder()
        let site = Site()
        let members = (0..<60).map { index in
            let id = String(format: "B113990%02d", index)
            return Self.withPicture(Self.member(100 + index, "\(id) @ Duck \(index)", idNumber: id), rev: 1)
        }
        site.set(members: members)
        let store = Self.store(folder, site: site)
        await store.refreshMembers()
        let first = try #require(members.first?.pictureURL)
        let last = try #require(members.last?.pictureURL)

        let window = try show(NavigationStack {
            MoodleMembersView(store: store, policy: VisualStylePolicy(preset: .default)) { _ in }
        })
        defer { window.isHidden = true }
        try await waitUntil { store.pictures[first] != nil }
        // Pictures download one at a time in the order rows ask, so this one comes after every row's.
        await store.loadPicture(of: Self.withPicture(Self.member(999, "B11399999 @ Late", idNumber: "B11399999"), rev: 1))

        #expect(!site.pictureCalls.contains(last))
        #expect(site.pictureCalls.count < members.count)

        let list = try #require(window.descendants(ofType: UICollectionView.self).first)
        let bottom = list.contentSize.height - list.bounds.height + list.adjustedContentInset.bottom
        list.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
        try await waitUntil { site.pictureCalls.contains(last) }
    }

    @Test("a row tells the student ID and the department shown for it, and only the ID when none is")
    func aRowTellsTheDepartmentAfterTheStudentId() async throws {
        try await withAccessibilityAutomation {
            let (id, name) = ("B19915002", NTUSTDepartment.cs.shortName)
            for (department, value) in [(name, "\(id), \(name)"), (nil, id)] {
                let member = Self.member(43, "\(id) @ Duck Tiger", idNumber: id)
                let window = try show(MoodleMemberRow(member: member, picture: nil, department: department))
                defer { window.isHidden = true }
                let root = try #require(window.rootViewController?.view)

                try await waitUntil { accessibilityElement(labeled: "Duck Tiger", in: root) != nil }

                #expect(accessibilityElement(labeled: "Duck Tiger", in: root)?.accessibilityValue == value)
            }
        }
    }

    @Test("a member's own picture on their page is a button that opens it, and one without has none")
    func aMembersOwnPictureOpensFromTheirPage() async throws {
        try await withAccessibilityAutomation {
            let image = try #require(UIImage(data: Self.png)?.cgImage)
            let label = String(localized: "course_member_profile_picture")
            for picture in [image, nil] {
                var opened = 0
                let window = try show(MoodleMemberProfile(
                    member: Self.classmate, picture: picture, policy: VisualStylePolicy(preset: .default),
                    writeTo: { _ in }, largePicture: { opened += 1; return nil }
                ))
                defer { window.isHidden = true }
                let root = try #require(window.rootViewController?.view)
                try await waitUntil { accessibilityElement(labeled: "Duck Tiger", in: root) != nil }

                let button = accessibilityElement(labeled: label, in: root)
                guard picture != nil else {
                    #expect(button == nil)
                    continue
                }
                let found = try #require(button)
                #expect(found.accessibilityTraits.contains(.button))
                #expect(!found.accessibilityTraits.contains(.image))
                #expect(found.accessibilityActivate())
                try await waitUntil { opened == 1 }
            }

            let download = ManualSleeper()
            let window = try show(MoodleMemberProfile(
                member: Self.classmate, picture: image, policy: VisualStylePolicy(preset: .default),
                writeTo: { _ in }, largePicture: { await download.sleep(for: .zero); return nil }
            ))
            defer { window.isHidden = true }
            let root = try #require(window.rootViewController?.view)
            try await waitUntil { accessibilityElement(labeled: label, in: root) != nil }
            _ = accessibilityElement(labeled: label, in: root)?.accessibilityActivate()
            try await download.waitUntilArmed()
            @MainActor func isDisabled() -> Bool {
                accessibilityElement(labeled: label, in: root)?.accessibilityTraits.contains(.notEnabled) == true
            }
            try await waitUntil { isDisabled() }
            #expect(isDisabled())
            _ = accessibilityElement(labeled: label, in: root)?.accessibilityActivate()
            #expect(await download.armedCount == 1)
            await download.fire()
            try await waitUntil { !isDisabled() }
            #expect(!isDisabled())
        }
    }

    @Test("a pen pal's own picture on their page is a button that opens it")
    func aPenPalsPictureIsAButton() async throws {
        let folder = Folder(), signIn = TestSignIn().signIn
        let pictures = PenPalPictures()
        await pictures.connect(
            api: Site().api(), context: MoodleCacheContext(account: "B11399001", cache: folder.cache.moodle, signIn: signIn)
        )
        try await withAccessibilityAutomation {
            for opens in [true, false] {
                let window = try show(
                    PenPalAvatar(name: "王小明", studentId: "B11399002", moodleUserId: 43, opensPicture: opens).environment(pictures)
                )
                defer { window.isHidden = true }
                let root = try #require(window.rootViewController?.view)
                try await waitUntil { pictures.picture(of: 43) != nil }
                @MainActor func button() -> NSObject? {
                    accessibilityElement(labeled: String(localized: "course_member_profile_picture"), in: root)
                }
                if opens { try await waitUntil { button() != nil } }
                #expect((button() != nil) == opens)
            }
        }
    }
}
#endif
