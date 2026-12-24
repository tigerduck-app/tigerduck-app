import Foundation
@preconcurrency import NIOIMAP
import NIOIMAPCore

/// A command found its connection logged out, logged in again with the stored credentials, and that
/// login failed. The password was sent, which the command's own errors do not tell.
public struct IMAPReauthenticationError: Error {
    public let underlying: any Error

    public init(underlying: any Error) {
        self.underlying = underlying
    }
}

// MARK: - Command Helpers & Path Resolution

extension IMAPServer {
    /**
     Execute an IMAP command
     - Parameter command: The command to execute
     - Returns: The result of executing the command
     - Throws: An error if the command execution fails
     */
    func executeCommand<CommandType: IMAPCommand>(
        _ command: CommandType
    ) async throws -> CommandType.ResultType {
        try await ensurePrimaryConnectionAuthenticated()

        return try await primaryConnection.executeCommand(command)
    }

    /// Refreshes session-scoped state before a capability-dependent command decision.
    func ensurePrimaryConnectionAuthenticated() async throws {
        if let authentication, !primaryConnection.isAuthenticated {
            logger.info("Primary connection not authenticated; re-authenticating before command")
            if !primaryConnection.isConnected { try await primaryConnection.connect() }
            do {
                try await authentication.authenticate(on: primaryConnection)
            } catch let error as CancellationError {
                throw error
            } catch {
                throw IMAPReauthenticationError(underlying: error)
            }
            namespaces = primaryConnection.namespacesSnapshot
        }
    }

    func resolveMailboxPath(_ mailbox: String) -> String {
        guard let namespaces else {
            return mailbox
        }
        return namespaces.resolveMailboxPath(mailbox)
    }

    func normalizedMailboxName(_ mailbox: String) -> String {
        guard let namespaces else {
            return mailbox
        }
        return namespaces.relativeMailboxName(from: mailbox)
    }

    func canonicalizeCRLF(_ value: String) -> String {
        let normalized = value
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        return normalized.replacingOccurrences(of: "\n", with: "\r\n")
    }
}
