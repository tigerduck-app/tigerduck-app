import SwiftUI

/// Lets the student pick a grade for a course whose own has yet to come; any other course shows its label alone.
struct ManualGradeMenu<Label: View>: View {
    let course: CourseGrade
    let pick: (ManualGrade?) -> Void
    var showsIndicator = true
    @ViewBuilder let label: () -> Label

    var body: some View {
        if course.status == .pending {
            Menu {
                Picker(String(localized: "desktop_score_grade_column"), selection: Binding(get: { course.manualGrade }, set: pick)) {
                    Text(String(localized: "score_grade_pending")).tag(ManualGrade?.none)
                    ForEach(ManualGrade.allCases, id: \.self) { Text(verbatim: $0.label).tag(Optional($0)) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: TigerDuckTheme.Spacing.xs) {
                    label()
                    if showsIndicator {
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(course.name), \(String(localized: "desktop_score_grade_column"))")
            .accessibilityValue(
                [String(localized: "score_grade_pending"), course.manualGrade?.label].compactMap(\.self).joined(separator: ", ")
            )
        } else {
            label()
        }
    }
}
