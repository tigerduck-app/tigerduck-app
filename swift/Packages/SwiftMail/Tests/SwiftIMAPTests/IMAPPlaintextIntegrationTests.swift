import Foundation
import Testing
@testable import SwiftMail

#if os(macOS)
    private extension IMAPServer {
        func storeFailingLogin() {
            let method = AuthenticationMethod.xoauth2(email: "testuser", accessTokenProvider: { throw IMAPError.timeout })
            authentication = Authentication(method: method)
        }
    }

    @Suite(.serialized, .timeLimit(.minutes(1)))
    struct IMAPPlaintextIntegrationTests {
        @Test(.timeLimit(.minutes(1)))
        func connectsToPlaintextIMAPServer() async throws {
            let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let maildir = tempRoot.appendingPathComponent("Maildir")
            let curDir = maildir.appendingPathComponent("cur")
            let newDir = maildir.appendingPathComponent("new")

            try FileManager.default.createDirectory(at: curDir, withIntermediateDirectories: true, attributes: nil)
            try FileManager.default.createDirectory(at: newDir, withIntermediateDirectories: true, attributes: nil)
            defer {
                try? FileManager.default.removeItem(at: tempRoot)
            }

            let sampleMessage = """
            From: Test Sender <sender@example.com>\r
            To: Test Recipient <recipient@example.com>\r
            Subject: Integration Test\r
            Date: Thu, 01 Jan 2026 00:00:00 +0000\r
            Message-ID: <test@example.com>\r
            Content-Type: text/plain; charset=utf-8\r
            \r
            Hello from IMAP integration test.\r
            """
            let messageURL = curDir.appendingPathComponent("1.eml")
            try sampleMessage.data(using: .utf8)?.write(to: messageURL)

            let testServer = try IMAPTestServer(
                host: "localhost",
                port: 0,
                username: "testuser",
                password: "testpass",
                maildirURL: maildir
            )
            try testServer.start()

            try await testServer.run {
                let server = IMAPServer(host: "127.0.0.1", port: testServer.port, useTLS: false)
                try await server.connect()
                try await server.login(username: "testuser", password: "testpass")
                let status = try await server.selectMailbox("INBOX")
                #expect(status.messageCount == 1)
                let readOnlyStatus = try await server.examineMailbox("INBOX")
                #expect(readOnlyStatus.messageCount == 1)
                #expect(readOnlyStatus.isReadOnly)
                try await server.disconnect()
            }
        }

        /// Upstream, this test disconnected and then relied on `examineMailbox` silently
        /// reconnecting and logging back in. TigerDuck change 4 (see `VENDORED.md`) deliberately
        /// removes that: `closeAllConnections()` clears the stored `authentication`, so the next
        /// command fails as no-longer-authenticated instead. The namespace-prefix resolution the
        /// test's name refers to is still asserted — before the disconnect, where it belongs —
        /// and the disconnect half now asserts the new contract.
        @Test(.timeLimit(.minutes(1)))
        func resolvesExamineMailboxPathAndDoesNotSilentlyReLogInAfterDisconnect() async throws {
            let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let maildir = tempRoot.appendingPathComponent("Maildir")
            try FileManager.default.createDirectory(at: maildir, withIntermediateDirectories: true)
            defer {
                try? FileManager.default.removeItem(at: tempRoot)
            }

            let testServer = try IMAPTestServer(
                host: "localhost",
                port: 0,
                username: "testuser",
                password: "testpass",
                personalNamespacePrefix: "INBOX.",
                namespaceDelimiter: ".",
                maildirURL: maildir
            )
            try testServer.start()

            try await testServer.run {
                let server = IMAPServer(host: "127.0.0.1", port: testServer.port, useTLS: false)
                try await server.connect()
                try await server.login(username: "testuser", password: "testpass")

                let status = try await server.examineMailbox("Sent")
                #expect(status.isReadOnly)
                #expect(testServer.lastExaminedMailbox == "INBOX.Sent")

                try await server.disconnect()
                await #expect(throws: (any Error).self) {
                    _ = try await server.examineMailbox("Sent")
                }
            }
        }

        /// Pins TigerDuck change 15 (see `VENDORED.md`).
        @Test("A login inside a command that fails says so, and a server out of reach does not")
        func failedReauthentication() async throws {
            let maildir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: maildir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: maildir) }
            let testServer = try IMAPTestServer(maildirURL: maildir)
            try testServer.start()
            let server = IMAPServer(host: "127.0.0.1", port: testServer.port, transportSecurity: .plainText)

            try await testServer.run {
                try await server.connect()
                try await server.login(username: "testuser", password: "testpass")
                try await server.primaryConnection.disconnect()
                _ = try await server.listMailboxes()

                try await server.primaryConnection.disconnect()
                await server.storeFailingLogin()
                await #expect(throws: IMAPReauthenticationError.self) { _ = try await server.listMailboxes() }
                try await server.primaryConnection.disconnect()
            }
            await #expect {
                _ = try await server.listMailboxes()
            } throws: { !($0 is IMAPReauthenticationError) }
        }
    }
#endif
