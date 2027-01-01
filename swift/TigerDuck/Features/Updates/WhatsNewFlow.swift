import Foundation

enum WhatsNewStep {
    case page(WhatsNewPage)
    case summary(WhatsNewRepository.ResolvedWhatsNew)

    var id: String {
        switch self {
        case .page(let page): page.id
        case .summary(let summary): "summary:\(summary.version)"
        }
    }
}

struct WhatsNewPresentation: Identifiable, Equatable {
    let version: String
    let language: WhatsNewLanguage
    let steps: [WhatsNewStep]
    var firstStep = 0

    var id: String {
        ([version, "\(language)"] + steps.map(\.id)).joined(separator: "|")
    }

    func advanceTitleKey(at step: Int) -> LocalizedStringResource {
        step == steps.count - 1 ? "whats_new_continue" : "action_next"
    }

    static func == (lhs: WhatsNewPresentation, rhs: WhatsNewPresentation) -> Bool {
        lhs.id == rhs.id
    }
}

enum WhatsNewFlowBuilder {
    static func upgrade(
        from lastSeen: AppVersion?,
        to current: AppVersion,
        version: String,
        language: WhatsNewLanguage,
        releases: [String: [WhatsNewPage]],
        summaries: [WhatsNewRepository.ResolvedWhatsNew],
        isApplicable: (WhatsNewPage) -> Bool
    ) -> WhatsNewPresentation? {
        func isShown(_ release: AppVersion) -> Bool {
            guard release <= current else { return false }
            if let lastSeen { return lastSeen < release }
            return release == current
        }
        let pageGroups = parsed(releases)
            .filter { isShown($0.version) }
            .map { (version: $0.version, withinVersion: 0, steps: $0.pages.filter(isApplicable).map(WhatsNewStep.page)) }
        let summaryGroups = summaries.compactMap { summary -> (version: AppVersion, withinVersion: Int, steps: [WhatsNewStep])? in
            guard let summaryVersion = AppVersion(summary.version), isShown(summaryVersion) else { return nil }
            return (version: summaryVersion, withinVersion: 1, steps: [.summary(summary)])
        }
        let steps = (pageGroups + summaryGroups)
            .sorted { ($0.version, $0.withinVersion) < ($1.version, $1.withinVersion) }
            .flatMap(\.steps)
        guard !steps.isEmpty else { return nil }
        return WhatsNewPresentation(version: version, language: language, steps: steps)
    }

    static func history(
        upTo current: AppVersion,
        language: WhatsNewLanguage,
        summaries: [WhatsNewRepository.ResolvedWhatsNew]
    ) -> WhatsNewPresentation? {
        let reached = summaries
            .compactMap { summary in AppVersion(summary.version).map { (version: $0, summary: summary) } }
            .filter { $0.version <= current }
            .sorted { $0.version < $1.version }
            .map(\.summary)
        guard let newest = reached.last else { return nil }
        return WhatsNewPresentation(
            version: newest.version, language: language, steps: reached.map(WhatsNewStep.summary), firstStep: reached.count - 1
        )
    }

    private struct Release {
        let key: String
        let version: AppVersion
        let pages: [WhatsNewPage]
    }

    private static func parsed(_ releases: [String: [WhatsNewPage]]) -> [Release] {
        releases
            .compactMap { key, pages in
                guard !pages.isEmpty, let version = AppVersion(key) else { return nil }
                return Release(key: key, version: version, pages: pages)
            }
            .sorted { $0.version < $1.version }
    }
}
