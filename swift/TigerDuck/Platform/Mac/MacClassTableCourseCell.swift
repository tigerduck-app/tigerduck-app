#if os(macOS)
import SwiftUI
import Defaults

struct MacClassTableCourseCell: View {
    let viewModel: ClassTableViewModel
    let course: CourseStore.Course
    var roomHint: String? = nil
    var showsRooms = false
    var meeting: CourseTimeSlot? = nil

    @Default(.outlineRequiredCourses) private var outlineRequiredCourses

    private var isViewingCurrentSemester: Bool {
        viewModel.currentSemester == SchoolTerms.current
    }

    private static let ignoredMarkSize: CGFloat = 11

    var body: some View {
        let color = TigerDuckTheme.courseColor(for: course.courseNo)
        let ignored = viewModel.editor.ignoresAssignments(of: course.courseNo)
        return VStack(alignment: .leading, spacing: 3) {
            CourseName(course.displayName, isAssessment: meeting?.assessment != nil)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
            if !course.instructor.isEmpty {
                Text(course.instructor)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let line = CourseRoomHint.roomLine(meeting: meeting, hint: roomHint, showsRooms: showsRooms) {
                (line.isChanged ? Text.changedRoom(line.room) : Text(line.room).foregroundStyle(.secondary))
                    .font(.caption2)
                    .lineLimit(1)
                    .padding(.trailing, ignored ? Self.ignoredMarkSize + 6 : 0)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color.opacity(0.4))
            }
        )
        .overlay {
            let edge = RoundedRectangle(cornerRadius: 8, style: .continuous)
            if outlineRequiredCourses, course.isRequired {
                edge.strokeBorder(color, lineWidth: 1)
            } else {
                edge.stroke(color.opacity(0.6), lineWidth: 0.5)
            }
        }
        .ignoredAssignmentsBadge(show: ignored, iconSize: Self.ignoredMarkSize, padding: 8)
        .contentShape(Rectangle())
        .appContextMenu(isEnabled: viewModel.shownPerson == nil) { menu(ignored: ignored) }
    }

    private func menu(ignored: Bool) -> [ContextMenuSection] {
        let editor = viewModel.editor
        let term = viewModel.currentSemester
        let recolor = ContextMenuRow(String(localized: "course_color_picker_title"), systemImage: "paintpalette") {
            editor.startRecolor(course)
        }
        guard isViewingCurrentSemester else { return [ContextMenuSection(rows: [recolor])] }
        let ignore = ignored
            ? ContextMenuRow(String(localized: "class_table_ignore_assignments_undo"), systemImage: "arrow.uturn.backward") {
                editor.setIgnoresAssignments(false, for: course, shownIn: term)
            }
            : ContextMenuRow(String(localized: "class_table_ignore_assignments"), systemImage: "archivebox") {
                editor.setIgnoresAssignments(true, for: course, shownIn: term)
            }
        return [
            ContextMenuSection(rows: [
                ContextMenuRow(String(localized: "class_table_rename_title"), systemImage: "pencil") { editor.startRename(course) },
                recolor,
                ignore,
            ]),
            ContextMenuSection(rows: [
                ContextMenuRow(String(localized: "class_table_delete"), systemImage: "trash", isDestructive: true) {
                    editor.deleteCourse(course, shownIn: term)
                },
            ]),
        ]
    }
}
#endif
