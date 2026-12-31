import Photos
import SwiftUI

extension RoundedQRCode {
    /// Level H restores 30% of a symbol; the middle left out for the icon covers under 7% of it.
    init?(penPalLink link: String) {
        self.init(link, correctionLevel: "H", emptyMiddle: 0.24)
    }
}

/// A pairing link's QR code with the app's icon in the middle, on the white a scanner needs around it.
struct PenPalCodeCard: View {
    let code: RoundedQRCode
    let side: CGFloat
    /// The card once drawn, which a screen that can shows brighter than white.
    var brightCard: UIImage?
    var castsShadow = false

    var body: some View {
        let iconSide = code.middleSide(ofCode: side)
        code.path(side: side)
            .fill(.black)
            .frame(width: side, height: side)
            .padding(side * RoundedQRCode.cardMargin)
            .background {
                RoundedRectangle(cornerRadius: side * RoundedQRCode.cardCorner, style: .continuous)
                    .fill(.white)
                    .shadow(color: .black.opacity(castsShadow ? 0.12 : 0), radius: 24, y: 10)
            }
            .overlay { if let brightCard { HDRQRCodeImage(image: brightCard) } }
            .overlay {
                (AppIcon.primary() ?? .tigerDuck).preview
                    .resizable()
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: iconSide * 0.23, style: .continuous))
                    .frame(width: iconSide, height: iconSide)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("a11y_pen_pal_code_qr"))
            .accessibilityAddTraits(.isImage)
    }
}

/// The code while there is one, or why there is none yet.
struct PenPalCode: View {
    let model: PenPalLinkModel
    let side: CGFloat
    var castsShadow = false

    @State private var bright: (link: String, card: UIImage)?

    var body: some View {
        Group {
            if let link = model.link, let code = RoundedQRCode(penPalLink: link) {
                PenPalCodeCard(code: code, side: side, brightCard: bright?.link == link ? bright?.card : nil, castsShadow: castsShadow)
                    .task(id: link) { bright = (link, await Task.detached(priority: .userInitiated) { code.card() }.value) }
            } else {
                Group {
                    if model.failure?.mayPassByItself == true, let failure = model.failure {
                        Text(failure.titleKey).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    } else {
                        ProgressView()
                    }
                }
                .frame(width: side, height: side)
            }
        }
        .brightensScreen(forCode: model.link != nil)
    }
}

struct PenPalCodePage: View {
    let model: PenPalLinkModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.hostWindow) private var hostWindow
    @Environment(\.requestClassTableImport) private var requestImport
    @Environment(\.openURL) private var openURL
    @State private var hasSaved = false
    @State private var saveFailure: PenPalCodePicture.SaveFailure?

    private static let side: CGFloat = 236

    var body: some View {
        NavigationStack {
            VStack(spacing: 26) {
                PenPalCode(model: model, side: Self.side, castsShadow: true)
                if let owner = model.owner {
                    PenPalCodeOwner(owner: owner, nameFont: .title.weight(.bold), idFont: .title3).minimumScaleFactor(0.4)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolbar { toolbar }
            .tint(.primary)
            .toolbarBackground(.hidden, for: .navigationBar, .bottomBar)
            .containerBackground(.clear, for: .navigation)
        }
        .toastHost()
        .presentationBackground(.ultraThinMaterial)
        .penPalLink(model)
        .alert(
            Text("pen_pal_code_save_failed"),
            isPresented: Binding(get: { saveFailure != nil }, set: { if !$0 { saveFailure = nil } }), presenting: saveFailure
        ) { failure in
            if failure == .notAllowed, let settings = URL(string: UIApplication.openSettingsURLString) {
                Button(String(localized: "action_go_to_settings")) { openURL(settings) }
                Button(String(localized: "action_cancel"), role: .cancel) {}
            } else {
                Button(String(localized: "action_got_it"), role: .cancel) {}
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { hostWindow.closePresentations { if $0 { requestImport() } } } label: {
                Label("a11y_pen_pal_scan_code", systemImage: "qrcode.viewfinder")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button { dismiss() } label: { Label("action_close", systemImage: "xmark") }
        }
        ToolbarItem(placement: .bottomBar) {
            Menu {
                CopyButton(text: model.linkToPaste ?? "", toast: "pen_pal_link_copied") { Label("pen_pal_link_copy", systemImage: "link") }
                if let url = model.linkToPaste.flatMap(URL.init) {
                    ShareLink(item: url) { Label("pen_pal_link_share", systemImage: "square.and.arrow.up") }
                }
            } label: { Label("pen_pal_link_share", systemImage: "square.and.arrow.up") }
                .menuOrder(.fixed)
                .disabled(model.link == nil)
        }
        ToolbarItem(placement: .bottomBar) { Spacer() }
        ToolbarItem(placement: .bottomBar) {
            Button { Task { await save() } } label: {
                Label(
                    hasSaved ? "pen_pal_code_saved" : "a11y_pen_pal_code_save", systemImage: hasSaved ? "checkmark" : "arrow.down.to.line"
                )
                .contentTransition(.symbolEffect(.replace))
            }
            .disabled(model.link == nil)
        }
    }

    private func save() async {
        saveFailure = await PenPalCodePicture.save(PenPalCodePicture.image(of: model))
        guard saveFailure == nil else { return }
        hasSaved = true
        AccessibilityNotification.Announcement(String(localized: "pen_pal_code_saved")).post()
        try? await AppClock.sleep(until: ContinuousClock.now + .seconds(2))
        hasSaved = false
    }
}

struct PenPalCodeOwner: View {
    let owner: PenPalStudent
    var nameFont = Font.headline
    var idFont = Font.subheadline

    var body: some View {
        VStack(spacing: 4) {
            if let name = owner.name { Text(verbatim: name).font(nameFont).multilineTextAlignment(.center) }
            Text(verbatim: owner.studentId).font(idFont).monospacedDigit().foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

@MainActor
enum PenPalCodePicture {
    static func image(of model: PenPalLinkModel) -> UIImage? {
        guard let code = model.link.flatMap(RoundedQRCode.init(penPalLink:)) else { return nil }
        let picture = VStack(spacing: 12) {
            PenPalCodeCard(code: code, side: 300)
            if let owner = model.owner { PenPalCodeOwner(owner: owner, nameFont: .title.weight(.bold), idFont: .title3) }
        }
        .padding(28)
        .background(.white)
        .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: picture)
        renderer.scale = 3
        renderer.isOpaque = true
        return renderer.uiImage
    }

    enum SaveFailure { case notAllowed, failed }

    static func save(_ image: UIImage?) async -> SaveFailure? {
        guard let png = image?.pngData() else { return .failed }
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else { return .notAllowed }
        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil)
            }
            return nil
        } catch {
            AppLogger.breadcrumb("pen pal code not saved: \(error)", category: "penPals")
            return .failed
        }
    }
}
