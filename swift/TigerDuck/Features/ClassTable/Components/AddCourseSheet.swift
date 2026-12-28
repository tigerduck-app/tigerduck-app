import SwiftUI
import Defaults

struct AddCourseSheet: View {
    @Environment(AppEnvironment.self) private var app

    let semester: String
    let tableCourses: [CourseStore.Course]
    let onAdd: (CourseStore.Course) -> Bool
    var onRemove: ((String) -> Void)? = nil

    @State private var model = CourseSearchModel()
    @State private var searchText = ""
    @State private var showFilters = false
    @State private var showsPeriods = false
    @State private var sessionAddedCourseNos: Set<String> = []
    @FocusState private var searchFocused: Bool

    private struct SearchKey: Equatable {
        let text: String
        let filters: CourseSearchFilters
        let searchAgainCount: Int
    }

    var body: some View {
        #if os(macOS)
        AddCourseMacLayout(
            model: model, searchText: $searchText, showFilters: $showFilters, searchFocused: $searchFocused,
            shown: shownCourses, rows: resultRows(shownCourses), failureText: failureText,
            busySlots: busySlots, language: language
        )
        .onAppear { searchFocused = true }
        .task(id: searchKey) {
            await model.search(searchText, semester: semester, fetch: fetchCatalog)
        }
        #else
        iosBody
            .onAppear { searchFocused = true }
            .task(id: searchKey) {
                await model.search(searchText, semester: semester, fetch: fetchCatalog)
            }
        #endif
    }

    private var searchKey: SearchKey {
        SearchKey(text: trimmedQuery, filters: model.filters.searched, searchAgainCount: model.searchAgainCount)
    }

    private var fetchCatalog: CourseSearchModel.FetchCatalog {
        CourseCatalogStore.fetch(auth: app.authTokenManager.backendAuth, for: app.authService.session.currentSignIn)
    }

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespaces)
    }

    private var language: String {
        LanguageManager.resolvedCourseApiLanguage(appLanguage: Defaults[.appLanguage])
    }

    private var table: [CourseSearchTableCourse] {
        tableCourses.map {
            CourseSearchTableCourse(courseNo: $0.courseNo, name: $0.displayName, slots: CourseSearch.slots($0.schedule))
        }
    }

    #if !os(macOS)
    private var iosBody: some View {
        NavigationStack {
            let shown = shownCourses
            Form {
                SearchSheetStatus(
                    searching: model.isSearching ? String(localized: "add_course_searching") : nil, failure: failureText
                )

                if !shown.isEmpty {
                    Section {
                        resultRows(shown)
                    }
                }
            }
            .overlay {
                emptyState(shown)
                    .allowsHitTesting(false)
            }
            .searchSheetChrome(
                title: String(localized: "add_course_title"),
                prompt: String(localized: "add_course_placeholder"),
                text: $searchText,
                focused: $searchFocused
            )
            .onSubmit(of: .search) { model.submit() }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    if model.filters.isDefault {
                        filterButton
                    } else {
                        filterButton
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.circle)
                            .accessibilityAddTraits(.isSelected)
                    }
                }
            }
            .navigationDestination(isPresented: $showFilters) {
                CourseSearchFilterView(model: model, busy: busySlots, language: language, showsPeriods: $showsPeriods)
            }
        }
        // The Form's `.background` paints only the scrollable area, so at the .medium
        // detent the nav bar and bottom safe area stay translucent and the class table
        // shows through. `.presentationBackground` paints the whole sheet container.
        .presentationBackground(Color.backgroundPrimary)
        .presentationDetents(showsPeriods ? [.large] : [.medium, .large])
    }

    private var filterButton: some View {
        Button(String(localized: "course_search_filters"), systemImage: "line.3.horizontal.decrease") { showFilters = true }
            .labelStyle(.iconOnly)
    }

    @ViewBuilder
    private func emptyState(_ shown: [AddCourseResults.Shown]) -> some View {
        if trimmedQuery.isEmpty {
            ContentUnavailableView(String(localized: "add_course_placeholder"), systemImage: "magnifyingglass")
        } else if model.hasSearched, !model.isSearching, model.failure == nil, shown.isEmpty {
            ContentUnavailableView(String(localized: "add_course_not_found"), systemImage: "magnifyingglass")
        }
    }
    #endif

    private var failureText: String? {
        model.failure.map { String(format: String(localized: "add_course_search_failed"), $0.localizedDescription) }
    }

    private var busySlots: Set<CourseSlot> {
        Set(table.flatMap(\.slots))
    }

    private var shownCourses: [AddCourseResults.Shown] {
        AddCourseResults.shown(model.results, language: language, table: table, filters: model.filters)
    }

    private func resultRows(_ shown: [AddCourseResults.Shown]) -> AddCourseResultRows {
        AddCourseResultRows(
            shown: shown, tableCourses: tableCourses, addedHere: $sessionAddedCourseNos, add: addCourse, remove: onRemove
        )
    }

    private func addCourse(from group: AddCourseResults.Course) {
        let row = model.appLanguageRow(of: group.courseNo, language: language)
        let teacher = row?.CourseTeacher ?? ""
        let course = group.tableCourse(
            semester: semester, name: row?.CourseName ?? group.primaryName, instructor: teacher.isEmpty ? group.instructor : teacher
        )
        if onAdd(course) {
            sessionAddedCourseNos.insert(group.courseNo)
        }
    }
}

/// A result row's mark: in the table already, which this sheet cannot remove; added in this
/// sheet, which a tap removes again; or not added. VoiceOver hears the first as dimmed.
enum AddCourseRowMark {
    case inTable, addedHere, notAdded

    var symbol: String {
        switch self {
        case .inTable: "checkmark"
        case .addedHere: "checkmark.circle.fill"
        case .notAdded: "plus.circle"
        }
    }

    var accessibilityValue: String {
        self == .notAdded ? "" : String(localized: "add_course_added")
    }

    var accessibilityHint: String {
        switch self {
        case .inTable: ""
        case .addedHere: String(localized: "action_remove")
        case .notAdded: String(localized: "action_add")
        }
    }
}
