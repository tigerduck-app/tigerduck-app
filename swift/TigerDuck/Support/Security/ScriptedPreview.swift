import Foundation

/// Quick Look renders web pages and SVG in the app with scripts on.
nonisolated enum ScriptedPreview {
    static let extensions: Set<String> = [
        "html", "htm", "shtml", "shtm", "xhtml", "xhtm", "xht", "mht", "mhtml", "webarchive", "svg", "svgz",
    ]
    private static let contentTypes: Set<String> = [
        "text/html", "application/xhtml+xml", "multipart/related", "application/x-mimearchive", "application/x-webarchive",
        "image/svg+xml",
    ]

    static func isScripted(extension ext: String, contentType: String?) -> Bool {
        if extensions.contains(ext.lowercased()) { return true }
        let type = contentType?.lowercased().split(separator: ";", maxSplits: 1).first
            .map { $0.trimmingCharacters(in: .whitespaces) }
        return type.map(contentTypes.contains) ?? false
    }
}
