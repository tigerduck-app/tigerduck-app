import Foundation

@Observable
final class HomeLayout {
    var sections: [HomeSection] = []
    /// What the store held when this last read or wrote it.
    @ObservationIgnored private var stored: [HomeSection]?

    func loadSavedLayoutAddingNewSections() {
        guard sections.isEmpty else { return }
        showStoredLayout()
    }

    /// Shows the saved layout again once it changed elsewhere: on another device, or with the
    /// account's end. A change this made, or one of the tabs alone, leaves the sections as they are.
    func showSavedLayout() {
        if HomeArrangement.shared.sections != stored { showStoredLayout() }
    }

    private func showStoredLayout() {
        stored = HomeArrangement.shared.sections
        let savedIDs = Set((stored ?? []).map(\.id))
        sections = (stored ?? []) + Self.defaultSections().filter { !savedIDs.contains($0.id) }
    }

    static func defaultSections() -> [HomeSection] {
        [
            HomeSection(
                id: "today-courses",
                type: .todayCourses,
                title: String(localized: "home_time_slider_title"),
                sortOrder: 0,
                isVisible: true,
                widgets: []
            ),
            HomeSection(
                id: "upcoming-assignments",
                type: .upcomingAssignments,
                title: String(localized: "live_activity_status_assignment_short"),
                sortOrder: 1,
                isVisible: true,
                widgets: []
            ),

        ]
    }

    func removeSection(_ section: HomeSection) {
        sections.removeAll { $0.id == section.id }
        saveSectionLayout()
    }

    func addSection(type: HomeSection.HomeSectionType, title: String) {
        let section = HomeSection(
            id: UUID().uuidString,
            type: type,
            title: title,
            sortOrder: sections.count,
            isVisible: true,
            widgets: []
        )
        sections.append(section)
        saveSectionLayout()
    }

    func removeWidget(from sectionId: String, widget: WidgetItem) {
        guard let idx = sections.firstIndex(where: { $0.id == sectionId }) else { return }
        sections[idx].widgets.removeAll { $0.id == widget.id }
        saveSectionLayout()
    }

    func addQuickFeature(_ feature: AppFeature) {
        let holdsShortcuts: (HomeSection) -> Bool = { $0.type == .quickWidgets || $0.type == .custom }
        if !sections.contains(where: holdsShortcuts) {
            addSection(type: .quickWidgets, title: HomeSection.HomeSectionType.quickWidgets.defaultTitle)
        }
        guard let target = sections.first(where: holdsShortcuts) else { return }
        addWidget(to: target.id, feature: feature)
    }

    func addWidget(to sectionId: String, feature: AppFeature) {
        guard let idx = sections.firstIndex(where: { $0.id == sectionId }) else { return }
        sections[idx].widgets.append(
            WidgetItem(id: UUID().uuidString, feature: feature, size: .small)
        )
        saveSectionLayout()
    }

    func saveSectionLayout() {
        reindexSections()
        HomeArrangement.shared.setSections(sections, insteadOf: Self.defaultSections(), for: AccountSession.school.currentSignIn)
        stored = HomeArrangement.shared.sections
    }

    private func reindexSections() {
        for i in sections.indices {
            sections[i].sortOrder = i
        }
    }
}
