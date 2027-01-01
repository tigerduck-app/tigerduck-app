import Foundation

enum LibraryRequests {
    static let session = SchoolSessions.pinned(LibraryAPI.sessionConfiguration)

    private static func validateHTTP(_ response: URLResponse) throws {
        if let failure = LibraryAPI.httpFailure(response) { throw LibraryServiceError.networkError(failure) }
    }

    static func requestToken(username: String, password: String, session: URLSession) async throws -> LibraryLoginData {
        do {
            #if DEBUG
            try await ServerFailureSimulator.shared.check(.library)
            #endif
            let request = try LibraryAPI.signIn(username: username, password: password)

            let (data, urlResponse) = try await session.data(for: request, delegate: CredentialPostDelegate())
            return try loginAnswer(urlResponse, data: data)
        } catch {
            AppLogger.captureError(error, context: ["service": "libraryLogin"])
            throw error
        }
    }

    static func loginAnswer(_ response: URLResponse, data: Data) throws -> LibraryLoginData {
        if let status = (response as? HTTPURLResponse)?.statusCode, (400..<500).contains(status),
           !keepsRequestsOut(status: status, data: data) {
            throw LibraryServiceError.loginFailed("HTTP \(status)")
        }
        try validateHTTP(response)
        let decoded = try JSONDecoder().decode(LibraryLoginResponse.self, from: data)
        if let apiError = decoded.error, apiError.code != 0 {
            throw LibraryServiceError.loginFailed(apiError.message)
        }
        guard let loginData = decoded.data else {
            throw LibraryServiceError.loginFailed("missing data")
        }
        return loginData
    }

    /// A firewall's 403 has no body of the library's own.
    private static func keepsRequestsOut(status: Int, data: Data) -> Bool {
        status == 429 || (status == 403 && (try? JSONDecoder().decode(LibraryLoginResponse.self, from: data))?.error == nil)
    }

    static func requestQRCode(token: String, session: URLSession) async throws -> String {
        #if DEBUG
        try await ServerFailureSimulator.shared.check(.library)
        #endif
        let request = try LibraryAPI.qrCode(token: token)

        let (data, urlResponse) = try await session.data(for: request, delegate: CredentialPostDelegate())
        try validateHTTP(urlResponse)
        let response = try JSONDecoder().decode(LibraryQRResponse.self, from: data)

        if let apiError = response.error, apiError.code != 0 {
            throw LibraryServiceError.qrGenerationFailed(apiError.message)
        }
        guard let qrData = response.data else { throw LibraryServiceError.qrGenerationFailed("missing data") }
        return qrData
    }
}
