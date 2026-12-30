import SwiftUI

struct PenPalRow: View {
    let person: ImportedPerson
    let penPal: ImportedPerson.PenPal
    let isPaused: Bool
    let policy: VisualStylePolicy
    let open: () -> Void
    let rename: () -> Void
    let remove: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let shown = isPaused ? nil : PenPalClass(of: person, at: AppClock.now())
            Button(action: open) { card(shown) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: spoken(shown)))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, open)
                .accessibilityAction(named: Text("class_table_rename_title"), rename)
                // iOS 26 puts the row's swipe action on no accessibility element.
                .accessibilityAction(named: Text("pen_pal_end"), remove)
        }
    }

    private func spoken(_ shown: PenPalClass?) -> String {
        [person.nickname, isPaused ? PausedPenPalMark.spoken : nil, shown?.slot.title, shown?.time, shown?.slot.room]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private var lines: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: TigerDuckTheme.Spacing.sm))
    }

    private func card(_ shown: PenPalClass?) -> some View {
        HStack(spacing: TigerDuckTheme.Spacing.md) {
            PenPalAvatar(name: penPal.name, studentId: person.studentId ?? "", moodleUserId: penPal.moodleUserId, size: 48)
            VStack(alignment: .leading, spacing: 3) {
                lines {
                    Button(action: rename) {
                        Text(verbatim: person.nickname)
                            .font(.headline)
                            .foregroundStyle(Color.textPrimary)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let shown {
                        Text(verbatim: shown.time).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                            .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                    }
                }
                if let shown {
                    lines {
                        Text(verbatim: shown.slot.title)
                            .foregroundStyle(shown.progress == nil ? Color.textSecondary : Color.textPrimary)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(verbatim: shown.slot.room).foregroundStyle(.secondary)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 1).layoutPriority(1)
                    }
                    .font(.subheadline)
                } else if isPaused {
                    Label(PausedPenPalMark.spoken, systemImage: PausedPenPalMark.symbol)
                        .labelStyle(PausedLabelStyle())
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let shown, let progress = shown.progress {
                    Capsule().fill(shown.color.opacity(0.2))
                        .frame(height: 4)
                        .overlay(alignment: .leading) {
                            GeometryReader { Capsule().fill(shown.color).frame(width: $0.size.width * progress) }
                        }
                        .padding(.top, 5)
                }
            }
        }
        .cardPadding()
        .presetCard(policy: policy)
        .contentShape(.rect)
    }
}

private struct PausedLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            configuration.title
        }
    }
}
