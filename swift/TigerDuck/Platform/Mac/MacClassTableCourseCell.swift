#if os(macOS)
import SwiftUI

struct MacClassTableCourseCell: View {
    let viewModel: ClassTableViewModel
    let course: CourseStore.Course
    var roomHint: String? = nil
    var showsRooms = false
    var meeting: CourseTimeSlot? = nil

    private var outlineRequiredCourses: Bool { ScheduleDisplay.shared.isOn(.outlineRequired) }

    private var isViewingCurrentSemester: Bool {
        viewModel.currentSemester == SchoolTerms.current
    }

    private static let ignoredMarkSize: CGFloat = 11

    var body: some View {
        let color = course.color
        let ignored = !course.isWithdrawn && viewModel.editor.ignoresAssignments(of: course.courseNo)
        return VStack(alignment: .leading, spacing: 3) {
            CourseName(course.displayName, isAssessment: meeting?.assessment != nil)
                .font(.callout.weight(.semibold))
                .foregroundStyle(course.isWithdrawn ? .secondary : .primary)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
            if !course.instructor.isEmpty {
                Text(course.instructor)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if course.isWithdrawn {
                Text(String(localized: "score_grade_withdrew"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(TigerDuckTheme.Tint.red)
            } else if let line = CourseRoomHint.roomLine(meeting: meeting, hint: roomHint, showsRooms: showsRooms) {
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
        let delete = ContextMenuRow(String(localized: "class_table_delete"), systemImage: "trash", isDestructive: true) {
            editor.startDelete(course, shownIn: term)
        }
        guard !course.isWithdrawn else { return [ContextMenuSection(rows: [delete])] }
        let recolor = ContextMenuRow(String(localized: "course_color_picker_title"), systemImage: "paintpalette") {
            editor.startRecolor(course)
        }
        guard isViewingCurrentSemester else { return [ContextMenuSection(rows: [recolor])] }
        let ignore = ignored
            ? ContextMenuRow(String(localized: "assignment_ignore_course_undo"), systemImage: "eye") {
                editor.setIgnoresAssignments(false, for: course, shownIn: term)
            }
            : ContextMenuRow(String(localized: "assignment_ignore_course"), systemImage: "eye.slash") {
                editor.setIgnoresAssignments(true, for: course, shownIn: term)
            }
        return [
            ContextMenuSection(rows: [
                ContextMenuRow(String(localized: "class_table_rename_title"), systemImage: "pencil") { editor.startRename(course) },
                recolor,
                ignore,
            ]),
            ContextMenuSection(rows: [delete]),
        ]
    }
}
#endif
