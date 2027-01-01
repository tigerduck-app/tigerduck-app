import SwiftUI
import CoreGraphics
import Combine
import WatchConnectivity

@MainActor
@Observable
final class LibraryQRViewModel {
    var qrImage: UIImage?
    var countdown: Int = 30
    var isLoading = false
    var error: Error?
    var username: String?
    var hasCredentials: Bool

    private static let backoffSchedule: [TimeInterval] = [60, 120, 300]
    private var consecutiveErrors = 0

    private var refreshTimer: Timer?
    private var countdownTimer: Timer?
    private var credentialsCancellable: AnyCancellable?

    private let store: WatchLibraryCredentialsStore

    init(store: WatchLibraryCredentialsStore? = nil) {
        let resolvedStore = store ?? WatchLibraryCredentialsStore.shared
        self.store = resolvedStore
        self.hasCredentials = resolvedStore.hasCredentials
        self.username = resolvedStore.currentUsername()

        self.credentialsCancellable = resolvedStore.$hasCredentials
            .receive(on: RunLoop.main)
            .sink { [weak self] newValue in
                guard let self else { return }
                let username = self.store.currentUsername()
                if !newValue || username != self.username {
                    self.qrImage = nil
                    self.renderedPayload = nil
                    self.error = nil
                    LibraryQRCache.shared.clear()
                }
                self.hasCredentials = newValue
                self.username = username
                if newValue { self.startRefreshCycle() } else { self.stopTimers() }
            }
    }

    deinit {
        Task { @MainActor [weak self] in
            self?.stopTimers()
        }
    }

    private var renderedPayload: String?

    func onAppear() {
        if hasCredentials, refreshTimer == nil {
            startRefreshCycle()
        }
    }

    func onDisappear() {
        stopTimers()
    }

    private func startRefreshCycle() {
        refreshTimer?.invalidate()
        let cache = LibraryQRCache.shared
        if let payload = cache.reusable() {
            let remaining = cache.remaining()
            if renderedPayload != payload || qrImage == nil, let image = Self.makeQRImage(from: payload) {
                qrImage = image
                renderedPayload = payload
                isLoading = false
            }
            restartCountdown(from: remaining)
            refreshTimer = Self.scheduleCommonModeTimer(interval: TimeInterval(remaining), repeats: false) { [weak self] in
                self?.startRefreshCycle()
            }
            return
        }

        fetchAndRender()
        refreshTimer = Self.scheduleCommonModeTimer(interval: 30, repeats: true) { [weak self] in
            self?.fetchAndRender()
        }
    }

    private func fetchAndRender() {
        Task { @MainActor in
            isLoading = qrImage == nil
            error = nil
            do {
                let (payload, remaining) = try await fetchPayload()
                guard let image = Self.makeQRImage(from: payload) else {
                    throw WatchLibraryServiceError.qrGenerationFailed("QR payload is too large")
                }
                LibraryQRCache.shared.store(payload, remaining: remaining)
                qrImage = image
                renderedPayload = payload
                username = store.currentUsername()
                isLoading = false
                consecutiveErrors = 0
                restartCountdown(from: remaining)
            } catch is CancellationError {
            } catch WatchLibraryServiceError.credentialsNotFound {
                isLoading = false
                hasCredentials = false
                qrImage = nil
                renderedPayload = nil
                stopTimers()
            } catch {
                self.error = error
                isLoading = false
                consecutiveErrors += 1
                rescheduleAfterError()
            }
        }
    }

    typealias Code = (payload: String, remaining: Int)

    private func fetchPayload() async throws -> Code {
        if let code = store.fixedCode() { return (code, LibraryQRCache.lifetime) }
        let phoneReachable = WCSession.isSupported() && WCSession.default.isReachable
        if !phoneReachable, !(await NetworkMonitor.shared.isReachable()) {
            throw WatchLibraryServiceError.offline
        }
        return try await Self.fetchCode(
            asksPhone: phoneReachable, fromPhone: { try await Self.requestFromPhone() },
            tokenIsValid: { WatchLibraryService.isTokenValid },
            fromLibrary: { try await WatchLibraryService.generateQRCode() }
        )
    }

    /// Throws `CancellationError` when the account changed meanwhile.
    static func fetchCode(
        asksPhone: Bool, fromPhone: () async throws -> Code, tokenIsValid: () -> Bool, fromLibrary: () async throws -> String
    ) async throws -> Code {
        let account = WatchLibraryService.storedAccount
        func checkAccount() throws {
            guard WatchLibraryService.storedAccount == account else { throw CancellationError() }
        }
        do {
            let code = try await requestCode(
                for: account, asksPhone: asksPhone, fromPhone: fromPhone, tokenIsValid: tokenIsValid, fromLibrary: fromLibrary
            )
            try checkAccount()
            return code
        } catch {
            try checkAccount()
            throw error
        }
    }

    private static func requestCode(
        for account: [String]?, asksPhone: Bool, fromPhone: () async throws -> Code, tokenIsValid: () -> Bool,
        fromLibrary: () async throws -> String
    ) async throws -> Code {
        var phoneError: Error?
        if asksPhone {
            do {
                return try await fromPhone()
            } catch WatchLibraryServiceError.phoneAskedInVain where !tokenIsValid() {
                WatchLibraryService.startPause(WatchLibraryServiceError.phoneAskedInVain, for: account)
                throw WatchLibraryServiceError.phoneAskedInVain
            } catch {
                phoneError = error
            }
        }
        do {
            return (try await fromLibrary(), LibraryQRCache.lifetime)
        } catch WatchLibraryServiceError.credentialsNotFound {
            throw WatchLibraryServiceError.credentialsNotFound
        } catch WatchLibraryServiceError.pinMismatch {
            throw WatchLibraryServiceError.pinMismatch
        } catch {
            throw phoneError ?? error
        }
    }

    private static func requestFromPhone() async throws -> Code {
        try await withCheckedThrowingContinuation { continuation in
            WCSession.default.sendMessage(
                [WatchWireFormat.MessageKey.kind: WatchWireFormat.MessageKind.libraryQRRequest],
                replyHandler: { reply in
                    if let payload = reply[WatchWireFormat.LibraryQRKey.payload] as? String, !payload.isEmpty {
                        let remaining = reply[WatchWireFormat.LibraryQRKey.remaining] as? Int ?? LibraryQRCache.lifetime
                        continuation.resume(returning: (payload, remaining))
                    } else {
                        let message = reply[WatchWireFormat.LibraryQRKey.error] as? String ?? "no payload"
                        let askedLibrary = reply[WatchWireFormat.LibraryQRKey.askedLibrary] as? Bool == true
                        continuation.resume(
                            throwing: askedLibrary ? WatchLibraryServiceError.phoneAskedInVain : .qrGenerationFailed(message)
                        )
                    }
                },
                errorHandler: { continuation.resume(throwing: $0) }
            )
        }
    }

    private func rescheduleAfterError() {
        let idx = min(consecutiveErrors - 1, Self.backoffSchedule.count - 1)
        let interval = Self.backoffSchedule[max(0, idx)]
        refreshTimer?.invalidate()
        refreshTimer = Self.scheduleCommonModeTimer(interval: interval, repeats: false) { [weak self] in
            self?.fetchAndRender()
        }
    }

    private func restartCountdown(from seconds: Int = LibraryQRCache.lifetime) {
        countdown = seconds
        countdownTimer?.invalidate()
        countdownTimer = Self.scheduleCommonModeTimer(interval: 1, repeats: true) { [weak self] in
            guard let self else { return }
            if self.countdown > 0 { self.countdown -= 1 }
        }
    }

    private func stopTimers() {
        refreshTimer?.invalidate(); refreshTimer = nil
        countdownTimer?.invalidate(); countdownTimer = nil
    }

    /// `Timer.scheduledTimer` registers in `.default` mode only, so the timer
    /// pauses while the user scrolls a SwiftUI view (which runs the main
    /// run loop in `.tracking` mode) and then "catches up" by firing rapidly
    /// when scrolling stops. Registering in `.common` includes both
    /// `.default` and `.tracking`, so the countdown keeps decrementing
    /// smoothly while paging or scrolling.
    private static func scheduleCommonModeTimer(
        interval: TimeInterval,
        repeats: Bool,
        action: @escaping @MainActor () -> Void
    ) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: repeats) { _ in
            Task { @MainActor in action() }
        }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    private static func makeQRImage(from payload: String) -> UIImage? {
        guard let matrix = WatchQRCodeGenerator.encode(payload, ecc: .medium) else {
            return nil
        }

        // A 1-module quiet zone per side keeps the bottom edge readable on the white card. The QR
        // spec asks for 4 modules, but the parent view already pads the white surround.
        let quiet = 1
        let modulesPerSide = matrix.size + quiet * 2
        let pixelsPerModule = 6
        let pixelsPerSide = modulesPerSide * pixelsPerModule

        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let context = CGContext(
            data: nil,
            width: pixelsPerSide,
            height: pixelsPerSide,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }

        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: pixelsPerSide, height: pixelsPerSide))

        context.setFillColor(gray: 0, alpha: 1)
        for y in 0..<matrix.size {
            for x in 0..<matrix.size {
                guard matrix.module(x: x, y: y) else { continue }
                // CG origin is bottom-left; we flip Y so the QR reads
                // top-to-bottom on screen the same way as on the phone.
                let px = (x + quiet) * pixelsPerModule
                let py = (matrix.size - 1 - y + quiet) * pixelsPerModule
                context.fill(CGRect(x: px, y: py, width: pixelsPerModule, height: pixelsPerModule))
            }
        }

        guard let cgImage = context.makeImage() else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
