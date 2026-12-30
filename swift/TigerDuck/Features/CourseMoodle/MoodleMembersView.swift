import Defaults
import SwiftUI

nonisolated extension MoodleMember {
    var name: String { MoodlePersonName.displayName(fullName) }
    /// In upper case as NTUST writes it, whichever case Moodle holds.
    var studentId: String? { (idNumber ?? MoodlePersonName.studentId(fullName)).map(AuthService.normalizedStudentId) }
    /// The avatar's, since a post, which has no `idnumber`, tells its author by the full name alone.
    var studentIdInName: String? { MoodlePersonName.studentId(fullName) }
    /// The one the student was admitted to, who may have moved since. Never Moodle's own field, which
    /// NTUST's Moodle fills with the degree level, and only for the signed-in student.
    var guessedDepartment: NTUSTDepartment? { NTUSTDepartment(studentId: studentId) }
}

/// The department the members pages show beside a person: the signed-in student's own as the school
/// names it, and with `showsGuesses` everyone else's as their student ID names it.
nonisolated struct MoodleMemberDepartments: Equatable {
    struct Name: Equatable {
        let full: String
        let short: String

        init(_ department: NTUSTDepartment) {
            (full, short) = (department.name, department.shortName)
        }

        init(schoolName: String) {
            let known = NTUSTDepartment(schoolName: schoolName)
            (full, short) = (known?.name ?? schoolName, known?.shortName ?? schoolName)
        }
    }

    var ownId: Int?
    var ownSchoolName: String?
    var showsGuesses = false

    func name(of member: MoodleMember) -> Name? {
        if let ownId, member.id == ownId, let ownSchoolName { return Name(schoolName: ownSchoolName) }
        return showsGuesses ? member.guessedDepartment.map(Name.init) : nil
    }
}

extension MoodlePage {
    static func participants(courseId: Int) -> MoodlePage { MoodlePage(path: "/user/index.php?id=\(courseId)") }
    static func profile(userId: Int, courseId: Int) -> MoodlePage {
        MoodlePage(path: "/user/view.php?id=\(userId)&course=\(courseId)")
    }
    static let profileEditor = MoodlePage(path: "/user/edit.php")
}

nonisolated struct MoodleMemberSection: Identifiable, Equatable {
    enum Placement: Hashable, Comparable {
        case instructors
        case assistants
        case other(sortOrder: Int, name: String)
        case auditors
        case students

        init(_ role: MoodleMember.Role) {
            switch role.shortName {
            case "editingteacher": self = .instructors
            case "teacher": self = .assistants
            case "auditor_student": self = .auditors
            case "student": self = .students
            default: self = .other(sortOrder: role.sortOrder, name: role.name.isEmpty ? role.shortName : role.name)
            }
        }

        /// A person with several roles shows once, in the first section of them. One with none is
        /// listed with the students, as Moodle counts every enrolled person a participant.
        init(_ member: MoodleMember) {
            self = member.roles.map(Placement.init).min() ?? .students
        }

        var title: String {
            switch self {
            case .instructors: String(localized: "course_detail_instructor_label")
            case .assistants: String(localized: "course_members_tas")
            case .other(_, let name): name
            case .auditors: String(localized: "course_members_auditors")
            case .students: String(localized: "course_members_students")
            }
        }

        fileprivate var listsByStudentId: Bool {
            self == .auditors || self == .students
        }
    }

    let placement: Placement
    let members: [MoodleMember]

    var id: Placement { placement }

    static func sections(
        of members: [MoodleMember], matching query: String = "", pinning pinned: Int? = nil,
        departments: MoodleMemberDepartments = MoodleMemberDepartments()
    ) -> [MoodleMemberSection] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = needle.isEmpty ? members : members.filter { $0.matches(needle, department: departments.name(of: $0)) }
        return Dictionary(grouping: shown, by: Placement.init)
            .sorted { $0.key < $1.key }
            .map { placement, people in
                let sorted = people.sorted(by: placement.listsByStudentId ? byStudentId : byName)
                return MoodleMemberSection(
                    placement: placement, members: sorted.filter { $0.id == pinned } + sorted.filter { $0.id != pinned }
                )
            }
    }

    private static func byName(_ lhs: MoodleMember, _ rhs: MoodleMember) -> Bool {
        let order = lhs.name.localizedStandardCompare(rhs.name)
        return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
    }

    private static func byStudentId(_ lhs: MoodleMember, _ rhs: MoodleMember) -> Bool {
        switch (lhs.studentId, rhs.studentId) {
        case let (left?, right?) where left != right: left.localizedStandardCompare(right) == .orderedAscending
        case (.some, .none): true
        case (.none, .some): false
        default: byName(lhs, rhs)
        }
    }
}

private nonisolated extension MoodleMember {
    func matches(_ needle: String, department: MoodleMemberDepartments.Name?) -> Bool {
        [name, studentId, department?.short].contains { $0?.localizedStandardContains(needle) == true }
    }
}

struct MoodleMembersView: View {
    let store: MoodleCourseStore
    let policy: VisualStylePolicy
    let open: (MoodleCourseRoute) -> Void

    @State private var query = ""
    @Default(.pinMyselfInCourseMembers) private var pinsMyself
    @Default(.guessDepartmentsInCourseMembers) private var guessesDepartments
    @AccountDefault(.schoolDepartment) private var schoolDepartment
    @FocusState private var isSearchFocused: Bool
    #if os(iOS)
    @State private var search = SearchReveal()
    #endif

    enum Content {
        case firstLoad(failure: (any Error)?)
        case sections([MoodleMemberSection])
        case noMatches(query: String)

        init(
            list: MoodleMemberList?, isRefreshing: Bool, failure: (any Error)?, query: String, pinsMyself: Bool = false,
            departments: MoodleMemberDepartments = MoodleMemberDepartments()
        ) {
            guard let list else {
                self = .firstLoad(failure: isRefreshing ? nil : failure)
                return
            }
            let sections = MoodleMemberSection.sections(
                of: list.members, matching: query, pinning: pinsMyself ? list.ownId : nil, departments: departments
            )
            let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
            self = sections.isEmpty && !needle.isEmpty ? .noMatches(query: needle) : .sections(sections)
        }

        var hasList: Bool {
            if case .firstLoad = self { false } else { true }
        }
    }

    var body: some View {
        let departments = MoodleMemberDepartments(
            ownId: store.members.value?.ownId, ownSchoolName: schoolDepartment?.name, showsGuesses: guessesDepartments
        )
        let content = Content(
            list: store.members.value, isRefreshing: store.members.isRefreshing,
            failure: store.members.failure, query: query, pinsMyself: pinsMyself, departments: departments
        )
        List {
            if content.hasList { searchRow }
            switch content {
            case .firstLoad(let failure):
                MoodleFirstLoadView(failure: failure, layout: .rows(leading: true), retry: { await store.refreshMembers() })
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets())
            case .sections(let sections):
                // Each member is a row of the list, so only the rows on screen ask for their pictures.
                ForEach(sections) { section in
                    MoodleMemberSectionHeader(section: section)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(rowInsets(top: TigerDuckTheme.Spacing.xs, bottom: 0))
                    ForEach(Array(section.members.enumerated()), id: \.element.id) { index, member in
                        let isLast = index == section.members.count - 1
                        MoodleMemberListRow(
                            store: store, member: member, department: departments.name(of: member)?.short, policy: policy,
                            isFirst: index == 0, isLast: isLast
                        ) {
                            open(.member(member))
                        }
                        .revealsAfterLoading()
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(rowInsets(top: 0, bottom: 0))
                    }
                    // After rows move, a List sizes a row that stayed only a frame later, so space that
                    // depends on a member's place goes in a row of its own, which stays last.
                    Color.clear
                        .frame(height: TigerDuckTheme.Spacing.xs)
                        .accessibilityHidden(true)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets())
                }
            case .noMatches(let needle):
                ContentUnavailableView.search(text: needle)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        .background(Color.backgroundPrimary)
        #if os(iOS)
        .pullToRevealSearch(search, isActive: isSearchFocused || !query.isEmpty)
        #endif
        .moodleRefreshFailureNote(store.members, hasContent: store.members.value != nil)
        .moodleListChrome(
            title: String(localized: "course_detail_members_label"),
            page: .participants(courseId: store.courseId),
            load: store.members.load,
            refresh: { await store.refreshMembers() }
        ) {
            #if os(iOS)
            Section {
                PageMenuToggle(row: .pinMyself, systemImage: "pin", isOn: $pinsMyself)
                PageMenuToggle(row: .guessDepartments, systemImage: "graduationcap", isOn: $guessesDepartments)
            }
            #endif
        }
        .moodleAutoRefresh(every: store.members.ttl, fetchedAt: { store.membersFetchedAt }) {
            await store.refreshMembers()
        }
    }

    private var rowInsets: EdgeInsets {
        rowInsets(top: TigerDuckTheme.Spacing.xs, bottom: TigerDuckTheme.Spacing.xs)
    }

    private func rowInsets(top: CGFloat, bottom: CGFloat) -> EdgeInsets {
        EdgeInsets(top: top, leading: TigerDuckTheme.Spacing.lg, bottom: bottom, trailing: TigerDuckTheme.Spacing.lg)
    }

    private var searchRow: some View {
        SearchField(text: $query, prompt: String(localized: "action_search"), isFocused: $isSearchFocused)
            #if os(iOS)
            .revealed(by: search)
            #endif
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(rowInsets)
    }
}

private struct MoodleMemberSectionHeader: View {
    let section: MoodleMemberSection

    var body: some View {
        HStack {
            Text(section.placement.title)
                .font(.footnote.weight(.semibold))
            Spacer()
            Text(section.members.count, format: .number)
                .font(.footnote)
                .monospacedDigit()
        }
        .foregroundStyle(Color.textSecondary)
        .padding(.horizontal, TigerDuckTheme.Spacing.xs)
        .padding(.vertical, TigerDuckTheme.Spacing.sm)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(section.placement.title)
        .accessibilityValue(section.members.count.formatted())
        .accessibilityAddTraits(.isHeader)
    }
}

private struct MoodleMemberListRow: View {
    let store: MoodleCourseStore
    let member: MoodleMember
    let department: String?
    let policy: VisualStylePolicy
    let isFirst: Bool
    let isLast: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            MoodleMemberRow(
                member: member,
                picture: member.pictureURL.flatMap { store.pictures[$0] },
                isMe: member.id == store.members.value?.ownId,
                department: department
            )
        }
        .buttonStyle(.plain)
        .presetCardRow(policy: policy, isFirst: isFirst, isLast: isLast)
        .overlay(alignment: .bottom) {
            if !isLast {
                Divider().padding(.leading, MoodleMemberRow.textInset)
            }
        }
        .task(id: member.pictureURL) { await store.loadPicture(of: member) }
    }
}

struct MoodleMemberRow: View {
    let member: MoodleMember
    let picture: CGImage?
    var isMe = false
    var department: String? = nil

    static let textInset: CGFloat = TigerDuckTheme.Spacing.lg + avatarSize + TigerDuckTheme.Spacing.md
    private static let avatarSize: CGFloat = 36

    var body: some View {
        HStack(spacing: TigerDuckTheme.Spacing.md) {
            PersonAvatar(name: member.name, studentId: member.studentIdInName, size: Self.avatarSize, picture: picture)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: TigerDuckTheme.Spacing.xs) {
                    Text(member.name)
                        .font(TigerDuckTheme.Typography.body)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                    if isMe { meTag }
                }
                if let studentId = member.studentId {
                    subline(studentId)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ButtonDisclosureIndicator()
        }
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        .padding(.vertical, TigerDuckTheme.Spacing.sm)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isMe ? "\(member.name), \(String(localized: "course_member_me"))" : member.name)
        .accessibilityValue([member.studentId, department].compactMap(\.self).joined(separator: ", "))
    }

    private var meTag: some View {
        TintBadge(text: String(localized: "course_member_me"), tint: .tint)
            .fixedSize()
            .layoutPriority(1)
    }

    private func subline(_ studentId: String) -> some View {
        HStack(spacing: 0) {
            Text(studentId)
                .monospacedDigit()
                .fixedSize()
                .layoutPriority(1)
            if let department {
                Text(verbatim: " · \(department)")
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .font(TigerDuckTheme.Typography.caption)
        .foregroundStyle(Color.textSecondary)
    }
}
