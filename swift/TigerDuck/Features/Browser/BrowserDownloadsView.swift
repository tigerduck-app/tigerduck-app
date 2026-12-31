import SwiftUI

struct BrowserDownloadsView: View {
    let page: BrowserPage

    @State private var files = MoodleFileOpener()
    @State private var confirmsClear = false
    @State private var showsPicker = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase

    private var downloads: BrowserDownloads { page.downloads }

    /// At accessibility sizes the button goes under the text, which needs the row's whole width to
    /// wrap between words.
    private var row: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs))
            : AnyLayout(HStackLayout(spacing: TigerDuckTheme.Spacing.md))
    }

    var body: some View {
        List {
            ForEach(downloads.items) { item in
                switch item.state {
                case .running, .saving: running(item)
                case .failed: failed(item)
                }
            }
            ForEach(downloads.saved, content: saved)
        }
        .overlay {
            if downloads.items.isEmpty && downloads.saved.isEmpty {
                EmptyStateView(icon: "arrow.down.circle", title: String(localized: "browser_downloads_empty"))
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(String(localized: "browser_downloads"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(String(localized: "browser_downloads_clear")) { confirmsClear = true }
                    .disabled(!downloads.canClear)
            }
        }
        .alert(StorageKind.browserDownloads.deleteConfirmation?.title ?? "", isPresented: $confirmsClear) {
            Button(String(localized: "action_cancel"), role: .cancel) {}
            Button(String(localized: "action_delete"), role: .destructive) { Task { await downloads.clear() } }
        }
        .task { await downloads.reload() }
        // The student may rename or delete files in the Files app while it is open.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await downloads.reload() } }
        }
        .moodleFilePresentation(files)
        .sheet(isPresented: $showsPicker, onDismiss: { Task { await downloads.reload() } }) {
            FilesFolderPicker(folder: downloads.store.folder).ignoresSafeArea()
        }
    }

    private func running(_ item: BrowserDownloads.Item) -> some View {
        let amount = [item.received, item.expected].compactMap { $0?.fileSizeText }.joined(separator: " / ")
        return row {
            BrowserDownloadLabel(name: item.name) {
                if let expected = item.expected, expected > 0 {
                    ProgressView(value: Double(item.received), total: Double(expected))
                        .accessibilityLabel(String(localized: "browser_download_progress_label"))
                }
                Text(String(format: String(localized: "browser_download_progress"), amount))
            }
            if item.state == .running {
                accessory("xmark.circle", String(localized: "browser_download_cancel")) { downloads.cancel(item.id) }
            }
        }
    }

    private func failed(_ item: BrowserDownloads.Item) -> some View {
        row {
            BrowserDownloadLabel(name: item.name) {
                Text(String(localized: "browser_download_failed")).foregroundStyle(TigerDuckTheme.Tint.red)
            }
            .accessibilityElement(children: .combine)
            accessory("arrow.clockwise", String(localized: "action_retry")) { page.retryDownload(item) }
        }
    }

    private func saved(_ entry: SavedDownloads.Entry) -> some View {
        let file = downloads.store.url(of: entry)
        let open: () -> Void = { if let file { files.show(downloaded: file, mimeType: nil) } }
        let remove: () -> Void = { Task { await downloads.remove(entry) } }
        return row {
            Button(action: open) {
                BrowserDownloadLabel(name: entry.name) {
                    Text(String(format: String(localized: "browser_download_done"), entry.size.fileSizeText))
                }
            }
            .buttonStyle(.plain)
            // The row's menu has it too, so VoiceOver does not read it on every row.
            accessory("magnifyingglass", String(localized: "browser_downloads_open_in_files"), openFolder)
                .accessibilityHidden(true)
        }
        .appContextMenu {
            [
                ContextMenuSection(rows: [
                    ContextMenuRow(String(localized: "browser_download_open"), systemImage: "doc", perform: open),
                    ContextMenuRow(String(localized: "browser_share_short"), systemImage: "square.and.arrow.up") {
                        if let file { files.share(link: file) }
                    },
                    ContextMenuRow(String(localized: "browser_downloads_open_in_files"), systemImage: "folder", perform: openFolder),
                ]),
                ContextMenuSection(rows: [
                    ContextMenuRow(String(localized: "action_remove"), systemImage: "trash", isDestructive: true, perform: remove),
                ]),
            ]
        }
        .swipeActions {
            Button(String(localized: "action_remove"), systemImage: "trash", role: .destructive, action: remove)
        }
    }

    private func accessory(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }

    private func openFolder() {
        let folder = downloads.store.folder
        Task { showsPicker = await FilesFolderOpener().route(to: folder) == .picker }
    }
}

private struct BrowserDownloadLabel<Status: View>: View {
    let name: String
    @ViewBuilder let status: Status
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs) {
            HStack(alignment: isLarge ? .firstTextBaseline : .center, spacing: TigerDuckTheme.Spacing.md) {
                Image(systemName: "doc")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(width: 30)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs) {
                    Text(name)
                        .lineLimit(isLarge ? 3 : 1)
                        .truncationMode(.middle)
                    if !isLarge { details }
                }
            }
            if isLarge { details }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs) { status }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .monospacedDigit()
    }
}

struct BrowserDownloadsIcon: View {
    let share: Double?
    @ScaledMetric private var diameter: CGFloat = 21

    var body: some View {
        if let share {
            ZStack {
                Circle().stroke(Color(uiColor: .systemFill), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: share)
                    .stroke(.tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "arrow.down")
                    .font(.system(size: diameter * 0.5, weight: .bold))
                    .foregroundStyle(.tint)
            }
            .frame(width: diameter, height: diameter)
            .animation(.default, value: share)
        } else {
            Image(systemName: "arrow.down.circle").foregroundStyle(.tint)
        }
    }
}
