import SwiftUI

struct PenPalBlockedView: View {
    @State var model: PenPalBlocks
    @State private var failureKey: LocalizedStringResource?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        List(model.blocks ?? []) { block in
            typeSize.rowLayout {
                PenPalAvatar(name: block.name, studentId: block.studentId, moodleUserId: nil)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: block.name ?? block.studentId)
                    if block.name != nil {
                        Text(verbatim: block.studentId).font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .frame(maxWidth: .infinity, alignment: .leading)
                PenPalRowButton(titleKey: "pen_pal_unblock") { Task { failureKey = await model.unblock(block)?.titleKey } }
                    .disabled(model.unblocking.contains(block.id))
            }
        }
        .overlay {
            if model.blocks?.isEmpty == true {
                EmptyStateView(icon: "hand.raised", title: String(localized: "pen_pal_blocked_empty"))
            } else if model.blocks == nil, model.hasFailed {
                EmptyStateView(icon: "wifi.slash", title: String(localized: "error_network_unavailable"))
            } else if model.blocks == nil {
                ProgressView()
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: .systemGroupedBackground))
        .pageHeading(String(localized: "pen_pal_blocked_title"))
        .task { await model.load() }
        .penPalFailure($failureKey)
    }
}
