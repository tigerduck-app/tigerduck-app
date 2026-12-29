import SwiftUI

struct InboxRow: View {
    let item: InboxItem
    /// The course's name as the class table shows it.
    let courseName: String
    let policy: VisualStylePolicy

    @Environment(\.dynamicTypeSize) private var typeSize

    private var titleLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: TigerDuckTheme.Spacing.sm))
    }

    private var subtitle: String {
        [String(localized: item.content.nameKey), courseName, item.detail ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: TigerDuckTheme.Spacing.md) {
            Image(systemName: item.content.icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(item.content.tint)
                .frame(width: 36, height: 36)
                .background(item.content.tint.opacity(TintBadge.fillOpacity), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs) {
                titleLayout {
                    Text(item.title)
                        .font(TigerDuckTheme.Typography.headline)
                        .fontWeight(item.isRead ? .regular : .semibold)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(item.date.moodleListDateString())
                        .font(TigerDuckTheme.Typography.caption)
                        .monospacedDigit()
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize()
                }
                HStack(spacing: TigerDuckTheme.Spacing.sm) {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if !item.isRead {
                        UnreadDot(size: 9).accessibilityLabel(Text("inbox_unread_label"))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardPadding()
        .presetCard(policy: policy)
        .accessibilityElement(children: .combine)
    }
}

private extension InboxItem.Content {
    var nameKey: LocalizedStringResource {
        switch self {
        case .announcement: "inbox_kind_announcement"
        case .assignment: "inbox_kind_assignment"
        case .graded: "inbox_kind_graded"
        case .termGrade: "inbox_kind_term_grade"
        }
    }

    var icon: String {
        switch self {
        case .announcement: "megaphone.fill"
        case .assignment: "book.fill"
        case .graded: "checkmark.seal.fill"
        case .termGrade: "graduationcap.fill"
        }
    }

    var tint: Color {
        switch self {
        case .announcement: TigerDuckTheme.Tint.blue
        case .assignment: TigerDuckTheme.Tint.orange
        case .graded: TigerDuckTheme.Tint.green
        case .termGrade: TigerDuckTheme.Tint.purple
        }
    }
}
