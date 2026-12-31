import Foundation

nonisolated enum MoodleCourseMembersService {
    static let membersFunction = "core_enrol_get_enrolled_users"
    static let hiddenCode = "nopermissions"

    static let userFields = "id,fullname,idnumber,email,groups,roles,profileimageurl,description,interests,customfields"

    static func members(
        courseId: Int,
        token: String,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> [MoodleMember] {
        try await MoodleWebserviceClient.call(
            membersFunction,
            params: [
                ("courseid", String(courseId)),
                ("options[0][name]", "userfields"),
                ("options[0][value]", userFields),
            ],
            token: token,
            as: [RawMember].self,
            session: session,
            siteURL: siteURL
        ).map { $0.model(siteURL: siteURL) }
    }

    /// A picture the member uploaded is a file of theirs under `pluginfile.php`; Moodle's default
    /// picture is a theme image, such as `/theme/image.php/moove/core/1/u/f1`.
    static func isOwnPicture(_ url: URL, siteURL: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.host?.lowercased() == siteURL.host?.lowercased() else {
            return false
        }
        let path = url.path
        return (path.hasPrefix("/pluginfile.php/") || path.hasPrefix("/webservice/pluginfile.php/"))
            && path.contains("/user/icon/")
    }

    /// The 512 px size of a member's own picture: Moodle names it `f3` where `profileimageurl`
    /// names the 100 px `f1`, and sends `f1` for a picture uploaded before Moodle kept `f3`.
    static func largePicture(_ url: URL) -> URL? {
        let name = url.lastPathComponent
        guard ["f1", "f1.jpg"].contains(name),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        components.percentEncodedPath = String(components.percentEncodedPath.dropLast(name.count)) + "f3" + name.dropFirst(2)
        return components.url
    }

    /// The picture of any student, which Moodle sends without a sign-in.
    static func publicPicture(of userId: Int, siteURL: URL = AppConstants.moodleBaseURL) -> URL {
        siteURL.appending(path: "user/pix.php/\(userId)/f1.jpg")
    }

    static func isPublicPicture(_ url: URL, siteURL: URL = AppConstants.moodleBaseURL) -> Bool {
        MoodleFileTransfer.isSiteOrigin(url, siteURL: siteURL) && url.path.hasPrefix("/user/pix.php/")
    }

    /// Asked for without the student's token. Only a redirect to a student's picture is followed;
    /// any other throws `NoOwnPicture`.
    static func publicPicture(
        _ url: URL, for signIn: SignIn, session: URLSession = MoodleWebserviceClient.session, siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> Data {
        guard isPublicPicture(url, siteURL: siteURL) else {
            throw MoodleWebserviceError.malformedResponse(detail: "not a student's picture")
        }
        func answer(_ url: URL) async throws -> (data: Data, source: URL?) {
            try await image(URLRequest(url: url), for: signIn, session: session, siteURL: siteURL, onlyOwn: true)
        }
        guard url.lastPathComponent == "f3.jpg" else { return try await answer(url).data }
        // Moodle's public address knows only the two small sizes and sends the smallest for any
        // other name. The large one is beside the picture the address leads to.
        let small = try await answer(url.deletingLastPathComponent().appending(path: "f1.jpg"))
        guard let large = small.source.flatMap(largePicture), isOwnPicture(large, siteURL: siteURL) else { return small.data }
        return try await answer(large).data
    }

    struct NoOwnPicture: Error {}

    /// Moodle answers the picture address of a student who uploaded none with the theme's default,
    /// which it lets be kept for 14 days, and an uploaded picture for a year.
    private static func isThemeDefault(_ response: HTTPURLResponse) -> Bool {
        response.value(forHTTPHeaderField: "Cache-Control")?.contains("max-age=1209600") == true
    }

    static func picture(
        _ url: URL,
        accessKey: String?,
        token: String,
        for signIn: SignIn,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> Data {
        guard isOwnPicture(url, siteURL: siteURL),
              let download = MoodleFileTransfer.downloadRequest(for: url, accessKey: accessKey, token: token, siteURL: siteURL) else {
            throw MoodleWebserviceError.malformedResponse(detail: "not a member's picture")
        }
        return try await image(download, for: signIn, session: session, siteURL: siteURL).data
    }

    private static func image(
        _ request: URLRequest, for signIn: SignIn, session: URLSession, siteURL: URL, onlyOwn: Bool = false
    ) async throws -> (data: Data, source: URL?) {
        guard signIn.isCurrent else { throw CancellationError() }
        var mayFollow: (@Sendable (URL) -> Bool)?
        if onlyOwn { mayFollow = { isOwnPicture($0, siteURL: siteURL) } }
        let redirects = MoodleFileRedirects(
            request: request, siteURL: siteURL, staysOnFiles: false, mayFollow: mayFollow, isCurrent: { signIn.isCurrent }
        )
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request, delegate: redirects)
        } catch let urlError as URLError {
            throw MoodleWebserviceError.network(urlError)
        }
        if onlyOwn, let status = (response as? HTTPURLResponse)?.statusCode, (300..<400).contains(status) { throw NoOwnPicture() }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.mimeType?.hasPrefix("image/") == true else {
            throw MoodleWebserviceError.malformedResponse(detail: "not a picture")
        }
        guard !isThemeDefault(http) else { throw NoOwnPicture() }
        return (data, http.url)
    }
}

private nonisolated struct RawMember: Decodable, Sendable {
    let id: Int
    let fullname: String
    let idnumber: String?
    let email: String?
    let groups: [RawGroup]?
    let roles: [RawRole]?
    let profileimageurl: String?
    let description: String?
    let interests: String?
    let customfields: [RawField]?

    func model(siteURL: URL) -> MoodleMember {
        let picture = profileimageurl.flatMap(URL.init(string:))
        return MoodleMember(
            id: id,
            fullName: fullname,
            idNumber: Self.nonEmpty(idnumber),
            email: Self.nonEmpty(email),
            groups: (groups ?? []).compactMap { Self.nonEmpty(MoodleHTMLText.plainText(fromHTML: $0.name)) },
            roles: (roles ?? []).map { MoodleMember.Role(shortName: $0.shortname, name: $0.name, sortOrder: $0.sortorder) },
            pictureURL: picture.flatMap { MoodleCourseMembersService.isOwnPicture($0, siteURL: siteURL) ? $0 : nil },
            description: description.map(MoodleHTMLText.plainText(fromHTML:)) ?? "",
            interests: (interests ?? "").split(separator: ",").compactMap { Self.nonEmpty(String($0)) },
            fields: (customfields ?? []).compactMap(\.model)
        )
    }

    static func nonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

private nonisolated struct RawGroup: Decodable, Sendable {
    let name: String
}

private nonisolated struct RawRole: Decodable, Sendable {
    let shortname: String
    let name: String
    let sortorder: Int
}

private nonisolated struct RawField: Decodable, Sendable {
    let type: String
    let name: String
    let value: String?

    var model: MoodleMember.Field? {
        guard !["checkbox", "datetime"].contains(type),
              let label = RawMember.nonEmpty(MoodleHTMLText.plainText(fromHTML: name)),
              let text = RawMember.nonEmpty(value.map(MoodleHTMLText.plainText(fromHTML:))) else { return nil }
        return MoodleMember.Field(name: label, value: text)
    }
}
