import SwiftUI

/// Asks before the link of `model` is reset, and says when it was not.
struct PenPalLinkReset: ViewModifier {
    @Binding var model: PenPalLinkModel?
    @State private var failureKey: LocalizedStringResource?

    func body(content: Content) -> some View {
        content
            .alert(
                Text("pen_pal_link_reset_confirm_title"),
                isPresented: Binding(get: { model != nil }, set: { if !$0 { model = nil } }), presenting: model
            ) { model in
                Button(String(localized: "pen_pal_link_reset_confirm"), role: .destructive) {
                    Task { failureKey = await model.reset()?.titleKey }
                }
                Button(String(localized: "action_cancel"), role: .cancel) {}
            } message: { _ in
                Text("pen_pal_link_reset_confirm_message")
            }
            .penPalFailure($failureKey)
    }
}

extension View {
    /// Reads the link a page shows, and closes the page over a reason that will not pass by itself.
    func penPalLink(_ model: PenPalLinkModel) -> some View {
        modifier(PenPalLinkLoading(model: model))
    }

    /// Shows the student's own code over the whole screen.
    func penPalCode(model: Binding<PenPalLinkModel?>, signIn: SignIn) -> some View {
        fullScreenCover(item: model) { PenPalCodePage(model: $0) }
            .onChange(of: signIn) { model.wrappedValue = nil }
    }
}

private struct PenPalLinkLoading: ViewModifier {
    let model: PenPalLinkModel
    @Environment(\.dismiss) private var dismiss
    @State private var reads = 0

    func body(content: Content) -> some View {
        content
            .task(id: reads) {
                await model.load()
                while model.link == nil, model.failure?.mayPassByItself == true {
                    guard (try? await AppClock.sleep(until: ContinuousClock.now + .seconds(5))) != nil else { return }
                    await model.load()
                }
            }
            .penPalPrompts(model.failure.flatMap { $0.mayPassByItself ? nil : .failed($0) }) { answer in
                if case .syncSettingsClosed = answer, model.mayPair { reads += 1 } else { dismiss() }
            }
    }
}
