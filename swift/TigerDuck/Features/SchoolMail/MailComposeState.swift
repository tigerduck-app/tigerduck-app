#if os(iOS)
import Foundation

nonisolated enum MailComposeMode: Equatable, Sendable {
    case new, reply, replyAll, forward, draft
}

nonisolated struct MailComposeContext: Identifiable, Sendable {
    let id = UUID()
    var mode: MailComposeMode
    var folder: String?
    var uid: UInt32?
    var uidValidity: UInt32?
    var original: MailOriginal?
    var attachments: [MailBodyPart] = []
    var to: [MailAddress] = []

    var message: (folder: String, uid: UInt32)? {
        guard let folder, let uid else { return nil }
        return (folder, uid)
    }

    var draftID: MailListRow.ID? {
        guard mode == .draft, let folder, let uid else { return nil }
        return MailListRow.ID(folder: folder, uid: uid)
    }
}

struct MailComposeDraft {
    var to = ""
    var cc = ""
    var bcc = ""
    var subject = ""
    var body = ""
    var showCcBcc = false
    var attachments: [MailComposeViewModel.Attachment] = []

    var hasRecipient: Bool { [to, cc, bcc].contains { !MailRecipients.parse($0).addresses.isEmpty } }

    func outgoing(
        from sender: MailAddress, to recipients: MailRecipients.Parsed, threading: (inReplyTo: String?, references: [String])?
    ) -> OutgoingMail {
        OutgoingMail(
            from: sender, to: recipients.to, cc: recipients.cc, bcc: recipients.bcc, subject: subject, body: body,
            inReplyTo: threading?.inReplyTo, references: threading?.references ?? [],
            attachments: attachments.map { OutgoingAttachment(filename: $0.filename, mimeType: $0.mimeType, data: $0.data) }
        )
    }

    var snapshot: String {
        Self.snapshot(to: to, cc: cc, bcc: bcc, subject: subject, body: body, attachmentIDs: attachments.map(\.id))
    }

    static func snapshot(
        to: String, cc: String, bcc: String, subject: String, body: String, attachmentIDs: [UUID]
    ) -> String {
        [to, cc, bcc, subject, body, attachmentIDs.map(\.uuidString).joined()].joined(separator: "\u{1F}")
    }
}

struct MailComposeStatus {
    var isSending = false
    var isLoading = false
    var error: String? {
        didSet { errorNeedsAcknowledging = error != nil }
    }
    var errorNeedsAcknowledging = false
    var loadError: String?
    var invalidRecipients: [String] = []
    var didFinish = false
    var signInEnded = false
    var mayHaveSent = false
    var discarded = false
    var sentCopy: SentCopy?

    mutating func recipientsReportingProblems(of draft: MailComposeDraft, requireOne: Bool) -> MailRecipients.Parsed? {
        error = nil
        invalidRecipients = []
        let recipients = MailRecipients.parse(to: draft.to, cc: draft.cc, bcc: draft.bcc)
        if !recipients.invalid.isEmpty {
            invalidRecipients = recipients.invalid
            error = String(format: String(localized: "school_mail_invalid_recipients"), recipients.invalid.joined(separator: ", "))
            return nil
        }
        if requireOne, (recipients.to + recipients.cc + recipients.bcc).isEmpty {
            error = String(localized: "school_mail_no_recipient")
            return nil
        }
        return recipients
    }

    mutating func fitsSizeLimit(_ draft: MailComposeDraft) -> Bool {
        let attachmentBytes = draft.attachments.map(\.data.count)
        guard MailMessageBuilder.estimateEncodedSize(body: draft.body, attachmentByteCounts: attachmentBytes)
                <= MailConstants.maxEncodedMessageBytes else {
            error = String(localized: "school_mail_too_large")
            return false
        }
        return true
    }
}

enum MailComposeField {
    case to, cc, bcc, subject, body
}

struct MailComposeTracking {
    var edited: Set<MailComposeField> = []
    var unchangedSnapshot = ""
    var prepareStarted = false
    var prefillApplied = false
    var replacedDraft: MailComposeSending.ReplacedDraft?
}

struct MailComposeServices {
    let prefs: any MailPreferences
    let cache: MailCache
    let sleep: (Duration) async -> Void
    let now: () -> Date
    let contacts: MailComposeContacts

    func previewFile(of attachment: MailComposeViewModel.Attachment, for signIn: SignIn) async -> URL? {
        guard signIn.isCurrent else { return nil }
        let (cache, wipeCount) = (cache, cache.wipeCount)
        let filename = MailAttachmentRisk.displayFilename(attachment.filename)
        return await Task.detached {
            try? cache.saveAttachment(attachment.data, filename: filename, unlessWipedSince: wipeCount)
        }.value
    }
}
#endif
