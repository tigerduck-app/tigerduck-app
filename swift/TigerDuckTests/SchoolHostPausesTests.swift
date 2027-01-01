import Foundation
import Testing
@testable import TigerDuck

@Suite("Pauses of the school's hosts")
@MainActor
struct SchoolHostPausesTests {
    private static let start = ContinuousClock.now

    private static func at(_ seconds: Double) -> ContinuousClock.Instant { start + .seconds(seconds) }

    private static let url = URL(string: "https://busy.ntust.edu.tw/page")!

    private static func answer(_ status: Int, _ headers: [String: String] = [:], from url: URL = url) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!
    }

    @Test("a 429 pauses its host alone, for as long as its Retry-After says")
    func pausesTheHost() {
        let pauses = SchoolHostPauses()
        pauses.noteAnswer(Self.answer(429, ["Retry-After": "90"]), at: Self.at(0))

        #expect(pauses.pauseLeft(for: URL(string: "https://BUSY.ntust.edu.tw./other"), at: Self.at(30)) == .seconds(60))
        #expect(pauses.pauseLeft(for: URL(string: "https://moodle2.ntust.edu.tw/"), at: Self.at(30)) == nil)
        #expect(pauses.pauseLeft(for: Self.url, at: Self.at(90)) == nil)
    }

    @Test("without a Retry-After the wait starts at a minute and doubles with each 429 after it, until another answer")
    func growsWithoutAHeader() {
        let pauses = SchoolHostPauses()
        var now = 0.0
        for wait in [60.0, 120, 240, 480, 900, 900] {
            pauses.noteAnswer(Self.answer(429), at: Self.at(now))
            #expect(pauses.pauseLeft(for: Self.url, at: Self.at(now)) == .seconds(wait))
            now += wait
        }
        pauses.noteAnswer(Self.answer(200), at: Self.at(now))
        pauses.noteAnswer(Self.answer(429), at: Self.at(now))
        #expect(pauses.pauseLeft(for: Self.url, at: Self.at(now)) == .seconds(60))
    }

    @Test("answers of requests sent before the 429 neither end the pause nor lengthen it")
    func answersUnderWay() {
        let pauses = SchoolHostPauses()
        pauses.noteAnswer(Self.answer(429), at: Self.at(0))
        for status in [200, 429, 503] { pauses.noteAnswer(Self.answer(status), at: Self.at(1)) }
        pauses.noteAnswer(Self.answer(429, ["Retry-After": "5"]), at: Self.at(1))
        #expect(pauses.pauseLeft(for: Self.url, at: Self.at(1)) == .seconds(59))
    }

    @Test("a 429 that asks for a longer wait than the one under way lengthens it")
    func aLongerWait() {
        let pauses = SchoolHostPauses()
        pauses.noteAnswer(Self.answer(429, ["Retry-After": "1"]), at: Self.at(0))
        pauses.noteAnswer(Self.answer(429, ["Retry-After": "300"]), at: Self.at(0.5))
        #expect(pauses.pauseLeft(for: Self.url, at: Self.at(0.5)) == .seconds(300))
        pauses.noteAnswer(Self.answer(429, ["Retry-After": "3600"]), at: Self.at(1))
        #expect(pauses.pauseLeft(for: Self.url, at: Self.at(1)) == .seconds(3600))
    }

    @Test("a 403, a 5xx and Moodle's maintenance page pause nothing", arguments: [200, 403, 500, 503])
    func otherAnswers(status: Int) {
        let pauses = SchoolHostPauses()
        pauses.noteAnswer(Self.answer(status, ["Retry-After": "300"]), at: Self.at(0))
        #expect(pauses.pauseLeft(for: Self.url, at: Self.at(0)) == nil)
    }

    @Test("Retry-After is read as seconds or as a date by the server's clock", arguments: [
        ("120", 120), (" 5 ", 5), ("Fri, 01 Jan 2027 04:01:30 GMT", 90), ("0", nil), ("-3", nil), ("soon", nil),
        ("Fri, 01 Jan 2027 03:00:00 GMT", nil), ("99999999999", 86_400),
    ] as [(String, Int?)])
    func retryAfter(header: String, seconds: Int?) {
        let answer = Self.answer(429, ["Retry-After": header, "Date": "Fri, 01 Jan 2027 04:00:00 GMT"])
        #expect(SchoolHostPauses.retryAfter(answer) == seconds.map { .seconds($0) })
    }

    @Test("a host that could not be reached for ten seconds is asked once at a time, until it answers or a minute passes")
    func outage() {
        let pauses = SchoolHostPauses()
        for seconds in [0.0, 1, 4, 9] {
            pauses.noteUnreachable(Self.url, at: Self.at(seconds))
            #expect(!pauses.staysUnreachable(Self.url))
        }
        pauses.noteUnreachable(Self.url, at: Self.at(30))
        #expect(pauses.staysUnreachable(Self.url))
        pauses.noteUnreachable(Self.url, at: Self.at(91))
        #expect(!pauses.staysUnreachable(Self.url))
        for seconds in [91.1, 91.2, 91.3, 110, 130] { pauses.noteUnreachable(Self.url, at: Self.at(seconds)) }
        #expect(!pauses.staysUnreachable(Self.url))
        pauses.noteUnreachable(Self.url, at: Self.at(140))
        #expect(pauses.staysUnreachable(Self.url))
        pauses.noteAnswer(Self.answer(200), at: Self.at(141))
        #expect(!pauses.staysUnreachable(Self.url))
    }
}
