import CoreGraphics
import Foundation

nonisolated enum MoodleFileRequests {
    static func download(
        _ file: MoodleFile,
        for signIn: SignIn,
        tokens: MoodleWebserviceClient.TokenSource? = nil,
        siteInfo: MoodleSiteInfoService = .shared,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        try await MoodleWebserviceClient.withRenewingToken((tokens ?? .keychain(for: signIn)).bound(to: signIn)) { token in
            let key = try await siteInfo.privateAccessKey(token: token, for: signIn)
            guard let source = URL(string: file.url),
                  let request = MoodleFileTransfer.downloadRequest(for: source, accessKey: key, token: token, siteURL: siteURL) else {
                throw MoodleWebserviceError.malformedResponse(detail: "file URL")
            }
            return try await MoodleFileTransfer.fetch(
                request, mimeType: file.mimeType, expectedSize: file.size, for: signIn, session: session, siteURL: siteURL,
                progress: progress
            )
        }
    }

    static func picture(
        _ url: URL,
        for signIn: SignIn,
        tokens: MoodleWebserviceClient.TokenSource? = nil,
        siteInfo: MoodleSiteInfoService = .shared,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> Data {
        if MoodleCourseMembersService.isPublicPicture(url, siteURL: siteURL) {
            return try await MoodleCourseMembersService.publicPicture(url, for: signIn, session: session, siteURL: siteURL)
        }
        return try await MoodleWebserviceClient.withRenewingToken((tokens ?? .keychain(for: signIn)).bound(to: signIn)) { token in
            let key = try await siteInfo.privateAccessKey(token: token, for: signIn)
            return try await MoodleCourseMembersService.picture(
                url, accessKey: key, token: token, for: signIn, session: session, siteURL: siteURL
            )
        }
    }

    static func inlineImage(
        _ url: URL,
        maxPixelSize: Int,
        for signIn: SignIn,
        tokens: MoodleWebserviceClient.TokenSource? = nil,
        accessKey: (@Sendable (String) async throws -> String?)? = nil,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> CGImage {
        guard MoodleFileTransfer.isFileSource(url, siteURL: siteURL), !MoodleFileTransfer.carriesCredential(url) else {
            throw MoodleWebserviceError.malformedResponse(detail: "image URL")
        }
        let tokens = tokens ?? .keychain(for: signIn)
        let accessKey = accessKey ?? { try await MoodleSiteInfoService.shared.privateAccessKey(token: $0, for: signIn) }
        return try await MoodleWebserviceClient.withRenewingToken(tokens.bound(to: signIn)) { token in
            guard signIn.isCurrent, !Task.isCancelled else { throw CancellationError() }
            let key = try await accessKey(token)
            guard signIn.isCurrent, !Task.isCancelled else { throw CancellationError() }
            return try await MoodleFileTransfer.inlineImage(
                from: url, maxPixelSize: maxPixelSize, accessKey: key, token: token, isCurrent: { signIn.isCurrent },
                session: session, siteURL: siteURL
            )
        }
    }
}
