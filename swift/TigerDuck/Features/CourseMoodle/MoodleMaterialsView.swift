import SwiftUI
import TigerDuckCore

struct MoodleMaterialsView: View {
    let store: MoodleCourseStore
    let policy: VisualStylePolicy
    var open: (MoodleCourseRoute) -> Void = { _ in }

    @Environment(\.openURL) private var openURL
    @Environment(\.openMoodleLink) private var openMoodleLink
    @State private var files = MoodleFileOpener()
    @State private var isLaidOut = false
    @State private var hasScrolledToWeek = false
    @State private var query = ""
    @FocusState private var isSearchFocused: Bool
    #if os(iOS)
    @State private var search = SearchReveal()
    #endif

    var body: some View {
        let currentWeek = currentWeekSectionId
        ScrollViewReader { proxy in
            // Not a List: a long press there lifts the whole row, here a week's card, rather than
            // the file under the finger.
            ScrollView {
                VStack(spacing: 0) {
                    if let materials = store.materials.value {
                        searchRow
                        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
                        let sections = materials.sections(matching: needle)
                        if sections.isEmpty, !needle.isEmpty {
                            ContentUnavailableView.search(text: needle)
                        }
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                                sectionView(section, isFirst: index == 0, isCurrentWeek: section.id == currentWeek)
                                    .revealsAfterLoading()
                                    .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                                    .padding(.vertical, TigerDuckTheme.Spacing.xs)
                            }
                        }
                    } else {
                        MoodleFirstLoadView(
                            failure: store.materials.isRefreshing ? nil : store.materials.failure,
                            layout: .rows(leading: true),
                            retry: { await store.refreshMaterials() }
                        )
                    }
                }
            }
            // A scrollTo before the scroll view's first layout does nothing, and a summary still
            // loading can change the week: its format decides how the week is found.
            .onGeometryChange(for: Bool.self, of: { $0.size.height > 0 }) { isLaidOut = $0 }
            #if os(iOS)
            .pullToRevealSearch(search, isActive: isSearchFocused || !query.isEmpty)
            #endif
            .onChange(of: isLaidOut && summaryIsSettled ? currentWeek : nil, initial: true) { _, section in
                guard let section, !hasScrolledToWeek else { return }
                hasScrolledToWeek = true
                proxy.scrollTo(section, anchor: .top)
            }
        }
        .background(Color.backgroundPrimary)
        .moodleRefreshFailureNote(store.materials, hasContent: store.materials.value != nil)
        .moodleListChrome(
            title: String(localized: "course_detail_files_label"),
            page: .course(store.courseId),
            willOpenPage: { files.forgetPendingOpen() },
            load: store.materials.load,
            refresh: { await store.refreshMaterials() }
        )
        .moodleAutoRefresh(every: store.materials.ttl, fetchedAt: { store.materialsFetchedAt }) {
            await store.refreshMaterials()
        }
        .moodleFilePresentation(files)
    }

    private var searchRow: some View {
        SearchField(text: $query, prompt: String(localized: "action_search"), isFocused: $isSearchFocused)
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            .padding(.top, TigerDuckTheme.Spacing.xs)
            .padding(.bottom, TigerDuckTheme.Spacing.md)
            #if os(iOS)
            .revealed(by: search)
            #endif
    }

    /// A cached course read before its summary could date the sections by another format.
    private var summaryIsSettled: Bool {
        !store.summary.isRefreshing && (store.summary.value != nil || store.summary.failure != nil)
    }

    /// The course's details come from the summary call, which the course page keeps fresh.
    private var currentWeekSectionId: Int? {
        guard let materials = store.materials.value else { return nil }
        let course = store.summary.value
        return MoodleCurrentWeek.sectionId(
            in: materials, format: course?.format, startDate: course?.startDate,
            now: AppClock.now(), calendar: TaipeiTime.calendar
        )
    }

    private func sectionView(_ section: MoodleMaterialSection, isFirst: Bool, isCurrentWeek: Bool) -> some View {
        let rows = MoodleMaterialRow.rows(of: section)
        let neighbours = section.materials.flatMap(\.fileRefs)
        return VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.sm) {
            if !section.name.isEmpty {
                Text(section.name)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(isCurrentWeek ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.textSecondary))
                    .lineLimit(2)
                    .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                    .padding(.top, isFirst ? 0 : TigerDuckTheme.Spacing.sm)
                    .accessibilityAddTraits(isCurrentWeek ? [.isHeader, .isSelected] : .isHeader)
            }
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        Divider().padding(.leading, row.dividerInset)
                    }
                    rowView(row, in: section, neighbours: neighbours)
                }
            }
            .presetCard(policy: policy)
        }
    }

    @ViewBuilder
    private func rowView(_ row: MoodleMaterialRow, in section: MoodleMaterialSection, neighbours: [MoodleFileRef]) -> some View {
        let material = row.material
        let page = material.map { MoodlePage.module($0.module, cmid: $0.id) } ?? .course(store.courseId)
        switch row.kind {
        case .text(let text):
            MoodleTextRow(text: text) {
                files.forgetPendingOpen()
                let anchor = material.map { MoodlePageTextEntry.Anchor.module(cmid: $0.id) }
                    ?? section.number.map { .section(number: $0) }
                open(.pageText(MoodlePageTextEntry(
                    courseId: store.courseId, sectionName: section.name, text: text, anchor: anchor
                )))
            }
        case .file(let file):
            if let material {
                let ref = MoodleFileRef(file: file, owner: .module(material.id))
                MoodleFileRow(
                    title: row.indent > 0 ? file.name : material.name,
                    file: file,
                    state: store.downloadState(of: file, in: ref.owner),
                    indent: row.indent,
                    tap: { files.tap(ref, among: neighbours, store: store) { store.logView(of: material) } },
                    share: { files.share(ref, store: store) },
                    openInMoodle: { openPage(page) },
                    removeDownload: { store.removeDownload(of: file, in: ref.owner) }
                )
            }
        case .link(let url):
            if let material {
                MoodleLinkRow(
                    title: material.name,
                    url: url,
                    open: {
                        files.forgetPendingOpen()
                        openMoodleLink(url)
                        store.logView(of: material)
                    },
                    share: { files.share(link: url) },
                    openInMoodle: { openPage(page) }
                )
            }
        case .folder(let count):
            MoodleFolderRow(name: material?.name ?? "", fileCount: count)
        }
    }

    private func openPage(_ page: MoodlePage) {
        files.forgetPendingOpen()
        Task { await openURL(page) }
    }
}

nonisolated extension MoodleCourseMaterials {
    func sections(matching query: String) -> [MoodleMaterialSection] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return sections }
        return sections.compactMap { section in
            if section.name.localizedStandardContains(needle) { return section }
            let materials = section.materials.compactMap { $0.matching(needle) }
            let summary = section.summary.flatMap { $0.text.localizedStandardContains(needle) ? $0 : nil }
            guard !materials.isEmpty || summary != nil else { return nil }
            return MoodleMaterialSection(
                id: section.id, name: section.name, materials: materials, number: section.number, summary: summary
            )
        }
    }
}

private nonisolated extension MoodleMaterial {
    func matching(_ needle: String) -> MoodleMaterial? {
        if name.localizedStandardContains(needle) { return self }
        switch content {
        case .file(let file):
            return file.name.localizedStandardContains(needle) ? self : nil
        case .folder(let files):
            let shown = files.filter { $0.name.localizedStandardContains(needle) }
            return shown.isEmpty ? nil : MoodleMaterial(id: id, instance: instance, module: module, name: name, content: .folder(shown))
        case .link:
            return nil
        case .text(let text):
            return text.text.localizedStandardContains(needle) ? self : nil
        }
    }
}

struct MoodleMaterialRow: Identifiable {
    enum Kind {
        case file(MoodleFile)
        case link(URL)
        case folder(fileCount: Int)
        case text(MoodlePageText)
    }

    /// Nil for the section summary.
    let material: MoodleMaterial?
    let kind: Kind
    let indent: CGFloat

    var id: String {
        let owner = material.map { String($0.id) } ?? "summary"
        return switch kind {
        case .file(let file): "f\(owner)/\(file.downloadDigest)"
        case .link: "l\(owner)"
        case .folder: "d\(owner)"
        case .text: "t\(owner)"
        }
    }

    var dividerInset: CGFloat {
        if case .text = kind { return TigerDuckTheme.Spacing.lg }
        return MoodleFileRow.textInset + indent
    }

    static func rows(of section: MoodleMaterialSection) -> [MoodleMaterialRow] {
        let summary = section.summary.map { [MoodleMaterialRow(material: nil, kind: .text($0), indent: 0)] } ?? []
        return summary + section.materials.flatMap { material -> [MoodleMaterialRow] in
            switch material.content {
            case .text(let text):
                [MoodleMaterialRow(material: material, kind: .text(text), indent: 0)]
            case .file(let file):
                [MoodleMaterialRow(material: material, kind: .file(file), indent: 0)]
            case .link(let url):
                [MoodleMaterialRow(material: material, kind: .link(url), indent: 0)]
            case .folder(let files):
                [MoodleMaterialRow(material: material, kind: .folder(fileCount: files.count), indent: 0)]
                    + files.map { MoodleMaterialRow(material: material, kind: .file($0), indent: MoodleFileRow.folderIndent) }
            }
        }
    }
}
