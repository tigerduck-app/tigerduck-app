import SwiftUI

struct PenPalCodeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.requestClassTableImport) private var requestImport
    @Environment(\.hostWindow) private var hostWindow
    let model: PenPalCodeModel

    private static let codeSide: CGFloat = 260
    /// Level H restores 30% of a symbol; the icon and its margin cover under 7% of it.
    private static let iconShare: CGFloat = 0.22
    static let openingDetent = PresentationDetent.height(460)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: TigerDuckTheme.Spacing.md) {
                    code
                        .frame(width: Self.codeSide, height: Self.codeSide)
                    if let owner = model.owner {
                        Text(verbatim: owner.label)
                            .font(TigerDuckTheme.Typography.body)
                            .foregroundStyle(Color.textPrimary)
                            .multilineTextAlignment(.center)
                    }
                    if let expiresAt = model.code?.expiresAt {
                        PenPalCodeTime(expiresAt: expiresAt)
                    }
                }
                .padding(.vertical, TigerDuckTheme.Spacing.lg)
                .padding(.horizontal, TigerDuckTheme.Spacing.md)
                .frame(maxWidth: .infinity)
            }
            .background(Color.backgroundPrimary)
            .navigationTitle(String(localized: "class_table_share"))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        // The root presents the scanner, and only once this sheet is gone.
                        hostWindow.closePresentations { if $0 { requestImport() } }
                    } label: {
                        Label(String(localized: "action_scan"), systemImage: "qrcode.viewfinder")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    CopyLinkButton(link: model.code?.link)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "action_done")) { dismiss() }
                }
            }
        }
        .task {
            while !Task.isCancelled {
                await model.poll()
                try? await AppClock.sleep(until: ContinuousClock.now + .seconds(2))
            }
        }
        .onDisappear { model.close() }
        .penPalPrompts(prompt) { answer in
            switch answer {
            case .accept: Task { await model.accept() }
            case .refuse: Task { await model.refuse() }
            case .name(let nickname):
                Task { await model.name(nickname) }
                dismiss()
            case .syncSettingsClosed where model.mayPairNow: model.failure = nil
            case .syncSettingsClosed, .dismissed(.needsSync), .dismissed(.limit), .dismissed(.demo): dismiss()
            case .dismissed: model.failure = nil
            case .invite, .cancel: break
            }
        }
    }

    private var prompt: PenPalPrompt? {
        if let paired = model.paired { return .paired(paired) }
        if let failure = model.failure, failure != .unreachable { return .failed(failure) }
        return model.asker.map { .asked($0) }
    }

    @ViewBuilder
    private var code: some View {
        if let link = model.code?.link, let image = ClassTableShareQRCode.image(for: link, correctionLevel: "H") {
            Image(image, scale: 1, label: Text(String(localized: "a11y_pen_pal_code_qr")))
                .resizable()
                .interpolation(.none)
                .clipShape(RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.sm, style: .continuous))
                .overlay {
                    (AppIcon.primary() ?? .tigerDuck).preview
                        .resizable()
                        .aspectRatio(1, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: Self.codeSide * Self.iconShare * 0.22, style: .continuous))
                        .padding(4)
                        .background(.white, in: RoundedRectangle(cornerRadius: Self.codeSide * Self.iconShare * 0.26, style: .continuous))
                        .frame(width: Self.codeSide * Self.iconShare, height: Self.codeSide * Self.iconShare)
                        .accessibilityHidden(true)
                }
        } else if model.failure == .unreachable {
            Text(String(localized: "error_network_unavailable"))
                .font(TigerDuckTheme.Typography.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        } else {
            ProgressView()
        }
    }
}

private struct PenPalCodeTime: View {
    let expiresAt: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = max(0, Int(expiresAt.timeIntervalSince(context.date).rounded(.up)))
            Label {
                Text(verbatim: String(format: "%d:%02d", left / 60, left % 60)).monospacedDigit()
            } icon: {
                Image(systemName: "clock").accessibilityLabel(Text(String(localized: "a11y_pen_pal_code_time")))
            }
            .font(TigerDuckTheme.Typography.body)
            .foregroundStyle(.secondary)
        }
    }
}

extension View {
    func penPalCodeSheet(model: Binding<PenPalCodeModel?>, signIn: SignIn) -> some View {
        sheet(item: model) { model in
            PenPalCodeSheet(model: model)
                .presentationDetents([PenPalCodeSheet.openingDetent, .large])
        }
        .onChange(of: signIn) { model.wrappedValue = nil }
    }
}
