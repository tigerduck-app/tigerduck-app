import Foundation
import Observation

/// Why the TigerDuck Web sign-in page opens.
enum WebLoginRequest: Equatable {
    /// A sign-in link: opened from the Camera or another app, or read by the class table's scanner.
    case link(WebLoginLink)
    /// Settings › TigerSync's row: the scanner, for the browser's QR code.
    case scan
    #if DEBUG
    /// Settings › Developer: the page over a made-up answer, which sends nothing.
    case preview(WebLoginSample)
    #endif
}

/// Where every way into the sign-in page hands its request, for the page's host to take once it
/// may show the page: a link can come before onboarding has ended. In memory only, so the code it
/// may hold is never written anywhere. A newer request replaces one not yet taken.
@MainActor
@Observable
final class WebLoginRequests {
    private(set) var pending: WebLoginRequest?

    func open(_ link: WebLoginLink) { pending = .link(link) }

    func scan() { pending = .scan }

    #if DEBUG
    func preview(_ sample: WebLoginSample) { pending = .preview(sample) }
    #endif

    /// The pending request, which is then gone.
    func take() -> WebLoginRequest? {
        defer { pending = nil }
        return pending
    }
}

/// The sign-in page a window shows, in place of the one before unless a pairing is on that one: then
/// the request waits, the page says so, and it opens once the student closes that page, so a
/// decision always goes to the number it was made on. The newest request wins: one that waited is
/// dropped once a newer one is shown or waits instead. The page's own request again, as a link
/// opened twice, is that page and opens nothing more.
@MainActor
@Observable
final class WebLoginPages {
    private(set) var shown: WebLoginModel?
    @ObservationIgnored private var shownRequest: WebLoginRequest?
    @ObservationIgnored private var waiting: WebLoginRequest?
    @ObservationIgnored private let makeModel: (WebLoginRequest) -> WebLoginModel?

    init(makeModel: @escaping (WebLoginRequest) -> WebLoginModel?) {
        self.makeModel = makeModel
    }

    func open(_ request: WebLoginRequest) {
        if let shown {
            if request == shownRequest { return }
            if shown.holdsPairing {
                waiting = request
                shown.newerRequestWaiting()
                return
            }
        }
        waiting = nil
        show(request)
    }

    /// The student closed the page: a request that waited for it opens now.
    func end() {
        dismiss()
        guard let next = waiting else { return }
        waiting = nil
        show(next)
    }

    private func show(_ request: WebLoginRequest) {
        dismiss()
        guard let model = makeModel(request) else { return }
        shownRequest = request
        shown = model
    }

    private func dismiss() {
        shown?.close()
        shown = nil
        shownRequest = nil
    }
}
