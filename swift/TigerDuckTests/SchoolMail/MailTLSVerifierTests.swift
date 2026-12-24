#if os(iOS)
import Foundation
import Testing
@testable import TigerDuck

struct MailTLSVerifierTests {
    /// mail.ntust.edu.tw on 2026-12-23: its leaf, TWCA SSL CA, TWCA CYBER Root CA G3, and TWCA CYBER
    /// Root CA cross-signed by TWCA Global Root CA.
    static let chain = [
        [UInt8](Data(base64Encoded: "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")!),
        [UInt8](Data(base64Encoded: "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")!),
        [UInt8](Data(base64Encoded: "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")!),
        [UInt8](Data(base64Encoded: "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")!),
    ]
    static let pinnedDate = TLSPinningDelegateTests.novemberDate
    static let expiredPinDate = TLSPinTable.builtIn.first { $0.id == "ntust" }!.expiresAt
    static let appPins: Set<String> = [
        "9VZ7Yd685RTXsE6rL/puuMbnejYaXwaZasGL7c+Uolc=",
        "BxOmElsPeD54MBOb5h+TPNJnBlsAk6spRc/wLnko0cc=",
        "xES1tmzl1x4bXkDyc4XJXL/SSgW1b3DKwJkvD1DDN5w=",
        "BmALlMAxi7aWfwx3h8yKEDKhecTpXjxXYLMuKQ9/7Js=",
    ]

    private func engine(pins: Set<String>? = nil, now: Date = Self.pinnedDate) -> TLSPinEngine {
        let builtIn = pins.map { [TLSPinSet(id: "ntust", domains: [.init(name: "ntust.edu.tw", includeSubdomains: true)], pins: $0, expiresAt: Self.expiredPinDate)] }
        return TLSPinFixtures.engine(builtIn: builtIn ?? TLSPinTable.builtIn, now: now)
    }

    @Test func mailHostUsesTheAppPins() {
        guard case .pinned(let set) = engine().policy(forHost: "mail.ntust.edu.tw") else {
            Issue.record("mail.ntust.edu.tw is not pinned")
            return
        }
        #expect(set.pins == Self.appPins)
    }

    @Test func pinsGoInertAfterTheirExpiry() {
        guard case .expired = engine(now: Self.expiredPinDate).policy(forHost: "mail.ntust.edu.tw") else {
            Issue.record("the pins still enforce after their expiry")
            return
        }
    }

    @Test func unrelatedHostsAreNotPinned() {
        #expect(engine().policy(forHost: "example.com") == .notPinned)
    }

    @Test func theRealChainPassesForTheMailHost() {
        #expect(MailTLSVerifier.verify(derChain: Self.chain, host: "mail.ntust.edu.tw", now: Self.pinnedDate, engine: engine()))
    }

    @Test func aHostTheCertificateDoesNotNameFails() {
        #expect(!MailTLSVerifier.verify(derChain: Self.chain, host: "example.com", now: Self.pinnedDate, engine: engine()))
    }

    @Test func aValidChainWithoutAMatchingPinFails() {
        #expect(!MailTLSVerifier.verify(
            derChain: Self.chain, host: "mail.ntust.edu.tw", now: Self.pinnedDate,
            engine: engine(pins: [TLSPinFixtures.unknownSPKI])
        ))
    }

    @Test func expiredPinsFallBackToSystemTrust() {
        let expired = engine(pins: [TLSPinFixtures.unknownSPKI], now: Self.expiredPinDate)
        #expect(MailTLSVerifier.verify(
            derChain: Self.chain, host: "mail.ntust.edu.tw", now: Self.pinnedDate, engine: expired
        ))
    }

    @Test func bytesThatAreNotACertificateFail() {
        #expect(!MailTLSVerifier.verify(derChain: [[1, 2, 3]], host: "mail.ntust.edu.tw", now: Self.pinnedDate, engine: engine()))
        #expect(!MailTLSVerifier.verify(derChain: [], host: "mail.ntust.edu.tw", now: Self.pinnedDate, engine: engine()))
    }

    @Test func addressesAreLowercase() {
        #expect(MailConstants.address(forStudentID: " B10000000 ") == "b10000000@mail.ntust.edu.tw")
    }
}
#endif
