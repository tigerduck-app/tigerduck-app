#if os(iOS)
import Foundation
import SwiftUI

nonisolated enum MailRowAction: Hashable {
    case compose(MailComposeMode), toggleRead, toggleFlag, move, trash, more

    static let composeModes: [MailComposeMode] = [.reply, .replyAll, .forward]

    /// SwiftUI draws the first trailing action at the edge and runs it on a full swipe.
    static func trailing(canFlag: Bool) -> [MailRowAction] {
        canFlag ? [.trash, .toggleFlag, .more] : [.trash, .more]
    }

    /// What the actions sheet and the long-press menu offer besides answering, in groups.
    static func groups(canFlag: Bool) -> [[MailRowAction]] {
        [canFlag ? [.toggleFlag, .toggleRead] : [.toggleRead], [.move]]
    }

    func title(for summary: MailSummary?) -> String {
        switch self {
        case .compose(.replyAll): String(localized: "school_mail_reply_all")
        case .compose(.forward): String(localized: "school_mail_forward")
        case .compose: String(localized: "school_mail_reply")
        case .toggleRead: (summary?.isSeen ?? true) ? String(localized: "school_mail_mark_unread") : String(localized: "school_mail_mark_read")
        case .toggleFlag: summary?.isFlagged == true ? String(localized: "school_mail_unflag") : String(localized: "school_mail_flag")
        case .move: String(localized: "school_mail_move_to")
        case .trash: String(localized: "school_mail_delete")
        case .more: String(localized: "school_mail_message_actions")
        }
    }

    func icon(for summary: MailSummary?) -> String {
        switch self {
        case .compose(.replyAll): "arrowshape.turn.up.left.2"
        case .compose(.forward): "arrowshape.turn.up.right"
        case .compose: "arrowshape.turn.up.left"
        case .toggleRead: (summary?.isSeen ?? true) ? "envelope.badge" : "envelope.open"
        case .toggleFlag: summary?.isFlagged == true ? "flag.slash" : "flag"
        case .move: "folder"
        case .trash: "trash"
        case .more: "ellipsis"
        }
    }
}

@MainActor
@Observable
final class MailRowActions {
    struct Sheet: Identifiable {
        let row: MailListRow
        let signIn: SignIn
        var id: MailListRow.ID { row.id }
    }

    var sheet = SignInBound<Sheet?>(empty: nil)
    var composing: MailComposeMode?
    var moving: MailMessageViewModel?
    private(set) var deletingForever: MailMessageViewModel?
    private(set) var leaving: Set<MailListRow.ID> = []
    @ObservationIgnored var afterSheet: (() -> Void)?
    @ObservationIgnored private var busy: Set<Work> = []
    @ObservationIgnored private var newestReply = 0
    @ObservationIgnored private let prefs: (any MailPreferences)?
    @ObservationIgnored private let notifier: MailNotifier?

    init(prefs: (any MailPreferences)? = nil, notifier: MailNotifier? = nil) {
        self.prefs = prefs
        self.notifier = notifier
    }

    func perform(_ action: MailRowAction, on row: MailListRow, in list: MailListViewModel, for given: SignIn? = nil) {
        let signIn = given ?? list.account.currentSignIn
        guard signIn.isCurrent else { return }
        switch action {
        case .toggleRead: Task { await toggle(.seen, row, in: list, for: signIn) }
        case .toggleFlag: Task { await toggle(.flagged, row, in: list, for: signIn) }
        case .trash:
            leaving.insert(row.id)
            Task { await trash(row, in: list, for: signIn) }
        case .move: moving = message(row, in: list, for: signIn)
        case .more: sheet.set(Sheet(row: row, signIn: signIn), for: signIn)
        case .compose: break
        }
    }

    func message(_ row: MailListRow, in list: MailListViewModel, for signIn: SignIn? = nil) -> MailMessageViewModel {
        let route = MailMessageRoute(folder: row.folder, uid: row.uid, uidValidity: row.uidValidity)
        return MailMessageViewModel(route: route, session: list.session, folderRoles: list.folderRoles, events: list.events,
                                    cache: list.writer.cache, prefs: prefs, notifier: notifier ?? MailChecker.shared.notifier,
                                    signIn: signIn)
    }

    func toggleFlag(of model: MailMessageViewModel, in list: MailListViewModel) async {
        guard let summary = model.detail?.summary, let uidValidity = model.pageUIDValidity else { return }
        let row = MailListRow(folder: model.route.folder, uidValidity: uidValidity, summary: summary)
        await toggle(.flagged, row, in: list, for: model.signIn)
    }

    func toggle(_ flag: MailFlag, _ row: MailListRow, in list: MailListViewModel, for signIn: SignIn? = nil) async {
        let key = Work(row: row.id, flag: flag)
        let waitsForTheServer = flag != .seen
        guard !waitsForTheServer || busy.insert(key).inserted else { return }
        defer { busy.remove(key) }
        await MailListFlags.toggle(flag, of: row, list: list, for: signIn)
    }

    func trash(_ row: MailListRow, in list: MailListViewModel, for signIn: SignIn? = nil) async {
        let model = message(row, in: list, for: signIn)
        await once(model, in: list) {
            guard let kind = await model.prepareDelete() else { return false }
            guard kind == .permanent else { return await model.delete() }
            cancelDeletingForever()
            deletingForever = model
            return true
        }
        if deletingForever !== model { putBack(model) }
    }

    func cancelDeletingForever() {
        guard let model = deletingForever else { return }
        deletingForever = nil
        putBack(model)
    }

    func confirmDeletingForever(_ model: MailMessageViewModel, in list: MailListViewModel) {
        deletingForever = nil
        leaving.insert(model.route.rowID)
        Task { await deleteForever(model, in: list) }
    }

    func deleteForever(_ model: MailMessageViewModel, in list: MailListViewModel) async {
        await once(model, in: list) { await model.delete() }
        putBack(model)
    }

    private func putBack(_ model: MailMessageViewModel) {
        withAnimation { _ = leaving.remove(model.route.rowID) }
    }

    func move(_ model: MailMessageViewModel, to folder: String, in list: MailListViewModel) async {
        await once(model, in: list) { await model.move(to: folder) }
    }

    func compose(
        _ mode: MailComposeMode, row: MailListRow, in list: MailListViewModel, for signIn: SignIn? = nil
    ) async -> MailComposeContext? {
        let model = message(row, in: list, for: signIn)
        var context: MailComposeContext?
        await once(model, in: list) {
            composing = mode
            defer { composing = nil }
            newestReply += 1
            let reply = newestReply
            await model.loadStored()
            if model.detail == nil {
                await model.load()
            } else {
                Task { await model.session.sendWaitingReadMarks(for: model.signIn) }
            }
            guard reply == newestReply else { return true }
            context = model.detail.map { _ in model.composeContext(mode) }
            return context != nil
        }
        return model.signIn.isCurrent ? context : nil
    }

    /// A reply still loading then opens nothing.
    func dropPendingReply() { newestReply += 1 }

    private func once(_ model: MailMessageViewModel, in list: MailListViewModel, _ work: () async -> Bool) async {
        let key = Work(row: model.route.rowID, flag: nil)
        guard busy.insert(key).inserted else { return }
        defer { busy.remove(key) }
        let done = await work()
        guard !done, model.signIn.isCurrent else { return }
        if case .failed(let message) = model.loadState, model.detail == nil {
            list.status.actionError = message
        } else {
            list.status.actionError = model.actionError
        }
    }

    private struct Work: Hashable {
        let row: MailListRow.ID
        let flag: MailFlag?
    }
}

private extension MailMessageRoute {
    var rowID: MailListRow.ID { MailListRow.ID(folder: folder, uid: uid) }
}
#endif
