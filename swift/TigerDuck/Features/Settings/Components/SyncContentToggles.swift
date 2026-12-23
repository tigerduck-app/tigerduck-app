import Defaults
import SwiftUI

struct SyncContentToggles: View {
    let question: SyncOffQuestion
    let signIn: SignIn
    var stopping: (SyncSwitch) -> [String] = { _ in [] }
    let set: (SyncSwitch, Bool) -> Void
    @Default(.syncCourses) private var courses
    @Default(.syncCourseColors) private var courseColors
    @Default(.syncCourseNames) private var courseNames
    @Default(.syncAssignments) private var assignments

    var body: some View {
        toggle(.courses, stored: $courses)
            .disabled(question.isSending)
        if courses {
            ForEach(SyncSwitch.underCourses, id: \.self) { toggle($0, stored: stored($0)) }
        }
    }

    private func stored(_ sync: SyncSwitch) -> Binding<Bool> {
        switch sync {
        case .courseColors: $courseColors
        case .courseNames: $courseNames
        default: $assignments
        }
    }

    private func toggle(_ sync: SyncSwitch, stored: Binding<Bool>) -> some View {
        let choice = Binding(get: { stored.wrappedValue }, set: { set(sync, $0) })
        return SyncContentRow(
            name: String(localized: sync.nameKey), branch: sync == .courses ? nil : TreeBranch(isLast: sync == SyncSwitch.underCourses.last),
            isOn: question.binding(sync, choice, for: signIn, stopping: stopping(sync))
        )
    }
}

private struct SyncContentRow: View {
    let name: String
    let branch: TreeBranch?
    @Binding var isOn: Bool

    #if os(macOS)
    var body: some View {
        Toggle(name, isOn: $isOn)
            .padding(.leading, branch == nil ? 0 : 16)
    }
    #else
    @Environment(\.defaultMinListRowHeight) private var minRowHeight
    private static let inset: CGFloat = 20

    var body: some View {
        HStack(spacing: 0) {
            branch?.frame(width: TreeBranch.width)
            Toggle(name, isOn: $isOn)
                .padding(.vertical, 8)
        }
        .frame(minHeight: minRowHeight)
        .listRowInsets(EdgeInsets(top: 0, leading: Self.inset, bottom: 0, trailing: Self.inset))
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + (branch == nil ? 0 : TreeBranch.width) }
        .settingsItem(name)
    }
    #endif
}

/// The line from the switch above down to a row that hangs on it.
private struct TreeBranch: View {
    let isLast: Bool
    static let width: CGFloat = 26

    var body: some View {
        Line(isLast: isLast)
            .stroke(.tertiary, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            .accessibilityHidden(true)
    }

    private struct Line: Shape {
        let isLast: Bool

        func path(in rect: CGRect) -> Path {
            let x = rect.minX + 6, turn: CGFloat = 5
            return Path { path in
                path.move(to: CGPoint(x: x, y: rect.minY))
                path.addLine(to: CGPoint(x: x, y: rect.midY - turn))
                path.addQuadCurve(to: CGPoint(x: x + turn, y: rect.midY), control: CGPoint(x: x, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.maxX - 7, y: rect.midY))
                guard !isLast else { return }
                path.move(to: CGPoint(x: x, y: rect.midY - turn))
                path.addLine(to: CGPoint(x: x, y: rect.maxY))
            }
        }
    }
}
