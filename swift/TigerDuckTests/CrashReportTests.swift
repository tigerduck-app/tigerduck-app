import Defaults
import Foundation
import Testing
@testable import TigerDuck

@Suite("Crash reports")
struct CrashReportTests {
    private static func node(_ image: String, _ offset: Int, uuid: String = "0A1B2C3D-0000-4000-8000-00000000000F", sub: String = "") -> String {
        #"{"binaryName":"\#(image)","binaryUUID":"\#(uuid)","offsetIntoBinaryTextSegment":\#(offset),"sampleCount":1,"address":1\#(sub)}"#
    }

    private static func report(_ id: String) -> CrashReport {
        CrashReport(
            client_report_id: id, user_id: nil, source: "metrickit", platform: "ios", app_version: "4.1.1",
            app_build: "135", os_version: "iPhone OS 26.1 (23B85)", model: "iPhone17,1",
            exception_type: "EXC_BAD_ACCESS (SIGSEGV)", occurred_at: "2026-12-02T01:00:00Z",
            frames: [.init(image: "TigerDuck", offset: 16, build_id: nil, in_app: true)]
        )
    }

    @Test("the crashed thread's frames come top first, with the app's own marked")
    func framesComeFromTheCrashedThread() throws {
        let caller = Self.node("TigerDuck", 4096)
        let top = Self.node("libswiftCore.dylib", 512, sub: #","subFrames":[\#(caller)]"#)
        let other = Self.node("libsystem_kernel.dylib", 8)
        let json = #"{"callStackPerThread":true,"callStacks":[{"threadAttributed":false,"callStackRootFrames":[\#(other)]},{"threadAttributed":true,"callStackRootFrames":[\#(top)]}]}"#

        let frames = CrashReport.frames(fromCallStackTree: Data(json.utf8), appImage: "TigerDuck")

        #expect(frames.map(\.image) == ["libswiftCore.dylib", "TigerDuck"])
        #expect(frames.map(\.offset) == [512, 4096])
        #expect(frames.map(\.in_app) == [false, true])
        #expect(frames.first?.build_id == "0A1B2C3D-0000-4000-8000-00000000000F")
    }

    @Test("an empty crashed-thread stack falls back to another thread's, and a nameless image reads as ?")
    func anEmptyCrashedStackFallsBack() {
        let other = Self.node("", 8)
        let json = #"{"callStacks":[{"threadAttributed":true,"callStackRootFrames":[]},{"threadAttributed":false,"callStackRootFrames":[\#(other)]}]}"#

        let frames = CrashReport.frames(fromCallStackTree: Data(json.utf8), appImage: "TigerDuck")

        #expect(frames.map(\.image) == ["?"])
    }

    @Test("text fields drop control characters and keep to their length")
    func linesAreCleaned() {
        #expect(CrashReport.line("iPhone OS 26.1\n(23B85)\u{0}", max: 32) == "iPhone OS 26.1(23B85)")
        #expect(CrashReport.line(String(repeating: "x", count: 40), max: 32).count == 32)
    }

    @Test("a stack deeper than the backend takes keeps its top 64 frames, and a build id that is not hex is left out")
    func deepStacksAreCut() {
        var tree = Self.node("TigerDuck", 0)
        for depth in 1...80 {
            tree = Self.node("Image\(depth)", depth, uuid: "not-hex", sub: #","subFrames":[\#(tree)]"#)
        }
        let json = #"{"callStacks":[{"callStackRootFrames":[\#(tree)]}]}"#

        let frames = CrashReport.frames(fromCallStackTree: Data(json.utf8), appImage: "TigerDuck")

        #expect(frames.count == CrashReport.maxFrames)
        #expect(frames.first?.image == "Image80")
        #expect(frames.allSatisfy { $0.build_id == nil })
        #expect(CrashReport.frames(fromCallStackTree: Data("{}".utf8), appImage: "TigerDuck").isEmpty)
    }

    @Test("a build id the backend would refuse is left out: empty, longer than 64, or not hex")
    func buildIdsKeepToTheBackendsForm() {
        #expect(CrashReport.buildId("0A1B2C3D-0000-4000-8000-00000000000F") == "0A1B2C3D-0000-4000-8000-00000000000F")
        #expect(CrashReport.buildId("") == nil)
        #expect(CrashReport.buildId(String(repeating: "a", count: 65)) == nil)
        #expect(CrashReport.buildId("not-hex") == nil)
    }

    @Test("a crash names the account its launch last held, and none when its process id is unknown or reused or the kept launches start after it")
    func aCrashNamesItsLaunchsLastAccount() {
        let first = UUID().uuidString, second = UUID().uuidString
        let launches = (0..<5).map { _ in UUID() }
        let start = Date(timeIntervalSince1970: 1_000_000)
        func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }
        LaunchAccounts.forget()
        defer { LaunchAccounts.forget() }

        LaunchAccounts.note(accessToken: Self.token(sub: first), launch: launches[0], started: at(0), pid: 101)
        LaunchAccounts.note(accessToken: Self.token(sub: second), launch: launches[1], started: at(10), pid: 102)
        LaunchAccounts.note(accessToken: nil, launch: launches[1], started: at(10), pid: 102)
        LaunchAccounts.note(accessToken: nil, launch: launches[2], started: at(20), pid: 103)
        LaunchAccounts.note(accessToken: Self.token(sub: second), launch: launches[2], started: at(20), pid: 103)
        LaunchAccounts.note(accessToken: Self.token(sub: second), launch: launches[3], started: at(30), pid: 101)

        #expect(LaunchAccounts.userId(ofLaunch: 102, crashedAfter: at(11), current: launches[4]) == nil)
        #expect(LaunchAccounts.userId(ofLaunch: 103, crashedAfter: at(21), current: launches[4]) == second)
        #expect(LaunchAccounts.userId(ofLaunch: 101, crashedAfter: at(1), current: launches[4]) == nil)
        #expect(LaunchAccounts.userId(ofLaunch: 101, crashedAfter: at(1), current: launches[3]) == first)
        #expect(LaunchAccounts.userId(ofLaunch: 999, crashedAfter: at(21), current: launches[4]) == nil)
        #expect(LaunchAccounts.userId(ofLaunch: 103, crashedAfter: at(-1), current: launches[4]) == nil)

        for pid in Int32(200)..<220 {
            LaunchAccounts.note(accessToken: nil, launch: UUID(), started: at(TimeInterval(pid)), pid: pid)
        }
        #expect(LaunchAccounts.userId(ofLaunch: 103, crashedAfter: at(21), current: launches[4]) == nil)
        #expect(Defaults[.crashLaunchAccounts].count == LaunchAccounts.kept)
    }

    @Test("the exception type is the Objective-C name, else the Mach exception and signal, never a message")
    func theExceptionTypeIsATypeOnly() {
        #expect(CrashReport.exceptionType(mach: 1, signal: 11, objectiveC: nil) == "EXC_BAD_ACCESS (SIGSEGV)")
        #expect(CrashReport.exceptionType(mach: 6, signal: 5, objectiveC: nil) == "EXC_BREAKPOINT (SIGTRAP)")
        #expect(CrashReport.exceptionType(mach: 10, signal: 6, objectiveC: "NSInvalidArgumentException") == "NSInvalidArgumentException")
        #expect(CrashReport.exceptionType(mach: 10, signal: 6, objectiveC: "Bad: student@example.com") == "EXC_CRASH (SIGABRT)")
        #expect(CrashReport.exceptionType(mach: nil, signal: nil, objectiveC: "Name\twith tab") == "unknown")
        #expect(CrashReport.exceptionType(mach: 99, signal: nil, objectiveC: "") == "EXC_99")
        #expect(CrashReport.exceptionType(mach: nil, signal: nil, objectiveC: nil) == "unknown")
    }

    private static func token(_ claims: String) -> String {
        let payload = Data(claims.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "eyJhbGciOiJIUzI1NiJ9.\(payload).c2ln"
    }

    private static func token(sub: String) -> String {
        token(#"{"sub":"\#(sub)","sid":3}"#)
    }

    @Test("the account is read from the access token's subject, and only a UUID is sent")
    func theAccountComesFromTheToken() {
        let id = "6F9619FF-8B86-4D11-B42D-00C04FC964FF"

        #expect(CrashReport.userId(fromAccessToken: Self.token(sub: id)) == id)
        #expect(CrashReport.userId(fromAccessToken: Self.token(#"{"sub":"student"}"#)) == nil)
        #expect(CrashReport.userId(fromAccessToken: "opaque") == nil)
        #expect(CrashReport.userId(fromAccessToken: nil) == nil)
    }

    @Test("waiting reports keep one upload's worth, the newest, each once")
    @MainActor
    func waitingReportsAreCapped() {
        let pending = (0..<15).map { Self.report("report-\($0)") }
        let arriving = (10..<30).map { Self.report("report-\($0)") }

        let kept = CrashReportUploads.keeping(pending, adding: arriving)

        #expect(kept.count == CrashReportUploads.kept)
        #expect(kept.first?.client_report_id == "report-10")
        #expect(kept.last?.client_report_id == "report-29")
        #expect(Set(kept.map(\.client_report_id)).count == kept.count)
    }

    @Test("only a body the backend cannot read is dropped; a device that can still send later keeps its reports")
    func onlyAnUnreadableBodyDropsReports() {
        #expect(CrashReportUploads.dropsAfter(PushAPIError.httpStatus(422, body: "")))
        #expect(CrashReportUploads.dropsAfter(PushAPIError.httpStatus(413, body: "")))
        #expect(!CrashReportUploads.dropsAfter(PushAPIError.httpStatus(403, body: "")))
        #expect(!CrashReportUploads.dropsAfter(PushAPIError.httpStatus(404, body: "")))
        #expect(!CrashReportUploads.dropsAfter(PushAPIError.httpStatus(400, body: "")))
        #expect(!CrashReportUploads.dropsAfter(PushAPIError.httpStatus(429, body: "")))
        #expect(!CrashReportUploads.dropsAfter(PushAPIError.httpStatus(401, body: "")))
        #expect(!CrashReportUploads.dropsAfter(PushAPIError.httpStatus(503, body: "")))
        #expect(!CrashReportUploads.dropsAfter(URLError(.notConnectedToInternet)))
    }

    @Test("a report carries only the fields the backend takes")
    func aReportHasOnlyTheBackendsFields() throws {
        let data = try BackendClient.encoder.encode(Self.report("report-1"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let frame = try #require((json["frames"] as? [[String: Any]])?.first)

        #expect(Set(json.keys) == [
            "client_report_id", "source", "platform", "app_version", "app_build", "os_version", "model",
            "exception_type", "occurred_at", "frames",
        ])
        #expect(Set(frame.keys) == ["image", "offset", "in_app"])
    }
}
