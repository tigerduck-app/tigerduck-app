import CryptoKit
import Foundation
import SwiftSoup

nonisolated enum MoodleCourseContentsService {
    static let contentsFunction = "core_course_get_contents"

    static func contents(
        courseId: Int,
        token: String,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> MoodleCourseContents {
        let sections = try await MoodleWebserviceClient.call(
            contentsFunction,
            params: [("courseid", String(courseId))],
            token: token,
            as: [RawSection].self,
            session: session,
            siteURL: siteURL
        )
        return MoodleCourseContents(
            scrubbed: MoodleCourseMaterials(sections: sections.compactMap(\.model), sectionNames: sections.map(\.sectionName))
        )
    }

    static let viewCalls: [String: (function: String, parameter: String)] = [
        "resource": ("mod_resource_view_resource", "resourceid"),
        "folder": ("mod_folder_view_folder", "folderid"),
        "url": ("mod_url_view_url", "urlid"),
    ]

    static func markViewed(
        _ material: MoodleMaterial,
        token: String,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws {
        guard let call = viewCalls[material.module] else { return }
        _ = try await MoodleWebserviceClient.call(
            call.function,
            params: [(call.parameter, String(material.instance))],
            token: token,
            as: RawViewStatus.self,
            session: session,
            siteURL: siteURL
        )
    }
}

/// A contents answer the scrub has been over. `checked` gives the list to show and store.
nonisolated struct MoodleCourseContents: Sendable {
    fileprivate let scrubbed: MoodleCourseMaterials

    func checked(against credentials: [String]) -> MoodleCourseMaterials {
        scrubbed.without(credentials: credentials)
    }
}

nonisolated extension MoodlePageText {
    /// `html` scrubbed, or nil when it shows neither text nor media. `place` is the section's raw
    /// number and name; a copy outside `place` or not `reportable` gets no report version.
    static func decoded(html raw: String, in place: MoodleSectionPlace?, visible: Bool, reportable: Bool) -> MoodlePageText? {
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let html = MoodleCredentialScrub.strippedHTML(raw),
              let body = try? SwiftSoup.parseBodyFragment(html).body() else { return nil }
        let text = MoodleHTMLText.plainText(fromHTML: html)
        let elements = (try? body.select("img[src], video, audio, iframe, object, embed").array()) ?? []
        let media = elements.compactMap(media(of:)).reduce(into: [MoodlePageMedia]()) { kinds, kind in
            if !kinds.contains(kind) { kinds.append(kind) }
        }
        guard !text.isEmpty || !media.isEmpty else { return nil }
        let rich = (try? body.select("a[href], img, iframe, video, audio, object, embed, table").isEmpty()) == false
        let version = place.flatMap { place in
            reportable && visible ? reportVersion(of: raw, in: place, visible: visible) : nil
        }
        return MoodlePageText(html: html, text: text, hasRichContent: rich, media: media, reportVersion: version)
    }

    private static let videoHosts = ["youtube.com", "youtube-nocookie.com", "youtu.be", "vimeo.com"]

    private static func media(of element: Element) -> MoodlePageMedia? {
        switch element.tagName().lowercased() {
        case "img": return .image
        case "video": return .video
        case "audio": return .audio
        case "iframe", "object", "embed":
            let source = (try? element.attr(element.tagName().lowercased() == "object" ? "data" : "src")) ?? ""
            let host = URL(string: source.trimmingCharacters(in: .whitespacesAndNewlines))?.host.map(TLSPinMatcher.hostName)
            let video = host.map { host in videoHosts.contains { host == $0 || host.hasSuffix("." + $0) } } ?? false
            return video ? .video : .website
        default: return nil
        }
    }

    /// The lowercase hex SHA-256 of the section number, the section name, the visible flag and the
    /// HTML, joined by U+001F after `MoodleCredentialScrub.strippedText`, which the backend computes
    /// alike (`MoodlePageTextVersions.json`).
    static func reportVersion(of html: String, in place: MoodleSectionPlace, visible: Bool) -> String {
        let fields = [
            String(place.number),
            MoodleCredentialScrub.strippedText(place.name),
            visible ? "1" : "0",
            MoodleCredentialScrub.strippedText(html).replacingOccurrences(of: "\r\n", with: "\n"),
        ]
        return Data(SHA256.hash(data: Data(fields.joined(separator: "\u{1F}").utf8))).hexEncodedString()
    }
}

private nonisolated extension MoodleCourseMaterials {
    /// The scrub removes the credential forms it knows; this compares the values themselves, in any
    /// case, as written and percent-decoded, in the HTML, its decoded attributes and its text. A
    /// label, summary, link or file address that still holds one is left out, and a name loses it.
    func without(credentials: [String]) -> MoodleCourseMaterials {
        let credentials = credentials.filter { !$0.isEmpty }
        guard !credentials.isEmpty else { return self }
        let holds = { (value: String) in
            MoodleCredentialScrub.decodedForms(value).contains { form in
                credentials.contains { form.range(of: $0, options: .caseInsensitive) != nil }
            }
        }
        let masked = { (name: String) in
            let shown = holds(name) ? MoodleCredentialScrub.decodedForms(name).last ?? name : name
            var result = shown
            while let credential = credentials.first(where: { result.range(of: $0, options: .caseInsensitive) != nil }) {
                result = result.replacingOccurrences(of: credential, with: "", options: .caseInsensitive)
            }
            return result
        }
        let safe = { (text: MoodlePageText?) in
            text.flatMap { text in
                ([text.html, text.text] + MoodlePageText.attributeValues(ofHTML: text.html)).contains(where: holds) ? nil : text
            }
        }
        let safeFile = { (file: MoodleFile) -> MoodleFile? in
            holds(file.url) ? nil : file.renamed(masked(file.name), path: file.path.map(masked))
        }
        let kept: [MoodleMaterialSection] = sections.compactMap { section in
            let materials: [MoodleMaterial] = section.materials.compactMap { material in
                let content: MoodleMaterial.Content
                switch material.content {
                case .text(let text):
                    return safe(text) == nil || holds(material.name) ? nil : material
                case .link(let url):
                    guard !holds(url.absoluteString) else { return nil }
                    content = material.content
                case .file(let file):
                    guard let file = safeFile(file) else { return nil }
                    content = .file(file)
                case .folder(let files):
                    let files = files.compactMap(safeFile)
                    guard !files.isEmpty else { return nil }
                    content = .folder(files)
                }
                return MoodleMaterial(
                    id: material.id, instance: material.instance, module: material.module,
                    name: masked(material.name), content: content
                )
            }
            let summary = safe(section.summary)
            guard !materials.isEmpty || summary != nil else { return nil }
            return MoodleMaterialSection(
                id: section.id, name: masked(section.name), materials: materials, number: section.number, summary: summary
            )
        }
        return MoodleCourseMaterials(
            sections: kept,
            sectionNames: sectionNames?.map { MoodleSectionName(id: $0.id, number: $0.number, name: masked($0.name)) }
        )
    }
}

nonisolated extension MoodlePageText {
    /// Every attribute value of `html` with its entities decoded, which the raw HTML hides.
    static func attributeValues(ofHTML html: String) -> [String] {
        guard let elements = try? SwiftSoup.parseBodyFragment(html).body()?.getAllElements() else { return [] }
        return elements.array().flatMap { element in (element.getAttributes()?.asList() ?? []).map { $0.getValue() } }
    }
}

private nonisolated extension MoodleFile {
    /// The credential forms the scrub knows removed from the name, the path and the address.
    var scrubbed: MoodleFile {
        var file = self
        file.url = URL(string: url).map { MoodleCredentialScrub.stripped($0).absoluteString }
            ?? MoodleCredentialScrub.strippedText(url)
        return file.renamed(
            MoodleCredentialScrub.strippedTextKeepingOtherSites(name),
            path: path.map { MoodleCredentialScrub.strippedTextKeepingOtherSites($0) }
        )
    }

    /// Keeps the digest of the name and path Moodle sent, so files whose names become equal keep
    /// downloads of their own.
    func renamed(_ name: String, path: String?) -> MoodleFile {
        guard name != self.name || path != self.path else { return self }
        var file = self
        file.digest = downloadDigest
        file.name = name
        file.path = path
        return file
    }
}

nonisolated extension MoodleSectionName {
    /// A section name as Moodle sent it, entities decoded, whitespace collapsed and credentials removed.
    static func shown(_ raw: String) -> String {
        MoodleCredentialScrub.strippedTextKeepingOtherSites(MoodleHTMLText.plainText(fromHTML: raw))
    }
}

nonisolated struct MoodleSectionPlace: Sendable {
    let number: Int
    let name: String
}

private nonisolated struct RawSection: Decodable, Sendable {
    let id: Int
    let name: String?
    let section: Int?
    let summary: String?
    let visible: Int?
    let uservisible: Bool?
    let availabilityinfo: String?
    let modules: [RawModule]?

    var sectionName: MoodleSectionName {
        MoodleSectionName(id: id, number: section, name: MoodleSectionName.shown(name ?? ""))
    }

    var model: MoodleMaterialSection? {
        guard uservisible != false else { return nil }
        let place = section.map { MoodleSectionPlace(number: $0, name: name ?? "") }
        let reportable = isReportable(visible: visible, uservisible: uservisible, availability: availabilityinfo)
        let materials = (modules ?? []).compactMap { $0.model(in: place, sectionReportable: reportable) }
        let summary = MoodlePageText.decoded(
            html: summary ?? "", in: place, visible: visible != 0, reportable: reportable
        )
        guard !materials.isEmpty || summary != nil else { return nil }
        return MoodleMaterialSection(
            id: id,
            name: MoodleSectionName.shown(name ?? ""),
            materials: materials,
            number: section,
            summary: summary
        )
    }
}

private nonisolated struct RawModule: Decodable, Sendable {
    let id: Int
    let name: String?
    let instance: Int?
    let modname: String
    let description: String?
    let visible: Int?
    let uservisible: Bool?
    let availabilityinfo: String?
    let contents: [RawContent]?

    func model(in place: MoodleSectionPlace?, sectionReportable: Bool) -> MoodleMaterial? {
        guard uservisible != false, let instance else { return nil }
        let files = (contents ?? []).filter { $0.type == "file" }.compactMap(\.file.model?.scrubbed)
        let content: MoodleMaterial.Content
        switch modname {
        case "resource":
            guard let file = files.first else { return nil }
            content = .file(file)
        case "folder":
            guard !files.isEmpty else { return nil }
            content = .folder(files)
        case "url":
            guard let link = contents?.first(where: { $0.type == "url" })?.file.fileurl.flatMap(URL.init(string:)),
                  ["http", "https"].contains(link.scheme?.lowercased() ?? "") else { return nil }
            content = .link(MoodleCredentialScrub.stripped(link))
        case "label":
            let reportable = sectionReportable
                && isReportable(visible: visible, uservisible: uservisible, availability: availabilityinfo)
            guard let text = MoodlePageText.decoded(
                html: description ?? "", in: place, visible: visible != 0, reportable: reportable
            ) else { return nil }
            content = .text(text)
        default:
            return nil
        }
        let title = MoodleCredentialScrub.strippedTextKeepingOtherSites(MoodleHTMLText.plainText(fromHTML: name ?? ""))
        return MoodleMaterial(id: id, instance: instance, module: modname, name: title, content: content)
    }
}

/// What the backend stores too: visible, visible to this user and without access restrictions.
private nonisolated func isReportable(visible: Int?, uservisible: Bool?, availability: String?) -> Bool {
    visible == 1 && uservisible == true
        && (availability ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}

private nonisolated struct RawViewStatus: Decodable, Sendable {
    let status: Bool
}

private nonisolated struct RawContent: Decodable, Sendable {
    let type: String
    let file: MoodleRawFile

    init(from decoder: any Decoder) throws {
        type = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .type)
        file = try MoodleRawFile(from: decoder)
    }

    private enum CodingKeys: String, CodingKey {
        case type
    }
}
