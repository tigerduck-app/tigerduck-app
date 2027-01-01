import Foundation

/// A school server answered 429 or 5xx. The page that comes with it may look like any other, a lapsed
/// session's included, so a reader checks the answer before it reads the page.
nonisolated struct SchoolServerError: LocalizedError, Equatable {
    let status: Int

    var errorDescription: String? { String(localized: "error_invalid_server_response") }

    static func check(_ response: URLResponse) throws {
        guard let status = (response as? HTTPURLResponse)?.statusCode, status == 429 || status >= 500 else { return }
        throw SchoolServerError(status: status)
    }
}
