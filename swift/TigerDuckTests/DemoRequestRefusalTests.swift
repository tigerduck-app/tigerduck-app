import Foundation
import os
import Testing
@testable import TigerDuck

private nonisolated final class SeriesRefusal: DemoRequestRefusal {
    static let series = SignInSeries()
    static let update = OSAllocatedUnfairLock(initialState: false)

    override class var signIns: SignInSeries { series }
    override class var awaitsUpdate: Bool { update.withLock { $0 } }
}

@Suite("Demo account request refusal", .serialized)
@MainActor
struct DemoRequestRefusalTests {
    @Test("every session the app makes asks the demo refusal before anything else")
    func everySessionAsksTheRefusalFirst() {
        var sessions = [
            SchoolSessions.pinned(.ephemeral),
            NTUSTSessionManager.shared.session,
            MoodleWebserviceClient.session,
            SemesterCatalog.session,
            LibraryRequests.session,
            BackendClient.session,
            BackendClient.catalogSession,
            BackendClient.pinDocumentSession,
        ]
        #if os(iOS)
        sessions.append(MailBodyImage.session)
        #endif

        for session in sessions {
            #expect(session.configuration.protocolClasses?.first == DemoRequestRefusal.self)
        }
    }

    @Test("during the demo a request fails before the network, one from a background task too, and after it goes out")
    func demoRequestsFailBeforeTheNetwork() async throws {
        let url = SettingsAPIStub.uniqueBaseURL().appendingPathComponent("refresh")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SettingsAPIStub.self] + (configuration.protocolClasses ?? [])
        let session = URLSession(configuration: configuration.refusingDemoRequests(with: SeriesRefusal.self))
        defer { SeriesRefusal.series.end() }

        SeriesRefusal.series.startDemo()
        let refused = await Task.detached { () -> URLError.Code? in
            do {
                _ = try await session.data(from: url)
                return nil
            } catch {
                return (error as? URLError)?.code
            }
        }.value

        #expect(refused == .notConnectedToInternet)
        #expect(SettingsAPIStub.requests(for: url).isEmpty)

        SeriesRefusal.series.end()
        SettingsAPIStub.enqueue(SettingsAPIStub.StubResponse(statusCode: 200, body: Data()), for: url)
        let (_, response) = try await session.data(from: url)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(SettingsAPIStub.requests(for: url).count == 1)
    }

    @Test("an app that has to be updated asks only for the minimum version, and the demo not even that")
    func anUpdateLeavesOnlyTheMinimumVersion() throws {
        SeriesRefusal.update.withLock { $0 = true }
        defer {
            SeriesRefusal.update.withLock { $0 = false }
            SeriesRefusal.series.end()
        }
        let minimum = URLRequest(url: try #require(URL(string: "https://api.tigerduck.app/v4/app-home?platform=ios")))

        #expect(SeriesRefusal.canInit(with: URLRequest(url: try #require(URL(string: "https://example.invalid/v4/feed")))))
        #expect(SeriesRefusal.canInit(with: URLRequest(url: try #require(URL(string: "https://example.invalid/app-home")))))
        #expect(!SeriesRefusal.canInit(with: minimum))

        SeriesRefusal.series.startDemo()
        #expect(SeriesRefusal.canInit(with: minimum))
    }

    @Test("during the demo the refusal claims web requests only, not file or data URLs")
    func onlyWebRequestsAreRefused() throws {
        SeriesRefusal.series.startDemo()
        defer { SeriesRefusal.series.end() }

        #expect(SeriesRefusal.canInit(with: URLRequest(url: try #require(URL(string: "HTTPS://example.invalid")))))
        #expect(SeriesRefusal.canInit(with: URLRequest(url: try #require(URL(string: "http://example.invalid")))))
        #expect(!SeriesRefusal.canInit(with: URLRequest(url: try #require(URL(string: "data:text/plain,demo")))))
        #expect(!SeriesRefusal.canInit(with: URLRequest(url: URL.temporaryDirectory)))
    }
}
