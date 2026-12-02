import SwiftUI

extension Shape {
    func innerOutline(_ color: Color) -> some View {
        stroke(color, lineWidth: 2).clipShape(self)
    }
}

struct TimetableCellMetrics {
    let cellHeight: CGFloat
    let rowSpacing: CGFloat
    let courseNameSize: CGFloat
    let badgeIconSize: CGFloat

    var roomHintSize: CGFloat { courseNameSize * 0.85 }

    func height(spanning periods: Int) -> CGFloat {
        CGFloat(periods) * cellHeight + CGFloat(periods - 1) * rowSpacing
    }
}

extension View {
    func timetableBlockName(
        metrics: TimetableCellMetrics, policy: VisualStylePolicy, lineLimit: Int, isCancelled: Bool = false
    ) -> some View {
        font(.system(size: metrics.courseNameSize, weight: policy.classTableCourseNameWeight))
            .strikethrough(isCancelled)
            .foregroundStyle(policy.classTableCourseTextColor.opacity(isCancelled ? 0.45 : 1))
            .lineLimit(lineLimit)
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(.center)
            .padding(2)
    }

    func timetableBlockRoom(metrics: TimetableCellMetrics, policy: VisualStylePolicy) -> some View {
        font(.system(size: metrics.roomHintSize))
            .foregroundStyle(policy.classTableCourseSecondaryTextColor)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

enum TimetableCourseMenu {
    /// A conflict menu titles each course's group; UIKit draws an inline group's title alone and
    /// drops any image on it, so the course's color dot goes on its recolor row instead.
    static func rows(
        _ course: CourseStore.Course, editor: ClassTableEditor, showsColorDot: Bool = false
    ) -> [ContextMenuRow] {
        var rows = [
            ContextMenuRow(String(localized: "class_table_rename_title"), systemImage: "pencil") { editor.startRename(course) },
        ]
        if showsColorDot {
            rows.append(ContextMenuRow(String(localized: "class_table_pick_color"), icon: .dot(course.color)) {
                editor.startRecolor(course)
            })
        } else {
            rows.append(ContextMenuRow(String(localized: "course_color_picker_title"), systemImage: "paintpalette") {
                editor.startRecolor(course)
            })
        }
        if editor.offersIgnoreAssignments {
            rows.append(ignoreRow(course, editor: editor))
        }
        rows.append(ContextMenuRow(String(localized: "class_table_delete"), systemImage: "trash", isDestructive: true) {
            editor.deleteCourse(course)
        })
        // A menu can stay open while the table moves to another term, and the editor acts on the
        // term it shows.
        let term = editor.owner?.currentSemester
        return rows.map { row in
            ContextMenuRow(row.title, icon: row.icon, isDestructive: row.isDestructive) {
                if editor.owner?.currentSemester == term { row.perform() }
            }
        }
    }

    private static func ignoreRow(_ course: CourseStore.Course, editor: ClassTableEditor) -> ContextMenuRow {
        if editor.ignoresAssignments(of: course.courseNo) {
            return ContextMenuRow(String(localized: "class_table_ignore_assignments_undo"), systemImage: "arrow.uturn.backward") {
                editor.setIgnoresAssignments(false, for: course)
            }
        }
        return ContextMenuRow(String(localized: "class_table_ignore_assignments"), systemImage: "archivebox") {
            editor.setIgnoresAssignments(true, for: course)
        }
    }
}
