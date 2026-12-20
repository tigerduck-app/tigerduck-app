import QuickLook
import SwiftUI

extension View {
    func filePreview(_ url: Binding<URL?>, in items: [URL] = []) -> some View {
        modifier(FilePreview(url: url, items: items))
    }
}

/// Quick Look shows a file, except an archive (the archive browser), source code and a file Quick
/// Look has no viewer for that reads as text (`TextFileViewer`).
private struct FilePreview: ViewModifier {
    @Binding var url: URL?
    let items: [URL]
    @State private var text: ShownTextFile?
    /// A file `TextFile` could not read, which Quick Look shows as it can.
    @State private var unreadable: URL?
    #if os(iOS)
    @State private var opened: OpenedArchive?
    @State private var session: URL?
    #endif

    func body(content: Content) -> some View {
        content
            .quickLookPreview(quickLook, in: quickLookItems)
            .onChange(of: url, initial: true) { _, url in
                guard let url else { return }
                #if os(iOS)
                if ArchiveFormats.isArchive(url) {
                    open(archive: url)
                    return
                }
                #endif
                showAsText(url)
            }
            #if os(iOS)
            .fullScreenCover(item: $text, onDismiss: { url = nil }) { TextFileViewer(file: $0) }
            .fullScreenCover(item: $opened, onDismiss: closed) { archive in
                ArchiveBrowser(archive: archive.url, session: archive.session).id(archive.id)
            }
            #else
            .sheet(item: $text, onDismiss: { url = nil }) { TextFileViewer(file: $0).frame(minWidth: 640, minHeight: 480) }
            #endif
    }

    private var quickLook: Binding<URL?> {
        Binding(get: { url.flatMap { showsInQuickLook($0) ? $0 : nil } }, set: { url = $0 })
    }

    private var quickLookItems: [URL] {
        let files = items.filter(showsInQuickLook)
        guard let shown = quickLook.wrappedValue, !files.contains(shown) else { return files }
        return files + [shown]
    }

    private func showsInQuickLook(_ url: URL) -> Bool {
        #if os(iOS)
        if ArchiveFormats.isArchive(url) { return false }
        #endif
        return url == unreadable || TextFile.route(for: url) == .quickLook
    }

    private func showAsText(_ url: URL) {
        let route = TextFile.route(for: url)
        guard route != .quickLook, url != unreadable, text?.url != url else { return }
        let language: String? = if case .code(let language) = route { language } else { nil }
        Task {
            let loaded = await Task.detached(priority: .userInitiated) { TextFile.load(url, language: language) }.value
            guard self.url == url else { return }
            if let loaded {
                text = ShownTextFile(url: url, loaded: loaded)
            } else {
                unreadable = url
            }
        }
    }

    #if os(iOS)
    private func open(archive url: URL) {
        guard opened?.url != url else { return }
        if let session { ArchiveCache.shared.remove(session) }
        let archive = ArchiveCache.shared.open(url)
        session = archive.session
        opened = archive
    }

    private func closed() {
        // SwiftUI documents a cover whose item changes as dismissed and shown again.
        guard opened == nil else { return }
        if let session { ArchiveCache.shared.remove(session) }
        session = nil
        url = nil
    }
    #endif
}
