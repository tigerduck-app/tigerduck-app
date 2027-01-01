#if os(iOS)
import SwiftUI

struct MailRowActionsSheet: View {
    let row: MailListRow
    let groups: [[MailRowAction]]
    let composing: MailComposeMode?
    let onAction: (MailRowAction) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 0) {
            header
            List {
                Section {
                    tiles
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
                ForEach(groups, id: \.self) { group in
                    Section { ForEach(group, id: \.self, content: item) }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(TigerDuckTheme.Spacing.lg)
            .contentMargins(.top, TigerDuckTheme.Spacing.sm, for: .scrollContent)
            .scrollContentBackground(.hidden)
        }
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.hidden)
    }

    private var header: some View {
        HStack(spacing: TigerDuckTheme.Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(MailRowView.sender(of: row.summary))
                    .font(TigerDuckTheme.Typography.headline)
                    .foregroundStyle(Color.textPrimary)
                Text(MailRowView.subject(of: row.summary))
                    .font(.subheadline)
                    .foregroundStyle(Color.textSecondary)
            }
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            SheetCloseButton()
        }
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        .padding(.vertical, TigerDuckTheme.Spacing.lg)
    }

    private var tiles: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: TigerDuckTheme.Spacing.sm))
            : AnyLayout(HStackLayout(spacing: TigerDuckTheme.Spacing.sm))
        return layout {
            ForEach(MailRowAction.composeModes, id: \.self) { mode in tile(.compose(mode), loading: composing == mode) }
            tile(.trash, loading: false)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tile(_ action: MailRowAction, loading: Bool) -> some View {
        Button { onAction(action) } label: {
            VStack(spacing: TigerDuckTheme.Spacing.xs) {
                if loading {
                    ProgressView()
                } else {
                    Image(systemName: action.icon(for: row.summary))
                        .symbolVariant(action == .trash ? .none : .fill)
                        .font(.title2)
                        .accessibilityHidden(true)
                }
                Text(action.title(for: row.summary))
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(action == .trash ? Color.red : Color.textPrimary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, TigerDuckTheme.Spacing.md)
            .padding(.horizontal, TigerDuckTheme.Spacing.xs)
            .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: Self.groupRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(composing != nil)
    }

    /// The corner of the system's inset groups.
    private static var groupRadius: CGFloat {
        if #available(iOS 26, *) { 26 } else { 10 }
    }

    private func item(_ action: MailRowAction) -> some View {
        Button { onAction(action) } label: {
            HStack(spacing: TigerDuckTheme.Spacing.md) {
                Text(action.title(for: row.summary))
                Spacer(minLength: 0)
                Image(systemName: action.icon(for: row.summary))
                    .font(.title3)
                    .frame(minWidth: 28)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.textPrimary)
        }
        .listRowBackground(Rectangle().fill(.fill.tertiary))
        .disabled(composing != nil)
    }
}

struct MailRowActionsPresenter: ViewModifier {
    let list: MailListViewModel
    @Bindable var actions: MailRowActions
    @Binding var compose: MailComposeContext?

    func body(content: Content) -> some View {
        let signIn = list.account.currentSignIn
        content
            .sheet(item: Binding(get: { actions.sheet.value }, set: { actions.sheet.set($0, for: signIn) }),
                   onDismiss: runAfterSheet) { sheet in
                MailRowActionsSheet(
                    row: sheet.row, groups: MailRowAction.groups(canFlag: list.canFlag(sheet.row.folder)), composing: actions.composing
                ) { choose($0, on: sheet) }
            }
            .sheet(item: $actions.moving) { model in
                MailMoveSheet(viewModel: model, otherFolders: list.otherFolders, onMove: { folder in
                    actions.moving = nil
                    Task { await actions.move(model, to: folder, in: list) }
                }, onCancel: { actions.moving = nil })
            }
            .confirmationDialog(String(localized: "school_mail_delete_forever_title"), isPresented: Binding(
                get: { actions.deletingForever != nil }, set: { if !$0 { actions.deletingForever = nil } }
            ), titleVisibility: .visible, presenting: actions.deletingForever) { model in
                Button(String(localized: "school_mail_delete"), role: .destructive) {
                    Task { await actions.deleteForever(model, in: list) }
                }
            } message: { _ in
                Text(String(localized: "school_mail_delete_forever_message"))
            }
    }

    private func runAfterSheet() {
        let next = actions.afterSheet
        actions.afterSheet = nil
        next?()
    }

    private func choose(_ action: MailRowAction, on sheet: MailRowActions.Sheet) {
        guard case .compose(let mode) = action else {
            actions.afterSheet = { actions.perform(action, on: sheet.row, in: list, for: sheet.signIn) }
            actions.sheet.set(nil, for: sheet.signIn)
            return
        }
        Task {
            let context = await actions.compose(mode, row: sheet.row, in: list, for: sheet.signIn)
            guard actions.sheet.value?.id == sheet.id else { return }
            actions.afterSheet = { compose = context }
            actions.sheet.set(nil, for: sheet.signIn)
        }
    }
}
#endif
