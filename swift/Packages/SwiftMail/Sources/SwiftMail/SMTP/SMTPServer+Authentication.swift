// SMTPServer+Authentication.swift
// Authentication mechanisms (LOGIN/PLAIN, XOAUTH2) for SMTPServer.

import Foundation

extension SMTPServer {
    /**
     Authenticate with the SMTP server

     This method authenticates with the SMTP server using the provided credentials.
     It uses one mechanism the server offers, LOGIN before PLAIN, so the password is
     sent once per call.

     - Parameters:
       - username: The username for authentication
       - password: The password or access token for authentication
     - Throws:
       - `SMTPError.authenticationFailed` if the server rejects the credentials with a 5xx reply
       - `SMTPError.connectionFailed` if not connected, or with "try again later" after a 4xx reply
       - `SMTPError.commandFailed` if the server offers neither LOGIN nor PLAIN
       - `SMTPError.tlsRequired` if attempting to authenticate without TLS
     - Note: Logs authentication attempts at info level (without credentials)
     */
    public func login(username: String, password: String) async throws {
        let permit = try await operationGate.acquire()
        defer { operationGate.release(permit) }
        try await login(username: username, password: password, holding: permit)
    }

    private func login(
        username: String,
        password: String,
        holding permit: SMTPOperationGate.Permit
    ) async throws {

        // A second mechanism after a refusal would post the same password again, and a server may
        // count each post toward locking the account.
        let result: AuthResult
        if capabilities.contains("AUTH LOGIN") {
            result = try await executeCommand(LoginAuthCommand(username: username, password: password), holding: permit)
        } else if capabilities.contains("AUTH PLAIN") {
            result = try await executeCommand(PlainAuthCommand(username: username, password: password), holding: permit)
        } else {
            throw SMTPError.commandFailed("The server offers neither AUTH LOGIN nor AUTH PLAIN")
        }
        if result.success {
            return
        }
        throw Self.authenticationError(for: result)
    }

    /// A 4xx reply is a temporary refusal (RFC 5321 section 4.2.1), such as 454, and says nothing
    /// about the password; only a 5xx reply rejects the credentials.
    static func authenticationError(for refusal: AuthResult) -> SMTPError {
        guard let code = refusal.code else {
            return .authenticationFailed(refusal.errorMessage ?? "Authentication failed")
        }
        let reply = "\(code) \(refusal.errorMessage ?? "")"
        if (400..<500).contains(code) {
            return .connectionFailed("authentication unavailable, try again later: \(reply)")
        }
        return .authenticationFailed(reply)
    }

    /**
     Authenticate with the SMTP server using XOAUTH2

     This method authenticates using the XOAUTH2 mechanism, which is required
     by Gmail and other providers when using OAuth2 access tokens for SMTP.

     - Parameters:
       - email: The email address of the account
       - accessToken: A valid OAuth2 access token
     - Throws:
       - `SMTPError.authenticationFailed` if the server does not support XOAUTH2
         or if the token is rejected
       - `SMTPError.connectionFailed` if not connected
     */
    public func authenticateXOAUTH2(email: String, accessToken: String) async throws {
        let permit = try await operationGate.acquire()
        defer { operationGate.release(permit) }

        guard capabilities.contains("AUTH XOAUTH2") else {
            throw SMTPError.authenticationFailed("Server does not support XOAUTH2 authentication")
        }

        let command = XOAuth2AuthCommand(email: email, accessToken: accessToken)
        let result = try await executeCommand(command, holding: permit)

        guard result.success else {
            throw SMTPError.authenticationFailed(result.errorMessage ?? "XOAUTH2 authentication failed")
        }
    }
}
