#if os(iOS)
import Foundation

@MainActor
enum MailListFlags {
    static func toggle(_ flag: MailFlag, of row: MailListRow, list: MailListViewModel, for given: SignIn? = nil) async {
        let signIn = if let given { given } else { await list.account.startingSignIn }
        guard signIn.isCurrent else { return }
        if flag == .flagged {
            await flagRow(row, !row.summary.isFlagged, for: signIn, list: list)
        } else {
            await markRead([row], !row.summary.isSeen, for: signIn, list: list)
        }
    }

    static func markAllRead(for signIn: SignIn, list: MailListViewModel) async {
        guard signIn.isCurrent else { return }
        await markRead(list.displayedRows.filter { !$0.summary.isSeen }, true, for: signIn, list: list)
    }

    private static func markRead(_ rows: [MailListRow], _ isSeen: Bool, for signIn: SignIn, list: MailListViewModel) async {
        for (folder, rows) in Dictionary(grouping: rows, by: \.folder) {
            let uids = rows.map(\.uid)
            list.session.seenQueue.mark(isSeen, folder: folder, uidValidity: rows[0].uidValidity, uids: uids, for: signIn)
            mark(.seen(isSeen), folder: folder, uids: uids, list: list)
        }
        await list.session.sendWaitingReadMarks(for: signIn)
    }

    private static func flagRow(_ row: MailListRow, _ isFlagged: Bool, for signIn: SignIn, list: MailListViewModel) async {
        mark(.flagged(isFlagged), folder: row.folder, uids: [row.uid], list: list)
        do {
            try await list.session.use(for: signIn) { client in
                try await client.setFlag(.flagged, on: isFlagged, folder: row.folder, uids: [row.uid],
                                         expectedUIDValidity: row.uidValidity)
            }
        } catch where !signIn.isCurrent {
        } catch MailClientError.folderChanged {
            mark(.flagged(!isFlagged), folder: row.folder, uids: [row.uid], list: list)
            await list.recoverFromFolderChange(row.folder)
        } catch {
            mark(.flagged(!isFlagged), folder: row.folder, uids: [row.uid], list: list)
            list.status.actionError = MailAccountManager.LoginError(error).message
        }
    }

    static func mark(_ edit: MailboxPages.Edit, folder: String, uids: [UInt32], list: MailListViewModel) {
        guard list.targets.contains(folder) else { return }
        for uid in uids {
            list.mailbox.mark(edit, folder: folder, uid: uid)
            list.search.mark(edit, folder: folder, uid: uid)
        }
        list.rebuildRows()
        if let page = list.mailbox[folder] { list.writer.save(page) }
    }
}
#endif
