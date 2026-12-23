#if os(iOS)
import Foundation

@MainActor
final class MailboxEvents {
    enum Event: Equatable {
        case seen(folder: String, uid: UInt32, isSeen: Bool)
        case seenRefused(folder: String, uid: UInt32, isSeen: Bool)
        case removed(folder: String, uid: UInt32)
        case folderChanged(String)
        case folderRoles([MailFolderRole: String])
        case sentCopyNotice(String)
    }

    private var observers: [(Event) -> Void] = []

    func observe(_ observer: @escaping (Event) -> Void) {
        observers.append(observer)
    }

    func observeReadMarks(folder: String, uid: UInt32, _ show: @escaping (_ isSeen: Bool, _ isRefused: Bool) -> Void) {
        observe { event in
            switch event {
            case .seen(folder, uid, let isSeen): show(isSeen, false)
            case .seenRefused(folder, uid, let isSeen): show(isSeen, true)
            default: break
            }
        }
    }

    func post(_ event: Event) {
        for observer in observers { observer(event) }
    }
}
#endif
