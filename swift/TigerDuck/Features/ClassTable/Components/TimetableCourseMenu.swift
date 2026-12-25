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

/// How far a block fades when its class is cancelled or its club activity ignored, and a holiday's
/// day; a holiday's empty cells fade less, so the day still reads as part of the grid.
enum TimetableFade {
    static let fill = 0.4
    static let text = 0.45
    static let holiday = 0.45
    static let holidayEmptyCell = 0.75
}

extension View {
    func timetableBlockName(
        metrics: TimetableCellMetrics, policy: VisualStylePolicy, lineLimit: Int, isCancelled: Bool = false,
        isWithdrawn: Bool = false
    ) -> some View {
        let ink = isWithdrawn ? policy.classTableCourseSecondaryTextColor : policy.classTableCourseTextColor
        return
        font(.system(size: metrics.courseNameSize, weight: policy.classTableCourseNameWeight))
            .strikethrough(isCancelled)
            .foregroundStyle(isCancelled ? Color.textPrimary.opacity(TimetableFade.text) : ink)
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
        let term = editor.owner?.currentSemester
        let delete = ContextMenuRow(String(localized: "class_table_delete"), systemImage: "trash", isDestructive: true) {
            editor.startDelete(course, shownIn: term)
        }
        guard !course.isWithdrawn else { return [delete] }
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
            rows.append(ignoreRow(course, editor: editor, term: term))
        }
        return rows + [delete]
    }

    private static func ignoreRow(_ course: CourseStore.Course, editor: ClassTableEditor, term: String?) -> ContextMenuRow {
        if editor.ignoresAssignments(of: course.courseNo) {
            return ContextMenuRow(String(localized: "assignment_ignore_course_undo"), systemImage: "eye") {
                editor.setIgnoresAssignments(false, for: course, shownIn: term)
            }
        }
        return ContextMenuRow(String(localized: "assignment_ignore_course"), systemImage: "eye.slash") {
            editor.setIgnoresAssignments(true, for: course, shownIn: term)
        }
    }
}
