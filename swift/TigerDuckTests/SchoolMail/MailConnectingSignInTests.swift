#if os(iOS)
import Foundation
import Network
import Testing
@testable import TigerDuck

struct MailConnectingSignInTests {
    @Test("a send called off while the connection opened never sends the password", arguments: [true, false])
    func sending(isCalledOff: Bool) async throws {
        let server = try LineServer(greeting: "220 example.com ESMTP") { line in
            switch line.prefix(4) {
            case "EHLO": "250-example.com\r\n250 AUTH PLAIN LOGIN"
            case "QUIT": "221 Bye"
            default: "535 Refused"
            }
        }
        let config = try await server.start()
        defer { server.stop() }

        await #expect(throws: (any Error).self) {
            try await MailSMTP.send(
                Data("Subject: x\r\n\r\nx".utf8), from: "a@example.com", to: ["b@example.com"],
                studentID: "B00000000", password: "not-a-password", config: config, unless: { isCalledOff }
            )
        }
        #expect(server.received.contains("EHLO"))
        #expect(server.received.contains("AUTH") == !isCalledOff)
    }

    @Test("a mailbox opened for a sign-in that ended while it connected never sends the password", arguments: [true, false])
    func opening(isCalledOff: Bool) async throws {
        let server = try LineServer(greeting: "* OK [CAPABILITY IMAP4rev1] example.com") { line in
            let tag = line.prefix { $0 != " " }
            return line.contains("CAPABILITY") ? "* CAPABILITY IMAP4rev1\r\n\(tag) OK Done" : "\(tag) NO Refused"
        }
        let config = try await server.start()
        defer { server.stop() }

        await #expect(throws: (any Error).self) {
            try await LiveMailClient(config: config).login(
                studentID: "B00000000", password: "not-a-password", unless: { isCalledOff }
            )
        }
        #expect(server.received.contains("not-a-password") == !isCalledOff)
    }
}

/// Sends its greeting and one answer per line, in plain text on the loopback address.
private final class LineServer: @unchecked Sendable {
    struct Failed: Error {}

    private let listener: NWListener
    private let queue = DispatchQueue(label: "LineServer")
    private let lock = NSLock()
    private let answer: @Sendable (String) -> String
    private var text = ""
    private var unread = ""

    var received: String { lock.withLock { text } }

    init(greeting: String, answer: @escaping @Sendable (String) -> String) throws {
        self.answer = answer
        listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: queue)
            connection.send(content: Data((greeting + "\r\n").utf8), completion: .idempotent)
            receive(on: connection)
        }
    }

    func start() async throws -> MailServerConfig {
        guard let port = await listener.startAndReadPort(on: queue).map(Int.init) else { throw Failed() }
        return MailServerConfig(
            addressDomain: "example.com", organizationDomain: "example.com",
            imapHost: "127.0.0.1", imapPort: port, imapScheme: .plaintext,
            smtpHost: "127.0.0.1", smtpPort: port, smtpScheme: .plaintext, isOverridden: true
        )
    }

    func stop() { listener.cancel() }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self, let data, !isComplete, error == nil else {
                connection.cancel()
                return
            }
            let read = String(decoding: data, as: UTF8.self)
            lock.withLock { self.text += read }
            unread += read
            while let end = unread.range(of: "\r\n") {
                let line = String(unread[..<end.lowerBound])
                unread.removeSubrange(..<end.upperBound)
                connection.send(content: Data((answer(line) + "\r\n").utf8), completion: .idempotent)
            }
            receive(on: connection)
        }
    }
}
#endif
