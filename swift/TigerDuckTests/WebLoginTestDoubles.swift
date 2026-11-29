import Foundation
@testable import TigerDuck

/// The three pairing calls, each answering what the test sets, recording what was asked for which
/// code and under which sign-in.
@MainActor
final class FakePairings: WebPairings {
    private(set) var calls: [String] = []
    private(set) var signIns: [SignIn] = []
    var name: (WebLoginCode) -> String = { _ in "" }
    var inspect: (String) async throws -> WebPairing
    var approve: (String) async throws -> WebPairing
    var deny: (String) async throws -> Void = { _ in }

    init(answer: WebPairing) {
        inspect = { _ in answer }
        approve = { _ in answer }
    }

    func inspect(_ code: WebLoginCode, for signIn: SignIn) async throws -> WebPairing {
        try await inspect(record("inspect", code, signIn))
    }

    func approve(_ code: WebLoginCode, for signIn: SignIn) async throws -> WebPairing {
        try await approve(record("approve", code, signIn))
    }

    func deny(_ code: WebLoginCode, for signIn: SignIn) async throws {
        try await deny(record("deny", code, signIn))
    }

    private func record(_ call: String, _ code: WebLoginCode, _ signIn: SignIn) -> String {
        let name = name(code)
        calls.append(name.isEmpty ? call : "\(call) \(name)")
        signIns.append(signIn)
        return name
    }
}

/// An answer held until the test lets it go.
@MainActor
final class HeldAnswer<Value> {
    private var waiting: [CheckedContinuation<Value, any Error>] = []
    private var result: Result<Value, any Error>?

    var isWaiting: Bool { !waiting.isEmpty }

    func value() async throws -> Value {
        if let result { return try result.get() }
        return try await withCheckedThrowingContinuation { waiting.append($0) }
    }

    func send(_ value: Value) { finish(.success(value)) }

    func fail(_ error: any Error) { finish(.failure(error)) }

    private func finish(_ result: Result<Value, any Error>) {
        self.result = result
        let resumed = waiting
        waiting = []
        resumed.forEach { $0.resume(with: result) }
    }
}

/// A clock the test moves: the page's countdown sleeps on it until `advance(by:)` passes its deadline.
@MainActor
final class ManualWebLoginClock {
    private(set) var now = ContinuousClock.now
    private let wallStart = Date(timeIntervalSince1970: 1_795_939_200)
    private let start: ContinuousClock.Instant
    private var sleepers: [UUID: (deadline: ContinuousClock.Instant, wake: CheckedContinuation<Void, any Error>)] = [:]

    init() { start = now }

    var sleeping: Int { sleepers.count }

    var clock: WebLoginClock {
        WebLoginClock(
            now: { MainActor.assumeIsolated { self.now } },
            sleep: { deadline in try await self.sleep(until: deadline) },
            wallNow: { MainActor.assumeIsolated { self.wallStart.addingTimeInterval(Self.seconds(self.start.duration(to: self.now))) } }
        )
    }

    func advance(by duration: Duration) {
        now += duration
        for (id, sleeper) in sleepers where sleeper.deadline <= now {
            sleepers[id] = nil
            sleeper.wake.resume()
        }
    }

    private func sleep(until deadline: ContinuousClock.Instant) async throws {
        guard deadline > now else { return }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (wake: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled { wake.resume(throwing: CancellationError()) } else { sleepers[id] = (deadline, wake) }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.sleepers.removeValue(forKey: id)?.wake.resume(throwing: CancellationError()) }
        }
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }
}

extension WebPairing {
    static func test(number: String = "0420", expiresIn: Int? = 120, expiresAt: Date? = nil) -> WebPairing {
        WebPairing(
            confirmationNumber: number,
            client: WebClient(
                browser: "Chrome", os: "macOS", city: "Taipei", region: "Taipei City", country: "TW",
                latitude: 25.0, longitude: 121.5, network: "127.0.0.0/24"
            ),
            createdAt: nil, expiresAt: expiresAt, expiresIn: expiresIn
        )
    }
}
