import Foundation
import Testing
import TigerDuckCore
@testable import TigerDuck

@MainActor
struct ClassroomUsageServiceTests {
    private typealias Pages = ClassroomPageFixtures

    @MainActor
    private final class Account {
        let session = AccountSession()
        var signIns = 0
        var signInAttempts = 0
        var now = Date()
        var logged: [any Error] = []
    }

    @MainActor
    private struct Harness {
        let url = URL(string: "https://cour01.stub.invalid/\(UUID().uuidString)/classroom_usecondition.aspx")!
        let account = Account()
        let service: ClassroomUsageService

        init(files: ClassroomUsageFiles? = nil, now: Date = Date()) {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [SettingsAPIStub.self]
            let account = account
            account.now = now
            service = ClassroomUsageService(
                session: URLSession(configuration: config),
                queryURL: url,
                signIn: { _, credentials in
                    account.signInAttempts += 1
                    guard credentials.signIn.isCurrent else { throw CancellationError() }
                    account.signIns += 1
                    return true
                },
                files: files,
                timeouts: (600, 600),
                now: { account.now },
                logFailure: { account.logged.append($0) }
            )
        }

        func serve(_ html: String, status: Int = 200, gate: SettingsAPIStub.ReplyGate? = nil) {
            SettingsAPIStub.enqueue(.init(statusCode: status, body: Data(html.utf8), gate: gate), for: url)
        }

        func serveFirstDay() {
            serve(Pages.page(campus: "", viewState: "query"))
            serve(Pages.page(
                rows: [Pages.row("E1-306", "cccc.........."), Pages.row("IB-508", "..............")],
                pager: Pages.firstOfTwoPages,
                viewState: "first"
            ))
            serve(Pages.page(rows: [Pages.row("TR-617", "cc............")], pager: Pages.secondOfTwoPages, viewState: "second"))
        }

        var requests: [URLRequest] { SettingsAPIStub.requests(for: url) }

        func form(_ index: Int) -> [String: String] {
            let body = SettingsAPIStub.bodyData(from: requests[index]).flatMap { String(data: $0, encoding: .utf8) } ?? ""
            var fields: [String: String] = [:]
            for pair in body.split(separator: "&") {
                let parts = pair.split(separator: "=", maxSplits: 1).map {
                    String($0).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? ""
                }
                fields[parts[0]] = parts.count > 1 ? parts[1] : ""
            }
            return fields
        }

        func usage(
            on day: Date, isToday: Bool = false, force: Bool = false, signIn: SignIn? = nil,
            progress: @escaping @MainActor (CampusUsage) -> Void = { _ in }
        ) async throws -> CampusUsage {
            try await service.usage(
                on: day, isToday: isToday, force: force,
                credentials: .init(
                    studentId: "B00000000", password: "not-a-password",
                    signIn: signIn ?? account.session.signIns.currentSignIn
                ),
                progress: progress
            ).usage
        }
    }

    private static func day(_ month: Int, _ day: Int) -> Date {
        TaipeiTime.calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 9)) ?? .distantPast
    }

    @Test("the site's last answer is kept for every screen until a new school session")
    func siteStatus() async throws {
        let harness = Harness()
        #expect(harness.service.siteStatus == .unknown)
        harness.serveFirstDay()
        _ = try await harness.usage(on: Self.day(10, 14))
        #expect(harness.service.siteStatus == .ok)

        for _ in 0..<4 { harness.serve(Pages.errorPage) }
        await #expect(throws: ClassroomUsageError.unreadable) {
            try await harness.usage(on: Self.day(10, 14), force: true)
        }
        #expect(harness.service.siteStatus == .failed)

        _ = try await harness.usage(on: Self.day(10, 14))
        #expect(harness.service.siteStatus == .failed)

        harness.account.session.endSignIn()
        #expect(harness.service.keptUsage(on: Self.day(10, 14)) == nil)
        #expect(harness.service.siteStatus == .unknown)
    }

    @Test("a day is read from the query page through every page of the grid, then kept")
    func readsEveryPage() async throws {
        let harness = Harness()
        harness.serveFirstDay()

        let usage = try await harness.usage(on: Self.day(10, 14))

        #expect(usage.rooms.map(\.room) == ["E1-306", "IB-508", "TR-617"])
        #expect(usage.buildingNames["TR"] == "研揚大樓")
        #expect(harness.requests.map(\.httpMethod) == ["GET", "POST", "POST"])
        #expect(harness.account.signIns == 0)
        let date = harness.form(1)
        #expect(date["__EVENTTARGET"] == "date_cal")
        #expect(date["__EVENTARGUMENT"] == "9783")
        #expect(date["DropdownCampusListID"] == "HQ")
        #expect(date["__VIEWSTATE"] == "query")
        let pager = harness.form(2)
        #expect(pager["__EVENTTARGET"] == "showinfo_grd$_ctl54$_ctl1")
        #expect(pager["__VIEWSTATE"] == "first")

        #expect(try await harness.usage(on: Self.day(10, 14)) == usage)
        #expect(harness.requests.count == 3)
        #expect(harness.service.keptUsage(on: Self.day(10, 14))?.usage == usage)
    }

    /// A page left over would post the date it already shows, which the site may answer from that
    /// page's own state (https://github.com/tigerduck-app/tigerduck-app/issues/513).
    @Test("a pull reads the day again from a new query page, without signing in")
    func forcedReadStartsFromANewQueryPage() async throws {
        let harness = Harness()
        harness.serveFirstDay()
        _ = try await harness.usage(on: Self.day(10, 14))
        harness.serve(Pages.page(campus: "", viewState: "query again"))
        harness.serve(Pages.page(rows: [Pages.row("TR-209", "..............")], viewState: "again"))

        let usage = try await harness.usage(on: Self.day(10, 14), force: true)

        #expect(usage.rooms.map(\.room) == ["TR-209"])
        #expect(harness.requests.count == 5)
        #expect(harness.requests[3].httpMethod == "GET")
        #expect(harness.form(4)["__EVENTARGUMENT"] == "9783")
        #expect(harness.form(4)["__VIEWSTATE"] == "query again")
        #expect(harness.account.signIns == 0)
    }

    @Test("each page's rooms are handed over as they arrive, marked incomplete until the last")
    func progress() async throws {
        let harness = Harness()
        harness.serveFirstDay()
        var parts: [CampusUsage] = []

        let usage = try await harness.usage(on: Self.day(10, 14)) { parts.append($0) }

        #expect(parts.map { $0.rooms.map(\.room) } == [["E1-306", "IB-508"]])
        #expect(parts.map(\.isComplete) == [false])
        #expect(usage.isComplete)
    }

    @Test("the days read are there again after a relaunch, without those that have passed or another account's")
    func filesKeepTheDays() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let folders = CacheFolders(cache: folder, persistent: folder)
        let files = ClassroomUsageFiles(folders: folders)
        let harness = Harness(files: files)
        harness.account.now = Self.day(10, 14)
        harness.serveFirstDay()
        let wednesday = try await harness.usage(on: Self.day(10, 14))
        #expect(Harness(files: files, now: Self.day(10, 14)).service.keptUsage(on: Self.day(10, 14))?.usage == wednesday)

        harness.account.now = Self.day(10, 15)
        harness.serveFirstDay()
        _ = try await harness.usage(on: Self.day(10, 15))
        #expect(files.load()?.keys.sorted() == [9784])

        ClassroomUsageFiles.forgetAccount(in: AccountStorage(folders: folders))
        #expect(files.load() == nil)
    }

    @Test("a kept day is shown while it reloads for up to a week")
    func aKeptDayAgesOut() async throws {
        let harness = Harness()
        harness.serveFirstDay()
        let usage = try await harness.usage(on: Self.day(10, 14))

        harness.account.now = harness.account.now.addingTimeInterval(6 * 24 * 60 * 60)
        #expect(harness.service.keptUsage(on: Self.day(10, 14))?.usage == usage)
        harness.account.now = harness.account.now.addingTimeInterval(2 * 24 * 60 * 60)
        #expect(harness.service.keptUsage(on: Self.day(10, 14))?.usage == nil)
    }

    @Test("a read that a sign-out ends while it starts over leaves nothing in the log")
    func cancelledRetryIsNotLogged() async throws {
        let harness = Harness()
        let gate = SettingsAPIStub.ReplyGate()
        harness.serve(Pages.errorPage)
        harness.serve(Pages.errorPage)
        harness.serve(Pages.errorPage, gate: gate)

        let read = Task { try await harness.usage(on: Self.day(10, 14)) }
        try await waitUntil { harness.requests.count == 3 }
        harness.account.session.endSignIn()
        gate.open()

        await #expect(throws: CancellationError.self) { try await read.value }
        #expect(harness.account.logged.isEmpty)
        #expect(!ClassroomUsageService.isWorthLogging(URLError(.cancelled)))
    }

    @Test("a date past the calendar's month steps to the next month first")
    func monthStep() async throws {
        let harness = Harness()
        harness.serve(Pages.page(campus: ""))
        harness.serve(Pages.page(calendar: Pages.november, viewState: "november"))
        harness.serve(Pages.page(rows: [Pages.row("IB-508", "..............")], calendar: Pages.november))

        let usage = try await harness.usage(on: Self.day(11, 12))

        #expect(usage.rooms.map(\.room) == ["IB-508"])
        #expect(harness.form(1)["__EVENTARGUMENT"] == "V9801")
        #expect(harness.form(2)["__EVENTARGUMENT"] == "9812")
        #expect(harness.form(2)["__VIEWSTATE"] == "november")
    }

    @Test("a page without the grid signs in again once and starts over")
    func signsInAgainOnce() async throws {
        let harness = Harness()
        harness.serveFirstDay()
        _ = try await harness.usage(on: Self.day(10, 14))
        harness.serve(Pages.signInPage)
        harness.serve(Pages.signInPage)
        harness.serve(Pages.page(campus: ""))
        harness.serve(Pages.page(rows: [Pages.row("TR-209", "..............")]))

        let usage = try await harness.usage(on: Self.day(10, 15))

        #expect(usage.rooms.map(\.room) == ["TR-209"])
        #expect(harness.account.signIns == 1)
        #expect(harness.requests.dropFirst(3).map(\.httpMethod) == ["GET", "GET", "GET", "POST"])
    }

    @Test("a page the site fails to serve is its failure, not a lapsed session to sign in again for")
    func serverFailure() async {
        let harness = Harness()
        harness.serve(Pages.signInPage, status: 502)

        await #expect(throws: SchoolServerError(status: 502)) { try await harness.usage(on: Self.day(10, 15)) }
        #expect(harness.account.signInAttempts == 0)
    }

    @Test("a read waiting to be tried again asks the site nothing after a sign-out")
    func signOutEndsTheRetries() async {
        let harness = Harness()
        harness.serve(Pages.signInPage, status: 502)
        let session = harness.account.session
        let policy = TransientRetry.Policy(delays: [.zero], sleep: { _ in _ = await MainActor.run { session.endSignIn() } })

        await TransientRetry.$policyForTesting.withValue(policy) {
            await #expect(throws: CancellationError.self) { try await harness.usage(on: Self.day(10, 15)) }
        }
        #expect(harness.requests.count == 1)
    }

    @Test("a second page without the grid is an error")
    func unreadableTwice() async {
        let harness = Harness()
        harness.serve(Pages.errorPage)
        harness.serve(Pages.errorPage)
        harness.serve(Pages.errorPage)
        harness.serve(Pages.errorPage)

        await #expect(throws: ClassroomUsageError.unreadable) {
            try await harness.usage(on: Self.day(10, 14))
        }
        #expect(harness.account.signIns == 2)
        #expect(harness.account.logged.map { $0 as? ClassroomUsageError } == [.unreadable])
    }

    @Test("a new school session drops the kept days, so the next read reads the day again")
    func newSessionDropsTheKeptDays() async throws {
        let harness = Harness()
        harness.serveFirstDay()
        _ = try await harness.usage(on: Self.day(10, 14))

        harness.account.session.endSignIn()

        #expect(harness.service.keptUsage(on: Self.day(10, 14))?.usage == nil)
        harness.serveFirstDay()
        _ = try await harness.usage(on: Self.day(10, 14))
        #expect(harness.requests.count == 6)
    }

    @Test("forgetting drops the kept days, so the next read reads the day again")
    func forget() async throws {
        let harness = Harness()
        harness.serveFirstDay()
        _ = try await harness.usage(on: Self.day(10, 14))

        harness.service.forget()

        #expect(harness.service.keptUsage(on: Self.day(10, 14))?.usage == nil)
        harness.serveFirstDay()
        _ = try await harness.usage(on: Self.day(10, 14))
        #expect(harness.requests.count == 6)
    }

    @Test("a read that a sign-out ends does not sign in again after a page without the grid")
    func signOutBeforeTheRetry() async throws {
        let harness = Harness()
        harness.serveFirstDay()
        _ = try await harness.usage(on: Self.day(10, 14))
        let gate = SettingsAPIStub.ReplyGate()
        harness.serve(Pages.signInPage, gate: gate)

        let read = Task { try await harness.usage(on: Self.day(10, 15)) }
        try await waitUntil { harness.requests.count == 4 }
        harness.account.session.endSignIn()
        harness.service.forget()
        gate.open()

        await #expect(throws: CancellationError.self) { try await read.value }
        #expect(harness.requests.count == 4)
        #expect(harness.account.signIns == 0)
    }

    @Test("a read that a sign-out ends leaves the site's status unknown", arguments: [true, false])
    func signOutLeavesTheStatusUnknown(answered: Bool) async throws {
        let harness = Harness()
        harness.serveFirstDay()
        _ = try await harness.usage(on: Self.day(10, 14))
        #expect(harness.service.siteStatus == .ok)
        let gate = SettingsAPIStub.ReplyGate()
        harness.serve(Pages.page(campus: ""))
        SettingsAPIStub.enqueue(
            answered
                ? .init(statusCode: 200, body: Data(Pages.page(rows: [Pages.row("TR-617", "cc............")], viewState: "day").utf8), gate: gate)
                : .init(statusCode: 0, body: Data(), failure: .networkConnectionLost, gate: gate),
            for: harness.url
        )

        let read = Task { try await harness.usage(on: Self.day(10, 15)) }
        try await waitUntil { harness.requests.count == 5 }
        harness.account.session.endSignIn()
        harness.service.forget()
        gate.open()

        await #expect(throws: (any Error).self) { try await read.value }
        #expect(harness.service.siteStatus == .unknown)
    }

    @Test("a read queued behind a sign-out never signs the departed account in again")
    func queuedReadAfterSignOut() async throws {
        let harness = Harness()
        let gate = SettingsAPIStub.ReplyGate()
        harness.serve(Pages.signInPage, gate: gate)
        harness.serve(Pages.signInPage)
        let departed = harness.account.session.signIns.currentSignIn

        let first = Task { try await harness.usage(on: Self.day(10, 14), signIn: departed) }
        try await waitUntil { harness.requests.count == 1 }
        let second = Task { try await harness.usage(on: Self.day(10, 15), signIn: departed) }
        for _ in 0..<5 { await Task.yield() }
        harness.service.forget()
        harness.account.session.endSignIn()
        gate.open()

        await #expect(throws: (any Error).self) { try await first.value }
        await #expect(throws: CancellationError.self) { try await second.value }
        #expect(harness.account.signInAttempts == 0)
        #expect(harness.requests.count == 1)
    }

    @Test("a date that answers with its second page first is read from the first page on")
    func secondPageFirst() async throws {
        let harness = Harness()
        harness.serve(Pages.page(campus: ""))
        harness.serve(Pages.page(
            rows: [Pages.row("TR-617", "cc............")], pager: Pages.secondOfTwoPages, viewState: "second"
        ))
        harness.serve(Pages.page(
            rows: [Pages.row("E1-306", "cccc.........."), Pages.row("IB-508", "..............")],
            pager: Pages.firstOfTwoPages
        ))

        var parts = 0
        let usage = try await harness.usage(on: Self.day(10, 14)) { _ in parts += 1 }

        #expect(usage.rooms.map(\.room) == ["E1-306", "IB-508", "TR-617"])
        #expect(parts == 0)
        #expect(harness.form(2)["__EVENTTARGET"] == "showinfo_grd$_ctl42$_ctl0")
        #expect(harness.form(2)["__VIEWSTATE"] == "second")
        #expect(harness.requests.count == 3)
    }

    private static func pager(_ page: Int) -> String {
        "<tr align=\"left\"><td colspan=\"15\"><span>\(page)</span>&nbsp;"
            + "<a href=\"\(Pages.postback("pager$\(page + 1)", ""))\">\(page + 1)</a></td></tr>"
    }

    private static func serveFailingRetry(_ harness: Harness) {
        harness.serve(Pages.errorPage)
        harness.serve(Pages.errorPage)
    }

    @Test("a pager that runs past 20 pages gives no day rather than part of one")
    func pageCap() async {
        let harness = Harness()
        harness.serve(Pages.page(campus: ""))
        for page in 1...20 {
            harness.serve(Pages.page(rows: [Pages.row("TR-\(500 + page)", "..............")], pager: Self.pager(page)))
        }
        Self.serveFailingRetry(harness)

        await #expect(throws: ClassroomUsageError.unreadable) { try await harness.usage(on: Self.day(10, 14)) }

        let targets = harness.requests.indices.compactMap { harness.form($0)["__EVENTTARGET"] }
        #expect(targets.filter { $0.hasPrefix("pager$") }.count == 19)
        #expect(!targets.contains("pager$21"))
    }

    @Test("a pager that answers with a page already read gives no day")
    func repeatedPage() async {
        let harness = Harness()
        harness.serve(Pages.page(campus: ""))
        harness.serve(Pages.page(rows: [Pages.row("TR-209", "..............")], pager: Pages.firstOfTwoPages))
        harness.serve(Pages.page(rows: [Pages.row("TR-209", "..............")], pager: Pages.firstOfTwoPages))
        Self.serveFailingRetry(harness)

        await #expect(throws: ClassroomUsageError.unreadable) { try await harness.usage(on: Self.day(10, 14)) }
        #expect(harness.requests.count == 5)
    }

    @Test("an answer that leaves another campus chosen is not read as a day without rooms")
    func mainCampusOnly() async {
        let harness = Harness()
        for _ in 0..<4 { harness.serve(Pages.page(campus: "HHC")) }

        await #expect(throws: ClassroomUsageError.unreadable) { try await harness.usage(on: Self.day(10, 14)) }
        #expect(harness.requests.map(\.httpMethod) == ["GET", "POST", "GET", "POST"])
        #expect(harness.account.signIns == 0)
    }

    @Test("a day still loading when the user signs out is not kept")
    func signOutDuringARead() async throws {
        let harness = Harness()
        let gate = SettingsAPIStub.ReplyGate()
        harness.serve(Pages.page(campus: ""))
        harness.serve(Pages.page(rows: [Pages.row("TR-209", "..............")]), gate: gate)

        let read = Task { try await harness.usage(on: Self.day(10, 14)) }
        try await waitUntil { harness.requests.count == 2 }
        harness.account.session.endSignIn()
        harness.service.forget()
        gate.open()

        await #expect(throws: CancellationError.self) { try await read.value }
        #expect(harness.service.keptUsage(on: Self.day(10, 14))?.usage == nil)
    }
}
