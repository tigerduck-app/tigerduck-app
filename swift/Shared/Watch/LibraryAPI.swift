import Foundation

nonisolated enum LibraryAPI {
    static let baseURL = "https://api.lib.ntust.edu.tw/v1"

    static var sessionConfiguration: URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return config
    }

    static func signIn(username: String, password: String) throws -> URLRequest {
        try post("passport/login", LibraryLoginRequest(username: username, password: password))
    }

    static func qrCode(token: String) throws -> URLRequest {
        try post("virtual-code/generate", LibraryQRRequest(token: token))
    }

    private static func post(_ path: String, _ body: some Encodable) throws -> URLRequest {
        var request = URLRequest(url: URL(string: "\(baseURL)/\(path)")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    static func httpFailure(_ response: URLResponse) -> URLError? {
        guard let http = response as? HTTPURLResponse else { return URLError(.badServerResponse) }
        guard !(200..<300).contains(http.statusCode) else { return nil }
        return URLError(.badServerResponse, userInfo: [
            NSLocalizedDescriptionKey: "HTTP \(http.statusCode)",
            "statusCode": http.statusCode,
        ])
    }
}

public struct LibraryLoginRequest: Encodable, Sendable {
    public let username: String
    public let password: String
    public let language: String

    public init(username: String, password: String, language: String = "zh") {
        self.username = username
        self.password = password
        self.language = language
    }
}

public struct LibraryLoginResponse: Decodable, Sendable {
    public let data: LibraryLoginData?
    public let error: LibraryAPIError?
}

public struct LibraryLoginData: Decodable, Sendable {
    public let username: String
    public let token: String
    public let expirationTimeStamp: Int64
}

public struct LibraryQRRequest: Encodable, Sendable {
    public let token: String
    public let language: String

    public init(token: String, language: String = "zh") {
        self.token = token
        self.language = language
    }
}

public struct LibraryQRResponse: Decodable, Sendable {
    public let data: String?
    public let error: LibraryAPIError?
}

public struct LibraryAPIError: Decodable, Sendable {
    public let code: Int
    public let message: String
}
