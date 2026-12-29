#if os(iOS)
import Foundation

struct MailComposePrefill {
    enum Outcome {
        case prefill(MailComposePrefill)
        case missingDraft
        case nothing
    }

    var to: String?
    var cc: String?
    var subject: String
    var body: String
    var bcc = ""
    var showCcBcc: Bool
    var attachments: [MailComposeViewModel.Attachment]
    var draft: MailComposeSending.ReplacedDraft?

    static func fetch(
        _ context: MailComposeContext, sender: MailAddress, session: MailPageSession, signIn: SignIn, cache: MailCache
    ) async throws -> Outcome {
        if context.mode == .draft {
            guard let message = context.message else { return .missingDraft }
            let pin = await uidValidity(of: message.folder, context: context, cache: cache)
            return .prefill(try await reopenedDraft(folder: message.folder, uid: message.uid, pin: pin, session: session, signIn: signIn))
        }
        guard let original = context.original else { return .nothing }
        let dateText = original.date.map(MailDateFormatter.detailString(for:)) ?? ""
        switch context.mode {
        case .reply, .replyAll:
            var replyTo = original.replyTo
            if replyTo == nil, let message = context.message {
                let pin = await uidValidity(of: message.folder, context: context, cache: cache)
                let raw = try? await session.use(for: signIn) { client in
                    try await client.rawSource(folder: message.folder, uid: message.uid, expectedUIDValidity: pin)
                }
                replyTo = raw.map { MailRawHeaders.value(named: "Reply-To", in: $0).map(MailAddress.parseList) ?? [] }
            }
            let recipients = MailReplyComposer.replyRecipients(to: original, replyTo: replyTo ?? [],
                                                               me: sender.address, replyAll: context.mode == .replyAll)
            return .prefill(MailComposePrefill(
                to: MailRecipients.format(recipients.to), cc: MailRecipients.format(recipients.cc),
                subject: MailReplyComposer.replySubject(original.subject),
                body: MailReplyComposer.quotedBody(of: original, dateText: dateText),
                showCcBcc: !recipients.cc.isEmpty, attachments: []
            ))
        case .forward:
            var pin: UInt32?
            if let folder = context.folder { pin = await uidValidity(of: folder, context: context, cache: cache) }
            let parts = context.attachments
            let downloaded: [MailComposeViewModel.Attachment] = try await session.use(for: signIn) { client in
                guard let message = context.message else { return [] }
                return try await download(parts, folder: message.folder, uid: message.uid, pin: pin, client: client)
            }
            return .prefill(MailComposePrefill(
                to: nil, cc: nil,
                subject: MailReplyComposer.forwardSubject(original.subject),
                body: MailReplyComposer.forwardBody(of: original, dateText: dateText),
                showCcBcc: false, attachments: downloaded
            ))
        case .new, .draft:
            return .nothing
        }
    }

    private static func reopenedDraft(
        folder: String, uid: UInt32, pin: UInt32?, session: MailPageSession, signIn: SignIn
    ) async throws -> MailComposePrefill {
        let (draft, downloaded) = try await session.use(for: signIn) { client -> (MailMessageDetail, [MailComposeViewModel.Attachment]) in
            let draft = try await client.detail(folder: folder, uid: uid, expectedUIDValidity: pin)
            return (draft, try await download(draft.attachments, folder: folder, uid: uid, pin: pin, client: client))
        }
        let body = try await MailMessageRenderer.render(
            html: draft.htmlBody, textBody: draft.textBody?.mailNonEmpty, allowImages: false
        ).plainText
        return MailComposePrefill(
            to: recipients(draft.summary.to),
            cc: recipients(draft.summary.cc),
            subject: draft.summary.subject ?? "",
            body: body,
            bcc: recipients(draft.bcc),
            showCcBcc: !(draft.summary.cc ?? []).isEmpty || !(draft.bcc ?? []).isEmpty,
            attachments: downloaded,
            draft: MailComposeSending.ReplacedDraft(uid: uid, pageUIDValidity: pin, wasAlreadyDeleted: draft.summary.isDeleted)
        )
    }

    private static func download(
        _ parts: [MailBodyPart], folder: String, uid: UInt32, pin: UInt32?, client: any MailClient
    ) async throws -> [MailComposeViewModel.Attachment] {
        var files: [MailComposeViewModel.Attachment] = []
        for part in parts {
            let data = try await client.attachment(folder: folder, uid: uid, part: part, expectedUIDValidity: pin)
            files.append(MailComposeViewModel.Attachment(filename: part.filename ?? "attachment", mimeType: part.contentType, data: data))
        }
        return files
    }

    private static func uidValidity(of folder: String, context: MailComposeContext, cache: MailCache) async -> UInt32? {
        if let known = context.uidValidity { return known }
        return await Task.detached { cache.loadPage(folder: folder)?.uidValidity }.value
    }

    /// Each is read alone: a stray quote in one name would take the next recipient into it. A text
    /// that holds more than was understood, such as a group of addresses, stays as it came.
    private static func recipients(_ texts: [String]?) -> String {
        (texts ?? []).map { text in
            let (addresses, invalid) = MailRecipients.parse(text)
            return invalid.isEmpty ? MailRecipients.format(addresses).mailNonEmpty ?? text : text
        }.joined(separator: ", ")
    }
}
#endif
