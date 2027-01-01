import Foundation
import os

nonisolated final class SchoolHostPauses: Sendable {
    typealias Instant = ContinuousClock.Instant

    static let shared = SchoolHostPauses()
    static let firstWait: Duration = .seconds(60)
    static let longestUnaskedWait: Duration = .seconds(15 * 60)
    static let triesEndAfter: Duration = .seconds(10)
    static let failuresBeforeTriesEnd = 4
    static let failuresCountApart: Duration = .milliseconds(500)
    static let outageEndsAfter: Duration = .seconds(60)

    private struct Pause {
        let wait: Duration
        let end: Instant
    }

    private struct Outage {
        let began: Instant
        var latest: Instant
        var failures = 1
    }

    private let state = OSAllocatedUnfairLock(initialState: (pauses: [String: Pause](), outages: [String: Outage]()))

    func pauseLeft(for url: URL?, at now: Instant = .now) -> Duration? {
        guard let host = Self.host(of: url), let end = state.withLock({ $0.pauses[host]?.end }), end > now else { return nil }
        return end - now
    }

    func noteAnswer(_ response: HTTPURLResponse, at now: Instant = .now) {
        guard let host = Self.host(of: response.url) else { return }
        state.withLock {
            $0.outages[host] = nil
            let earlier = $0.pauses[host]
            let isPaused = earlier.map { $0.end > now } ?? false
            guard response.statusCode == 429 else {
                if !isPaused { $0.pauses[host] = nil }
                return
            }
            let asked = Self.retryAfter(response)
            if isPaused, asked == nil { return }
            let wait = asked ?? min(earlier.map { $0.wait * 2 } ?? Self.firstWait, Self.longestUnaskedWait)
            if let earlier, earlier.end >= now + wait { return }
            $0.pauses[host] = Pause(wait: wait, end: now + wait)
        }
    }

    func noteUnreachable(_ url: URL?, at now: Instant = .now) {
        guard let url, CredentialPost.isSchoolTarget(url), let host = Self.host(of: url) else { return }
        state.withLock {
            if let outage = $0.outages[host], now - outage.latest < Self.outageEndsAfter {
                guard now - outage.latest >= Self.failuresCountApart else { return }
                $0.outages[host] = Outage(began: outage.began, latest: now, failures: outage.failures + 1)
            } else {
                $0.outages[host] = Outage(began: now, latest: now)
            }
        }
    }

    func staysUnreachable(_ url: URL?) -> Bool {
        guard let host = Self.host(of: url), let outage = state.withLock({ $0.outages[host] }) else { return false }
        return outage.failures >= Self.failuresBeforeTriesEnd && outage.latest - outage.began >= Self.triesEndAfter
    }

    private static func host(of url: URL?) -> String? { url?.host.map(TLSPinMatcher.hostName) }

    /// RFC 9110, section 10.2.3: whole seconds, or a date by the server's clock.
    static func retryAfter(_ response: HTTPURLResponse) -> Duration? {
        guard let value = response.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespaces) else { return nil }
        let seconds = Int(value).map(Double.init) ?? date(value).map {
            $0.timeIntervalSince(response.value(forHTTPHeaderField: "Date").flatMap(date) ?? Date())
        }
        guard let seconds, seconds > 0 else { return nil }
        return .seconds(min(seconds, 24 * 60 * 60))
    }

    private static func date(_ value: String) -> Date? {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = .gmt
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return format.date(from: value)
    }
}

nonisolated final class PausedHostAnswer: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { SchoolHostPauses.shared.pauseLeft(for: request.url) != nil }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable, userInfo: [
            NSLocalizedDescriptionKey: String(localized: "error_invalid_server_response"),
        ]))
    }

    override func stopLoading() {}
}

nonisolated extension TLSPinningDelegate: URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        guard let response = task.response as? HTTPURLResponse else { return }
        SchoolHostPauses.shared.noteAnswer(response)
    }
}
