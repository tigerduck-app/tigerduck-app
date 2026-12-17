import CryptoKit
import Defaults
import Foundation
import os

/// Sends the backend each evaluation page this app could not read, and each form the rules do not
/// fully list, for their rules to be fixed (`POST /v4/course-evaluations/reports`,
/// https://github.com/tigerduck-app/tigerduck-backend/blob/main/docs/api-v4.md). Only a page fetched
/// before anything is filled in goes, without the school session's values, the student id or the
/// student's name; a page without the name where the school shows it is not sent. A page is sent once
/// it is answered, and again on a later visit after a failure or a 401.
enum CourseEvaluationReports {
    nonisolated enum Kind: String, Encodable, Sendable {
        case list
        case form
        case unknownForm = "unknown_form"
    }

    nonisolated struct Report: Encodable, Equatable, Sendable {
        let kind: Kind
        let term: String
        let problems: [String]
        let page: String
        let rulesEtag: String?
        let platform: String
        let appVersion: String

        private enum CodingKeys: String, CodingKey {
            case kind, term, problems, page, platform
            case rulesEtag = "rules_etag"
            case appVersion = "app_version"
        }
    }

    /// The backend's limits: 64 problems of 300 characters, a page of 200,000.
    private static let maxProblems = 64
    private static let maxProblemLength = 300
    private static let maxPageLength = 200_000
    private static let pagesRemembered = 200
    /// The student ids the backend answered with a 429, whose reports wait for the next launch.
    private static var refused: Set<String> = []
    private static let ledger = SendLedger()

    static func send(
        _ kind: Kind, term: CourseEvaluationTerm, problems: [String], page: String, studentId: String,
        rulesEtag: String?, for signIn: SignIn, client: BackendClient = BackendClient(auth: .account)
    ) {
        guard signIn.isCurrent, !refused.contains(studentId), let name = studentName(in: page) else { return }
        let original = page
        let page = redacted(page, studentId: studentId, name: name)
        let digest = Data(SHA256.hash(data: Data(page.utf8))).hexEncodedString()
        guard page.unicodeScalars.count <= maxPageLength, !Defaults[.courseEvaluationReportedPages].contains(digest) else { return }
        let report = Report(
            kind: kind, term: term.rawValue,
            problems: lines(problems.map { redacted($0, studentId: studentId, name: name, from: original) }), page: page,
            rulesEtag: rulesEtag, platform: PushDeviceClass.platform(for: PushDeviceClass.resolvedForBuild),
            appVersion: AppVersion.bundleShortVersion ?? "0"
        )
        Task {
            do {
                let outcome = try await ledger.send("course-evaluation-report:\(digest)", fingerprint: digest, resend: .never, for: signIn) {
                    _ = try await client.send(BackendRequest("POST", "course-evaluations", "reports").json(report).sent(for: signIn))
                }
                if outcome == .sent {
                    Defaults[.courseEvaluationReportedPages] = remembering(digest, in: Defaults[.courseEvaluationReportedPages])
                }
            } catch PushAPIError.httpStatus(429, _, _) {
                refused.insert(studentId)
            } catch {
                AppLogger.network.info("course evaluation report failed: \(error, privacy: .private)")
                if CrashReportUploads.dropsAfter(error) {
                    Defaults[.courseEvaluationReportedPages] = remembering(digest, in: Defaults[.courseEvaluationReportedPages])
                }
            }
        }
    }

    /// The name the school's menu shows the student by, the only place its pages hold it.
    nonisolated static func studentName(in page: String) -> String? {
        let names = page.matches(of: #/<a href="#" class="nav-link">\s*([^<]*?)\s*</a>/#).map { String($0.output.1) }
        guard names.count == 1, let name = names.first, !name.isEmpty else { return nil }
        return name
    }

    /// The page with only the values of choices and of the hidden fields answers are posted with, and
    /// only the inline scripts the rules list, without what text boxes hold, the student id, the
    /// student's name in any spelling, and the session's anti-forgery tokens and `rn` values wherever
    /// `source` repeats them, so the same page reads the same on every visit.
    nonisolated static func redacted(_ page: String, studentId: String, name: String, from source: String? = nil) -> String {
        let session = sessionValues(in: source ?? page)
        // Scripts go first: one may hold a text box's markup in a string.
        var page = page.replacing(#/(<script\b(?:[^>"']|"[^"]*"|'[^']*')*>)(.*?)(?:</script\s*>|$)/#.ignoresCase().dotMatchesNewlines()) { script in
            let body = String(script.output.2)
            let known = CourseEvaluationRules.builtIn.form.inlineScripts.contains(Markup.collapsed(body))
            return opening(String(script.output.1), keeping: "src") + (known ? body : "") + "</script>"
        }
        page = page.replacing(#/<input\b(?:[^>"']|"[^"]*"|'[^']*')*>/#.ignoresCase()) { tag -> String in
            let text = String(tag.output)
            let attributes = attributes(of: text)
            let type = attributes.first { $0.name == "type" }?.value.lowercased() ?? ""
            let name = attributes.first { $0.name == "name" }?.value ?? ""
            if type == "radio" || type == "checkbox" || (type == "hidden" && isAnswerField(name)) { return text }
            let others = attributes.map(\.name).filter { !["type", "name", "value"].contains($0) }
            return (["<input", #"type="\#(type)""#, #"name="\#(name)""#] + others + [#"value="">"#]).joined(separator: " ")
        }
        page = page.replacing(#/(<textarea\b(?:[^>"']|"[^"]*"|'[^']*')*>).*?(?:</textarea\s*>|$)/#.ignoresCase().dotMatchesNewlines()) {
            opening(String($0.output.1), keeping: "name") + "</textarea>"
        }
        page = page.replacing(#/([?&](?:amp;)?rn=)[^&"'\s<>]*/#.ignoresCase()) { String($0.output.1) }
        for value in session { page = page.replacingOccurrences(of: value, with: "") }
        if !studentId.isEmpty { page = page.replacingOccurrences(of: studentId, with: "STUDENT_ID", options: .caseInsensitive) }
        for spelling in spellings(of: name) { page = page.replacingOccurrences(of: spelling, with: "STUDENT_NAME") }
        return page.replacingOccurrences(of: "\u{0}", with: "")
    }

    /// The anti-forgery tokens and `rn` values a page holds, long enough not to match its other text.
    private nonisolated static func sessionValues(in page: String) -> Set<String> {
        let tokens = page.matches(of: #/<input\b(?:[^>"']|"[^"]*"|'[^']*')*>/#.ignoresCase()).compactMap { tag -> String? in
            let attributes = attributes(of: String(tag.output))
            guard attributes.contains(where: { $0.name == "name" && $0.value == "__RequestVerificationToken" }) else { return nil }
            return attributes.first { $0.name == "value" }?.value
        }
        let rn = page.matches(of: #/[?&](?:amp;)?rn=([^&"'\s<>]+)/#.ignoresCase()).map { String($0.output.1) }
        return Set(tokens + rn).filter { $0.count >= 8 }
    }

    /// The name as written, unescaped, and as decimal and hexadecimal character references.
    private nonisolated static func spellings(of name: String) -> [String] {
        let plain = Markup.text(name)
        let decimal = plain.unicodeScalars.map { "&#\($0.value);" }.joined()
        let hex = plain.unicodeScalars.map { "&#x\(String($0.value, radix: 16));" }.joined()
        return [decimal, hex, hex.uppercased().replacingOccurrences(of: "&#X", with: "&#x"), name, plain].filter { !$0.isEmpty }
    }

    /// An opening tag with its attributes' names only, but for the value of `kept`; a kept `src` loses
    /// its query.
    private nonisolated static func opening(_ tag: String, keeping kept: String) -> String {
        let element = tag.dropFirst().prefix { $0.isLetter }.lowercased()
        let parts = attributes(of: tag).map { attribute in
            guard attribute.name == kept else { return attribute.name }
            let value = kept == "src" ? String(attribute.value.prefix { $0 != "?" && $0 != "#" }) : attribute.value
            return #"\#(attribute.name)="\#(value)""#
        }
        return "<" + ([element] + parts).joined(separator: " ") + ">"
    }

    /// A tag's attributes in order, names lowercased, as a browser reads them.
    private nonisolated static func attributes(of tag: String) -> [(name: String, value: String)] {
        tag.dropFirst().drop { !$0.isWhitespace && $0 != ">" && $0 != "/" }.matches(of: #/([^\s=>/"']+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>"']*)))?/#).map { match in
            (String(match.output.1).lowercased(), String(match.output.2 ?? match.output.3 ?? match.output.4 ?? ""))
        }
    }

    private nonisolated static func isAnswerField(_ name: String) -> Bool {
        guard let field = name.wholeMatch(of: #/qs\[\d+\]\.(?:Options\[\d+\]\.)?(\w+)/#)?.output.1 else {
            return ["courseNo", "subKind", "givelessonteach"].contains(name)
        }
        return field == "OIsChecked" || CourseEvaluationRules.builtIn.form.hiddenKeys.contains(String(field))
    }

    nonisolated static func lines(_ problems: [String]) -> [String] {
        problems.prefix(maxProblems).map { CrashReport.line($0, max: maxProblemLength) }
    }

    nonisolated static func remembering(_ digest: String, in pages: [String]) -> [String] {
        Array((pages.filter { $0 != digest } + [digest]).suffix(pagesRemembered))
    }
}
