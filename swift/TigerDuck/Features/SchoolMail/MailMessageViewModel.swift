#if os(iOS)
import Foundation
import Observation

struct MailMessageRoute: Hashable {
    var folder: String
    var uid: UInt32
    var uidValidity: UInt32? = nil
}

@MainActor
@Observable
final class MailMessageViewModel: Identifiable {
    enum ViewMode: String, CaseIterable, Identifiable {
        case formatted, plain, source
        var id: String { rawValue }
        var title: String {
            switch self {
            case .formatted: String(localized: "school_mail_view_formatted")
            case .plain: String(localized: "school_mail_view_plain")
            case .source: String(localized: "school_mail_view_source")
            }
        }
    }

    enum LoadState: Equatable {
        case loading, loaded
        case failed(String)
    }

    let route: MailMessageRoute
    private(set) var content = MailMessageContent()
    private(set) var display = MailMessageDisplay()
    var activity = MailMessageActivity()
    private(set) var folderRoles: [MailFolderRole: String]
    @ObservationIgnored let events: MailboxEvents
    @ObservationIgnored let session: MailPageSession
    @ObservationIgnored let stores: MailMessageStores
    @ObservationIgnored private(set) var pageUIDValidity: UInt32?
    @ObservationIgnored private var htmlGeneration = 0

    init(
        route: MailMessageRoute,
        session: MailPageSession,
        folderRoles: [MailFolderRole: String],
        events: MailboxEvents? = nil,
        cache: MailCache? = nil,
        prefs: (any MailPreferences)? = nil,
        notifier: MailNotifier = MailChecker.shared.notifier,
        signIn: SignIn? = nil
    ) {
        self.route = route
        self.session = session
        self.folderRoles = folderRoles
        self.events = events ?? MailboxEvents()
        pageUIDValidity = route.uidValidity
        stores = MailMessageStores(cache: cache ?? MailAccountManager.shared.cache,
                                   prefs: prefs ?? MailAccountManager.shared.prefs, notifier: notifier,
                                   signIn: signIn ?? session.account.currentSignIn)
    }

    var signIn: SignIn { stores.signIn }

    var detail: MailMessageDetail? { content.detail }
    var cachedSummary: MailSummary? { content.cachedSummary }
    var loadState: LoadState { content.loadState }
    var sanitized: SanitizedHTML? { content.sanitized }
    var linkedDocument: LinkedHTML? { content.linkedDocument }
    var pages: MailFormattedPages? { content.pages }
    var plainText: String { content.plainText }
    var linkedPlainText: AttributedString { content.linkedPlainText }
    var warnings: [MailWarning] { content.warnings }
    var hasNothingRenderable: Bool { content.hasNothingRenderable }
    var source: String? { activity.source }
    var sourceLoadFailed: Bool { activity.sourceLoadFailed }
    var actionError: String? { activity.actionError }
    var isMoving: Bool { activity.isMoving }
    var downloading: Set<String> { activity.downloading }
    var allowRemoteImages: Bool { display.allowRemoteImages }
    var mode: ViewMode {
        get { display.mode }
        set { display.mode = newValue }
    }
    var viewsInLightMode: Bool {
        get { display.viewsInLightMode }
        set { display.viewsInLightMode = newValue }
    }
    var appearsLight: Bool {
        get { display.appearsLight }
        set { display.appearsLight = newValue }
    }

    var summary: MailSummary? { detail?.summary ?? cachedSummary }

    var availableModes: [ViewMode] {
        guard detail != nil else { return ViewMode.allCases }
        return linkedDocument == nil ? [.plain, .source] : ViewMode.allCases
    }

    var offersLightMode: Bool { !appearsLight && mode == .formatted && linkedDocument != nil }

    var htmlTheme: MailHTMLTheme { showsLightPage ? .light : .app }

    var formattedHTML: String? { showsLightPage ? pages?.light : pages?.app }

    var showsWhitePageOnBlack: Bool { mode == .formatted && formattedHTML != nil && viewsInLightMode && !appearsLight }

    private var showsLightPage: Bool { appearsLight || viewsInLightMode }

    var deleteIsPermanent: Bool {
        guard let trash = folderRoles[.trash] else { return true }
        return route.folder == trash
    }

    var original: MailOriginal? { detail.map { MailOriginal(detail: $0, bodyText: plainText) } }

    func composeContext(_ mode: MailComposeMode) -> MailComposeContext {
        MailComposeContext(mode: mode, folder: route.folder, uid: route.uid, uidValidity: pageUIDValidity, original: original,
                           attachments: mode == .forward ? detail?.attachments ?? [] : [])
    }

    func loadStored(marksRead: Bool = true) async {
        let (cache, folder, uid) = (stores.cache, route.folder, route.uid)
        let page = await Task.detached { cache.loadPage(folder: folder) }.value
        pageUIDValidity = route.uidValidity ?? page?.uidValidity
        guard detail == nil, let validity = pageUIDValidity else { return }
        content.cachedSummary = page?.uidValidity == validity ? page?.summaries.first { $0.uid == uid } : nil
        let stored = await Task.detached { cache.loadDetail(folder: folder, uidValidity: validity, uid: uid) }.value
        guard var stored else { return }
        stored.summary.isSeen = (content.cachedSummary ?? stored.summary).isSeen
        stored.summary.flagged = (content.cachedSummary ?? stored.summary).flagged
        await apply(session.seenQueue.applied(to: stored, folder: folder, uidValidity: validity))
        if marksRead, detail?.summary.isSeen == false { mark(isSeen: true, uidValidity: validity) }
    }

    func load(marksRead: Bool = true) async {
        events.observe { [weak self, route] event in
            if let refusal = self?.content.take(event, of: route) { self?.activity.actionError = refusal }
        }
        let signIn = signIn
        let (cache, folder, uid) = (stores.cache, route.folder, route.uid)
        let wipeCount = cache.wipeCount
        await loadStored(marksRead: marksRead)
        let validity = pageUIDValidity
        content.markSinceServerRead = nil
        content.flagSinceServerRead = nil
        do {
            let (answered, freshValidity) = try await session.use(for: signIn) { client in
                let current = if let validity { validity } else { try await client.status(folder: folder).uidValidity }
                return (try await client.detail(folder: folder, uid: uid, expectedUIDValidity: current), current)
            }
            pageUIDValidity = freshValidity
            let fresh = session.seenQueue.applied(to: answered, folder: folder, uidValidity: freshValidity)
            let flagBefore = summary?.isFlagged
            await apply(fresh)
            if let validity, signIn.isCurrent {
                if fresh.summary.isFlagged != flagBefore, content.flagSinceServerRead == nil {
                    events.post(.flagged(folder: folder, uid: uid, isFlagged: fresh.summary.isFlagged, failure: nil))
                }
                await Task.detached { cache.saveDetail(fresh, folder: folder, uidValidity: validity, unlessWipedSince: wipeCount) }.value
            }
            if marksRead, !fresh.summary.isSeen, content.markSinceServerRead == nil, detail != nil {
                mark(isSeen: true, uidValidity: freshValidity)
                await session.sendWaitingReadMarks(for: signIn)
            }
        } catch {
            guard signIn.isCurrent else { return }
            if (error as? MailClientError) == .folderChanged { events.post(.folderChanged(folder)) }
            let message = MailAccountManager.LoginError(error).message
            if detail == nil {
                content.loadState = .failed(message)
            } else {
                activity.actionError = message
            }
        }
    }

    func loadImages() async {
        guard !stores.prefs.demoActive else { return }
        display.allowRemoteImages = true
        guard let html = detail?.htmlBody else { return }
        guard let rendered = try? await render(html: html, textBody: nil, allowImages: true) else { return }
        content.sanitized = rendered.sanitized
        content.linkedDocument = rendered.linked
        content.pages = rendered.pages
    }

    func loadSource() async { await MailMessageActions.loadSource(model: self) }

    func toggleSeen() async {
        guard let seen = detail?.summary.isSeen, let pageUIDValidity, signIn.isCurrent else { return }
        mark(isSeen: !seen, uidValidity: pageUIDValidity)
        await session.sendWaitingReadMarks(for: signIn)
    }

    private func mark(isSeen: Bool, uidValidity: UInt32) {
        guard signIn.isCurrent else { return }
        session.seenQueue.mark(isSeen, folder: route.folder, uidValidity: uidValidity, uids: [route.uid], for: signIn)
        events.post(.seen(folder: route.folder, uid: route.uid, isSeen: isSeen))
        if isSeen, route.folder == MailConstants.inbox, let inboxValidity = stores.prefs.inboxUIDValidity {
            stores.notifier.removeNotification(uidValidity: inboxValidity, uid: route.uid)
        }
    }

    func move(to target: String) async -> Bool { await MailMessageActions.move(model: self, to: target) }
    func prepareDelete() async -> MailDeleteConfirmation? { await MailMessageActions.prepareDelete(model: self) }
    func delete() async -> Bool { await MailMessageActions.delete(model: self) }

    func adoptFolderRoles(_ roles: [MailFolderRole: String]) {
        guard roles != folderRoles else { return }
        folderRoles = roles
        events.post(.folderRoles(roles))
    }

    func reportSentCopyNotice(_ message: String) {
        activity.actionError = message
    }

    func prepareAttachment(_ part: MailBodyPart) async -> URL? {
        await MailMessageActions.prepareAttachment(part, model: self)
    }

    func prepareImage(_ source: String) async -> URL? {
        await MailMessageActions.prepareImage(source, model: self)
    }

    func isRisky(_ part: MailBodyPart) -> Bool {
        let context = (detail?.summary.subject ?? "") + "\n" + plainText
        if MailAttachmentRisk.attachmentRisk(filename: part.filename ?? "", contentType: part.contentType,
                                             subjectAndBody: context) != nil { return true }
        return isNeverRenderedInApp(part)
    }

    func isNeverRenderedInApp(_ part: MailBodyPart) -> Bool {
        MailAttachmentRisk.neverRenderedInApp(filename: part.filename ?? "", contentType: part.contentType)
    }

    func linkTarget(forIndex index: Int) -> MailLinkTarget? {
        guard let links = linkedDocument?.links, links.indices.contains(index) else { return nil }
        let link = links[index]
        return MailLinkTarget.target(text: link.text, href: link.href)
    }

    func linkTarget(forPlainText url: URL) -> MailLinkTarget {
        MailLinkTarget.target(text: url.absoluteString, href: url.absoluteString)
    }

    private func render(html: String?, textBody: String?, allowImages: Bool) async throws -> MailMessageRenderer.Rendered {
        htmlGeneration += 1
        let generation = htmlGeneration
        let rendered = try await MailMessageRenderer.render(html: html, textBody: textBody, allowImages: allowImages)
        guard generation == htmlGeneration else { throw CancellationError() }
        return rendered
    }

    private func apply(_ detail: MailMessageDetail) async {
        guard let rendered = try? await render(html: detail.htmlBody, textBody: detail.textBody,
                                          allowImages: allowRemoteImages) else { return }
        content.detail = detail
        if let mark = content.markSinceServerRead { content.detail?.summary.isSeen = mark }
        if let flag = content.flagSinceServerRead { content.detail?.summary.flagged = flag }
        content.sanitized = rendered.sanitized
        content.linkedDocument = rendered.linked
        content.pages = rendered.pages
        if !display.hasPickedPage, let pages = rendered.pages {
            display.viewsInLightMode = pages.setsColors
            display.hasPickedPage = true
        }
        content.plainText = rendered.plainText
        content.linkedPlainText = MailTextLinkifier.attributed(rendered.plainText)
        if rendered.linked == nil, mode == .formatted { mode = .plain }
        content.hasNothingRenderable = detail.textBody == nil && detail.htmlBody == nil && detail.attachments.isEmpty
        if hasNothingRenderable { mode = .source }
        content.warnings = MailMessageRenderer.warnings(for: detail, plainText: plainText, links: rendered.sanitized?.links ?? [])
        content.loadState = .loaded
    }
}
#endif
