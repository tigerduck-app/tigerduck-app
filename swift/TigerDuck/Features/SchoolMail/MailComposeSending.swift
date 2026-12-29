#if os(iOS)
import Foundation

@MainActor
enum MailComposeSending {
    struct ReplacedDraft {
        var uid: UInt32
        var pageUIDValidity: UInt32?
        var wasAlreadyDeleted: Bool
    }

    struct Send {
        var message: Data
        var messageID: String
        var from: String
        var recipients: [String]
        var roles: [MailFolderRole: String]
        var answered: (folder: String, uid: UInt32)?
        var replaced: (folder: String, draft: ReplacedDraft)?
        var isExpired: @MainActor () -> Bool = { false }
    }

    static func send(
        _ send: Send, session: MailPageSession, services: MailComposeServices, signIn: SignIn
    ) async throws -> SentCopyFiler.Filing {
        // iOS gives a mail sent as the app leaves the foreground little time.
        try await session.use(for: signIn, sendsReadMarks: false) { client -> SentCopyFiler.Filing in
            try await client.send(send.message, from: send.from, to: send.recipients) { send.isExpired() || !signIn.isCurrent }
            if let answered = send.answered {
                try? await client.setFlag(.answered, on: true, folder: answered.folder, uids: [answered.uid], expectedUIDValidity: nil)
            }
            let filing = await SentCopyFiler.file(send.message, messageID: send.messageID, in: send.roles, client: client,
                                                  dedupeDelay: MailConstants.sentCopyDedupeDelay, sleep: services.sleep)
            if let replaced = send.replaced {
                await removeDraft(replaced.draft, folder: replaced.folder, client: client, prefs: services.prefs, signIn: signIn)
            }
            return filing
        }
    }

    static func saveDraft(
        _ message: Data, roles: [MailFolderRole: String], replacing draft: ReplacedDraft?,
        session: MailPageSession, prefs: any MailPreferences, signIn: SignIn
    ) async throws -> [MailFolderRole: String] {
        try await session.use(for: signIn) { client -> [MailFolderRole: String] in
            guard let drafts = await MailFolderProvisioner.ensure(.drafts, in: roles, client: client) else {
                throw MailFolderUnavailable(role: .drafts)
            }
            try await client.append(message, to: drafts.name, flags: [.draft, .seen])
            if let draft { await removeDraft(draft, folder: drafts.name, client: client, prefs: prefs, signIn: signIn) }
            return drafts.roles
        }
    }

    /// Moves the draft the mail was opened from to the Trash, and returns why it could not. The
    /// list asks before it deletes one for good.
    static func deleteStoredDraft(
        of context: MailComposeContext, uidValidity: UInt32?, roles: [MailFolderRole: String], events: MailboxEvents,
        session: MailPageSession, services: MailComposeServices, signIn: SignIn
    ) async -> String? {
        guard context.mode == .draft, let stored = context.message else { return nil }
        let message = MailMessageViewModel(
            route: MailMessageRoute(folder: stored.folder, uid: stored.uid, uidValidity: uidValidity), session: session,
            folderRoles: roles, events: events, cache: services.cache, prefs: services.prefs, signIn: signIn)
        if await message.prepareDelete() == .toTrash, await message.delete() { return nil }
        return message.actionError ?? MailAccountManager.LoginError.generic.message
    }

    static func notice(for outcome: SentCopy) -> String? {
        switch outcome {
        case .filed, .serverFiledItself:
            nil
        case .notAttempted:
            String(localized: "school_mail_sent_copy_no_folder")
        case .failed(let error):
            String(localized: "school_mail_sent_copy_failed") + "\n" + MailAccountManager.LoginError(error).message
        case .unknown:
            String(localized: "school_mail_sent_copy_unknown")
        }
    }

    private static func removeDraft(
        _ draft: ReplacedDraft, folder: String, client: any MailClient, prefs: any MailPreferences, signIn: SignIn
    ) async {
        guard let pageUIDValidity = draft.pageUIDValidity else { return }
        let owned = prefs.ownedDeleted(folder: folder, uidValidity: pageUIDValidity)
        let attempt = await MailMover.attempt(
            { try await MailMover.deletePermanently(uids: [draft.uid], in: folder, client: client, previouslyFlagged: owned) },
            uid: draft.uid, previouslyFlagged: owned, wasAlreadyDeleted: draft.wasAlreadyDeleted
        ) { recover in await recover(client) }
        if let pending = attempt.pending { prefs.change(for: signIn) { $0.setOwnedDeleted(pending) } }
    }
}
#endif
