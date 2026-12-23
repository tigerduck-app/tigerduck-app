import Foundation
import SwiftSoup

nonisolated enum HTMLParser {

    /// SwiftSoup throws on HTML with more than 512 elements open at once, so such HTML is parsed
    /// again without its innermost elements. A table opens elements its source leaves out, which
    /// can take the first retry over that limit too.
    static func parse(_ html: String, by parse: (String) throws -> Document = { try SwiftSoup.parse($0) }) throws -> Document {
        do {
            return try parse(html)
        } catch {
            let depth = AppConstants.maximumHTMLDepth
            if let document = try? parse(HTMLNesting.droppingElements(of: html, nestedPast: depth + 1)) { return document }
            return try parse(HTMLNesting.droppingElements(of: html, nestedPast: depth / 2))
        }
    }

    static func parseFragment(_ html: String) throws -> Document {
        try parse(html) { try SwiftSoup.parseBodyFragment($0) }
    }

    struct FormData {
        let action: String
        let inputs: [(name: String, value: String)]
    }

    static func isSSOLoginPage(html: String, url: URL) -> Bool {
        guard url.host == "ssoam2.ntust.edu.tw" else { return false }
        return looksLikeSSOLoginBody(html)
    }

    /// Use this when an upstream service (e.g. stuinfosys / score
    /// portal) returns 200 with the SSO form rendered inline instead
    /// of redirecting to ssoam2, the URL-gated `isSSOLoginPage`
    /// would miss that case and the HTML parser would fall through
    /// to `.empty`.
    static func looksLikeSSOLoginBody(_ html: String) -> Bool {
        guard html.contains("loginForm") || html.range(of: "username", options: .caseInsensitive) != nil,
              let doc = try? parse(html) else { return false }

        return (try? doc.select("form#loginForm").first()) != nil ||
            ((try? doc.select("input[name=Username]").first()) != nil &&
                (try? doc.select("input[name=Password]").first()) != nil)
    }

    /// Check if a response landed on the NetIQ sign-in form of the other SSO host, ssoam. It
    /// submits through an invisible reCAPTCHA, so only a browser can sign in there.
    static func isNetIQLoginPage(html: String, url: URL) -> Bool {
        guard url.host == "ssoam.ntust.edu.tw", let doc = try? parse(html) else { return false }

        return (try? doc.select("form#IDPLogin").first()) != nil ||
            ((try? doc.select("input[name=Ecom_User_ID]").first()) != nil &&
                (try? doc.select("input[name=Ecom_Password]").first()) != nil)
    }

    static func findFormById(_ html: String, id: String) -> FormData? {
        guard let doc = try? parse(html),
              let forms = try? doc.select("form") else {
            return nil
        }

        for form in forms.array() {
            if (try? form.attr("id")) == id {
                return formData(from: form)
            }
        }

        return nil
    }

    static func findOIDCBridgeForm(_ html: String) -> FormData? {
        guard let doc = try? parse(html),
              let forms = try? doc.select("form") else {
            return nil
        }

        for form in forms.array() {
            guard let data = formData(from: form) else { continue }
            if data.action.lowercased().contains("logout") || data.action.isEmpty { continue }

            let names = Set(data.inputs.map(\.name))
            if names.contains("Username") || names.contains("Password") { continue }

            let isOIDC = (names.contains("code") && names.contains("state") && names.contains("iss")) ||
                         names.contains("id_token") ||
                         names.contains("SAMLResponse") ||
                         names.contains("RelayState") ||
                         names.contains("wresult") ||
                         names.contains("wctx")

            if isOIDC { return data }
        }

        return nil
    }

    /// Whether the school's message on a sign-in page that came back says the password was
    /// wrong. Any other message, such as a captcha, an expired form or a locked account, is not
    /// a wrong password, and asking for the password again would not help.
    static func namesWrongPassword(_ message: String?) -> Bool {
        guard let message else { return false }
        return wrongPasswordMessages.contains { message.localizedCaseInsensitiveContains($0) }
    }

    /// The NTUST SSO's message for a wrong account or password gives the Chinese and the English
    /// wording in one line.
    private static let wrongPasswordMessages = ["帳號或密碼輸入錯誤", "username or password is incorrect"]

    static func loginErrorMessage(in html: String) -> String? {
        guard let doc = try? parse(html) else { return nil }
        for className in loginErrorClassNames {
            for element in (try? doc.getElementsByClass(className).array()) ?? [] {
                if let text = try? element.text(), !text.isEmpty { return text }
            }
        }
        return nil
    }

    private enum TextWalkStep {
        case enter(Node)
        case leaveSeparatingElement
    }

    static func visibleText(of nodes: [Node], skipping skipped: Set<String>, separating separates: (String) -> Bool) -> String {
        var text = ""
        var pending: [TextWalkStep] = nodes.reversed().map(TextWalkStep.enter)
        while let step = pending.popLast() {
            guard case .enter(let node) = step else {
                text += " "
                continue
            }
            if let textNode = node as? TextNode {
                text += textNode.getWholeText()
            } else if let element = node as? Element {
                let tag = element.tagName().lowercased()
                if skipped.contains(tag) { continue }
                if separates(tag) {
                    text += " "
                    pending.append(.leaveSeparatingElement)
                }
                pending += element.getChildNodes().reversed().map(TextWalkStep.enter)
            }
        }
        return text
    }

    /// Replaces each element nested deeper than `AppConstants.maximumHTMLDepth` inside `root` with
    /// its `visibleText`.
    static func flattenPastTheDepthCap(
        _ root: Element, skipping skipped: Set<String>, separating separates: (String) -> Bool
    ) throws {
        var deep: [Element] = []
        var stack = root.children().array().map { (element: $0, depth: 1) }
        while let (element, depth) = stack.popLast() {
            if depth > AppConstants.maximumHTMLDepth {
                deep.append(element)
            } else {
                stack += element.children().array().map { (element: $0, depth: depth + 1) }
            }
        }
        for element in deep {
            let text = visibleText(of: [element], skipping: skipped, separating: separates)
            try element.replaceWith(TextNode(text, element.getBaseUri()))
        }
    }

    private static let loginErrorClassNames = [
        "field-validation-error",
        "validation-summary-errors",
        "alert-danger",
        "text-danger",
    ]

    private static func formData(from form: Element) -> FormData? {
        let action = (try? form.attr("action")) ?? ""
        let inputElements: [Element] = (try? form.select("input").array()) ?? []
        let inputs: [(name: String, value: String)] = inputElements.compactMap { input -> (name: String, value: String)? in
            guard let name = try? input.attr("name"), !name.isEmpty else {
                return nil
            }

            let value = (try? input.attr("value")) ?? ""
            return (name, value)
        }

        return FormData(action: action, inputs: inputs)
    }
}
