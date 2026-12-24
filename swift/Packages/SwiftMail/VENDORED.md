# Vendored copy

This package is a patched copy of [Cocoanetics/SwiftMail](https://github.com/Cocoanetics/SwiftMail)
1.11.0 (commit `a2d4a94f844db62843ef6aec16f3ed9462152acc`), vendored directly into this
repo rather than consumed as a remote Swift package dependency. License: BSD-2-Clause
(see `LICENSE`, unmodified).

## TigerDuck changes on top of 1.11.0

1. `MailCertificateVerificationPolicy.custom` — a caller-supplied certificate verifier, which
   **replaces NIOSSL's verification entirely** and owns the whole evaluation, chain and
   hostname included
   (`MailTransportSecurity.swift`, `IMAPConnection+TLS.swift`, `SMTPServer+Connection.swift`).

   This is not pinning layered on top of platform trust, and reading it that way is how a
   client ends up with no validation at all. `NIOSSLCustomVerificationCallback` overrides all
   of BoringSSL's verification, hostname checking included, and on Darwin the
   Security.framework callback NIOSSL installs in `NIOSSLContext.createConnection()` is
   overwritten by `NIOSSLClientHandler.init`. Setting `certificateVerification =
   .fullVerification` with `trustRoots = .default` is *necessary* — NIOSSL skips a custom
   callback altogether when verification is `.none`, so without it the callback never runs —
   but it performs no validation of its own.

   The shipped app is correct only because its verifier does the whole job itself:
   `swift/TigerDuck/Mail/Transport/MailTLSVerifier.swift` runs `SecTrustCreateWithCertificates` +
   `SecPolicyCreateSSL(true, host)` + `SecTrustEvaluateWithError` **before** it looks at pins.
   A pin-only verifier written on the assumption that something else still checks the chain and
   the hostname would ship a client that validates neither.

   NIOSSL invokes the callback on the connection's event loop and its documentation says the
   callback must not block there. `SecTrustEvaluateWithError` can block, on revocation and
   intermediate fetches among others, so `MailTLSConfiguration.customVerificationCallback` runs
   the verifier on a global dispatch queue and completes NIOSSL's promise from there, as that
   documentation allows.
2. `MailCharsetResolver` — an overridable charset-label → `String.Encoding` hook for
   RFC 2047 header decoding *and* message body decoding, so the app's Appendix A.5
   rules (Big5-as-HKSCS, GBK-as-GB18030, …) apply to sender names, subjects, and
   `textBody`/`htmlBody` alike (`Core/MailCharsetResolver.swift`,
   `Extensions/String+QuotedPrintable+MIMEHeader.swift`, `IMAP/Models/MessagePart.swift`'s
   `textContent`).
3. `CHARSET UTF-8` on `SEARCH`/`UID SEARCH` when any criterion contains non-ASCII text —
   applied to both the deprecated `SearchCommand` and the `ExtendedSearchCommand` used by
   `extendedSearch(...)`/`search(..., sortCriteria:)`'s non-sort (SEARCH/UID SEARCH) branch
   (`IMAP/Models/SearchCriteria.swift`, `IMAP/IMAP/Commands/SearchCommand.swift`,
   `IMAP/IMAP/Commands/ExtendedSearchCommand.swift`).
4. `closeAllConnections()` also clears the stored `authentication` — without this, `logout()`
   and `disconnect()` left it set, so the next command any caller issued on the same
   `IMAPServer` (e.g. a fetch loop still in flight when the caller closed the session) routed
   through `ensurePrimaryConnectionAuthenticated()`, which silently reconnected and logged back
   in with the stored credentials instead of failing as no-longer-authenticated
   (`IMAP/IMAPServer+Connection.swift`).

   This change invalidates an upstream test: `IMAPPlaintextIntegrationTests`'
   `reconnectsBeforeResolvingExamineMailboxPath` asserted exactly the silent re-login it
   removes, and so could not pass here. It is kept, renamed
   `resolvesExamineMailboxPathAndDoesNotSilentlyReLogInAfterDisconnect`, asserting the
   namespace-prefix resolution it was really about *before* the disconnect, and the new
   contract — a command after `disconnect()` fails — after it.

5. `FetchMessageInfoRequest.wireCommand(options:headerFields:uid:tag:)` — renders the `UID FETCH`
   command `fetchMessageInfo(for:options:headerFields:)` encodes for a given set of arguments
   (`IMAP/IMAP/Commands/FetchMessageInfoRequest.swift`, new file). A caller picks options and
   header-field names; the `BODY.PEEK[...]` section specifier they turn into is otherwise
   invisible to it, and that section's shape decides whether a non-conforming server's *response*
   can be parsed at all — `headerFields:` sends the field name quoted, and Mail2000 echoes the
   section back with quoting of its own added, producing `BODY[HEADER.FIELDS (""NAME"")]`, which
   no IMAP parser can read. TigerDuck pins the request shape its message screen sends against
   this. Additive: no upstream file is modified and no upstream behaviour changes.

6. `MessageInfo.bodyStructureUnusable` — set when the server answers the `BODYSTRUCTURE`
   request with a structure NIOIMAP cannot parse (`IMAP/Models/MessageInfo.swift`,
   `IMAP/IMAP/Handler/FetchMessageInfoHandler.swift`). NIOIMAP deliberately does not fail the
   whole FETCH over a bad body structure — it hands back
   `MessageAttribute.BodyStructure.invalid`, whose own doc comment says the wrapper exists so a
   client can tell valid from invalid `BODYSTRUCTURE` data. `FetchMessageInfoHandler` matched
   only `.valid` and dropped `.invalid` into `default: break`, so that distinction died one layer
   above the parser: `parts` came back empty with no error and no log, identical to a message
   that genuinely has no parts. Without this, a Mail2000 message whose structure the server
   botches renders as nothing at all on iOS — `LiveMailClient.detail` iterates zero parts, every
   body is nil, and the message screen falls back to the source view — while Android, which parses the
   MIME itself instead of trusting the server's description, opens the same message fine.
   `LiveMailClient` reads this flag to decide whether to fetch the message whole and parse it
   locally. Additive: one new `case` in an existing `switch`, one new property with a default,
   decoded with `decodeIfPresent ?? false` so an older encoding still reads back; no upstream
   behaviour changes. `InvalidBodyStructureTests` pins it, driving the real
   `FetchMessageInfoHandler` behind `IMAPClientHandler`.

7. `IMAPCommand` refines `SendableMetatype` (`IMAP/IMAP/Commands/IMAPCommand.swift`). Every
   command is forwarded down to `IMAPConnection`, whose `nonisolated` `async` execution path
   runs on the concurrent executor; a generic conformance that *may* be actor-isolated cannot
   cross into one, so both forwarding sites
   (`IMAPNamedConnection.executeCommand`, `IMAPServer.executeCommand`) drew
   `conformance of 'CommandType' to protocol 'IMAPCommand' may be isolated and cannot be passed
   to @concurrent context` — a warning today, an error in the Swift 6 language mode. Stating the
   requirement once on the protocol is the narrowest fix that works: adding `SendableMetatype` to
   the two generic parameters instead does **not** silence it (verified against Swift 6.4), and
   the only other thing that does is making `IMAPConnection.executeCommand`
   `nonisolated(nonsending)`, which would relocate where every IMAP command body runs. Additive
   and behaviour-neutral: `SendableMetatype` is a marker protocol with no runtime representation,
   and every conformer in the package is already a non-isolated `struct` — `IMAPCommand` is
   internal, so no other module can add an isolated conformance. It does raise the minimum
   compiler to Swift 6.2, which first shipped `SendableMetatype`; TigerDuck builds with Xcode 27
   (Swift 6.4).

8. The explicit `swift-testing` package dependency is dropped from `Package.swift`, along with
   the four `.product(name: "Testing", package: "swift-testing")` entries in the test targets.
   The test targets still `import Testing`; they now get it from the toolchain, which has
   shipped Swift Testing since Xcode 16 (Xcode 27 carries `Testing.framework` in both the
   iPhoneSimulator and MacOSX platform directories). Declaring it as a package instead dragged
   **swift-syntax** into the graph — the macro machinery behind `@Test` and `#expect` — and
   built five modules of it (`SwiftSyntax`, `SwiftSyntax601`, `SwiftSyntax602`,
   `SwiftSyntaxBuilder`, `SwiftSyntaxMacros`, 130 object files) that nothing in the app ever
   links. Measured on a clean `swift build --build-tests`: **63.0 s → 38.0 s wall, 304 s → 171 s
   CPU**. Verified that a `swift-tools-version:5.9` manifest — which this is — resolves the
   toolchain's Testing without the dependency; all three test targets still pass (380/57,
   110/3, 21/4), as does the app suite (714/77).

9. `search(identifierSet:criteria:calendar:)` is **not deprecated** in this fork, on both
   `IMAPServer` (`IMAP/IMAPServer+Search.swift`) and `IMAPNamedConnection`
   (`IMAP/IMAPNamedConnection+Search.swift`). Upstream marks it deprecated in favour of
   `extendedSearch(...)` and `search(..., sortCriteria:)`. Neither replacement is usable here:
   Mail2000's CAPABILITY banner, captured from a real logged-in session, is
   `IMAP4 IMAP4rev1 AUTH=LOGIN LITERAL+ ID NAMESPACE STARTTLS` — no ESEARCH, no SORT, no WITHIN —
   so `sortCriteria:` throws before sending a byte and `extendedSearch` would reach the server
   through a command and response handler never exercised against it, on a path whose callers
   include the §8.3 pre-EXPUNGE ownership check. This variant is also the one **patch 3** teaches
   to send `CHARSET UTF-8`, so moving off it would silently regress search for Chinese queries.
   Keeping the annotation meant one permanent, un-actionable warning in every build; the method
   body is untouched, and a re-vendor that restores the annotation restores only the warning.

10. Five-minute timeouts for the commands that move a whole message or part:
    `FetchMessagePartCommand` (60 s upstream), `FetchRawMessageCommand` (10 s) and
    `AppendCommand` (30 s) (`IMAP/IMAP/Commands/FetchCommands.swift`,
    `IMAP/IMAP/Commands/AppendCommand.swift`). The timer starts when the command is sent and is
    cancelled only when it completes, never reset by progress, so it bounds the whole transfer.
    TigerDuck handles messages up to 50 MB (`MailConstants`); at about 3 Mbps a 20 MB attachment
    failed at 60 s, View Source of a message over a few MB at 10 s, and the Sent copy of a 12 MB
    mail at 30 s. Each timeout surfaced as "Can't reach the mail server" and dropped the
    connection. Resetting the timer on progress would detect a stalled link sooner, but needs a
    handler that sees every inbound and outbound byte; a stall now waits up to five minutes. Every
    other command keeps its upstream limit. Pinned by `TigerDuckPatchTests`.

11. `FetchMessageInfoHandler` keeps `Reply-To` in `additionalFields` and `additionalHeaderFields`
    (`IMAP/IMAP/Handler/FetchMessageInfoHandler.swift`). Upstream drops it with the headers it
    says ENVELOPE already exposes, but `MessageInfo` has no Reply-To field, so a fetched header
    section was the only source and the caller never saw it. TigerDuck downloaded the whole raw
    message to read that one header for every reply. Additive for callers: one more entry in the
    two collections when the message has the header. Pinned by
    `AdditionalHeaderFieldsTests.testReplyToIsKeptWithTheAdditionalFields`.

12. The third-party actions in `.github/workflows/swift.yml` are pinned to commits:
    `maxim-lobanov/setup-xcode` v1.7.0, `SwiftyLab/setup-swift` `latest` and
    `skiptools/swift-android-action` v2.9.5, each checked against the tag upstream. The workflow
    never runs here, because GitHub reads workflows only from a repository's root
    `.github/workflows`. The pins answer this repository's code scanner, which reads every
    workflow file; a re-vendor that restores the tags restores only that finding.

13. Ported to swift-nio-imap 0.5.0 from 0.4.0, which the app resolved. `Package.swift` requires
    `from: "0.5.0"` and raises the platforms to that release's minimums, as upstream `main` does:
    macOS 15, iOS 18, tvOS 18, watchOS 11, visionOS 2 and Mac Catalyst 18. 0.5.0 checks its
    atom-shaped values when they are built ([release notes](https://github.com/apple/swift-nio-imap/releases/tag/0.5.0)),
    so each call site decides what an invalid value does:
    - Command tags. `TaggedCommand` and APPEND's `.start` take a `Command.Tag`. SwiftMail keeps
      its tags as `String`, as every handler takes them in
      `IMAPCommandHandler.init(commandTag:promise:)`, and converts them with
      `Command.Tag(generated:)` (`IMAP/IMAP/Commands/IMAPCommand.swift`). Every tag it sends comes
      from `IMAPConnection.generateCommandTag()`, so an invalid one is a bug and traps, as in
      NIOIMAP's own `IMAPCommands`. Patch 5's `FetchMessageInfoRequest.wireCommand(tag:)` only
      renders a caller's tag, and its documentation says an invalid one traps. The handlers
      compare a response's tag as `String(tag)`.
    - `CharacterSetName`. Patch 3's `CHARSET UTF-8` is a literal. The caller's `sortCharset:` is
      checked in `validate()` of `SearchCommand` and `ExtendedSearchCommand`, so an invalid name
      fails that one command with `IMAPError.invalidArgument` before anything is sent.
    - `AuthenticationMechanism` is `.plain` or the `XOAUTH2` literal.
    - Server values read back: `QuotaResource.Name` as `String(_:)`, and
      `EmailAddressGroup.children`, which are plain addresses now because the parser flattens
      nested groups.
    - `RenameMailboxCommand`'s empty parameters are keyed by `ExtensionKey<Command>`, and
      `Flag.Keyword("CUSTOM")` is a literal. The upstream fallback that sends an invalid custom
      keyword as `CUSTOM` (`Flag.toNIO()`, `SearchCriteria`'s keyword criteria) is unchanged.

    Upstream `main` still pins swift-nio-imap to `14ad388`, before these API changes, so a
    re-vendor has to port it again. Besides the two tests in the table below, the tests changed
    only where they build these values.

14. SMTP authentication keeps the server's reply code (`AuthResult.code`, set by `AuthHandler`,
    `PlainAuthHandler` and `AuthHandlerStateMachine`), and `SMTPServer.login(username:password:)` uses it
    (`SMTP/SMTPServer+Authentication.swift`):
    - One mechanism per call, LOGIN before PLAIN, so the password is posted once. Upstream tried
      PLAIN, then LOGIN after any refusal, posting a wrong password twice. A server that offers
      neither throws `commandFailed` instead of `authenticationFailed`.
    - A 4xx reply throws `SMTPError.connectionFailed` with "try again later" in its text, which the
      app maps to a busy server; only a 5xx reply throws `authenticationFailed`, now with the reply.
      Upstream threw `authenticationFailed` for any refusal, so a temporary 454 locked the app's
      mail as a wrong password. NTUST's Mail2000 offers AUTH LOGIN only and answers a wrong
      password with `504 Authentication failed.`
    The fake server in `Tests/SwiftSMTPTests/SMTPTestServer.swift` scripts the AUTH answer
    (`SMTPServerScript.onAuth`) and speaks AUTH LOGIN for the tests in `SMTPTests.swift`.

15. `IMAPReauthenticationError` wraps the failure of the login a command makes by itself on a
    connection that was dropped (`IMAP/IMAPServer+Helpers.swift`). Upstream threw the login's own
    error, so a login whose answer was lost looked like a server never reached, and the app would
    have sent the password again; NTUST counts failed logins toward a lockout. The reconnect before
    that login keeps its own error, and `fetchPartsPipelined` calls the same helper instead of its
    own copy. Pinned by `IMAPPlaintextIntegrationTests.failedReauthentication`.

`Package.swift` also drops the upstream CLI demo executables and their demo-only
dependencies (`swift-dotenv`, `swift-argument-parser`) — TigerDuck links only the
`SwiftMail` library target.

## Tests TigerDuck added

They live in the upstream test targets, so `swift test` runs them and a re-vendor that drops
them fails loudly rather than quietly.

- `Tests/SwiftIMAPTests/TigerDuckPatchTests.swift` — the only test pinning **patches 1, 3 and
  10**: that a `.custom` policy keeps `certificateVerification` at `.fullVerification` (patch 1's
  callback is skipped entirely otherwise), that verifiers compare by identifier, that a
  `.custom` policy builds a client handler, that `SEARCH`/`UID SEARCH` carry `CHARSET UTF-8`
  exactly when a criterion contains non-ASCII text, and the transfer timeouts. Undocumented, this
  is the file whose loss at the next re-vendor would take three patches with it unnoticed.
- `Tests/SwiftIMAPTests/InvalidBodyStructureTests.swift` — pins **patch 6**, driving the real
  `FetchMessageInfoHandler` behind `IMAPClientHandler`.
- `testWrongPasswordIsRejectedAfterOnePost`, `testTemporaryAuthRefusalIsNotAWrongPassword`,
  `testServerOfferingBothMechanismsGetsOnePasswordPost`, `testPlainOnlyServerTakesPlain` and
  `testServerWithoutLoginOrPlainIsNotAWrongPassword` in `Tests/SwiftSMTPTests/SMTPTests.swift` pin
  **patch 14**.
- `testReplyToIsKeptWithTheAdditionalFields` in the upstream
  `Tests/SwiftIMAPTests/AdditionalHeaderFieldsTests.swift` pins **patch 11** with that file's
  fetch helpers.

## Re-vendoring

The package's own test targets run in CI (`.github/workflows/tests.yaml`, job `vendored-package`),
so the patches are pinned by tests rather than by comments in the source. That is deliberate: an
in-file `// patch N` marker on every hunk was considered and rejected, because a marker only helps
someone who already knows to look, while a failing test finds them.

What each patch is protected by:

| Patch | Protected by |
|---|---|
| 1 (TLS `.custom` policy) | `TigerDuckPatchTests` |
| 2 (charset resolver) | `CharsetResolverCoverageTests` — asserts `String.Encoding(ianaCharsetName:)` appears **exactly once** under `Sources/`, so a new upstream call site that bypasses the resolver fails the build |
| 3 (`CHARSET UTF-8` on SEARCH) | `TigerDuckPatchTests` |
| 4 (disconnect semantics) | the modified upstream `IMAPPlaintextIntegrationTests` |
| 5 (`FetchMessageInfoRequest`) | app-level `MailFetchSectionTests` |
| 6 (`bodyStructureUnusable`) | `InvalidBodyStructureTests`, plus app-level `MailBodyStructureFallbackTests` |
| 7 (`SendableMetatype`) | compile-time — dropping it fails to build |
| 8 (`Package.swift` trimming) | compile-time |
| 9 (`search` deprecation) | compile-time |
| 10 (transfer timeouts) | `TigerDuckPatchTests` |
| 11 (`Reply-To` kept) | `AdditionalHeaderFieldsTests`, plus app-level `MailComposeViewModelTests` |
| 12 (workflow action pins) | none; the workflow does not run in this repository |
| 13 (swift-nio-imap 0.5.0) | compile-time, plus `SearchCommandTests.testInvalidSortCharsetFailsValidation` and `FetchMessageInfoHandlerTests.testEnvelopeGroupsListTheirMembers` |
| 15 (failed login inside a command) | `IMAPPlaintextIntegrationTests`, plus app-level `LiveMailClientTests` |

To move to a newer upstream:

1. Clone upstream and diff the trees against the tag this was vendored from (1.11.0). A `git diff`
   inside this repo will **not** show the delta — the whole package was vendored in one commit, so
   every file reads as new.
2. Re-apply the patches that still apply, and run `swift test`.
3. **Patch 3 has already landed upstream** (`0cc6f1e`, PR #222) and can simply be dropped.
4. Watch patch 2 specifically: upstream `main` commit `124e3cc` adds
   `Sources/SwiftMail/MIME/EMLParser+RFC2231.swift`, a **new** `ianaCharsetName` call site that does
   not exist in 1.11.0. `CharsetResolverCoverageTests` will fail on it — that failure is the patch
   telling you it has a new site to cover, not a broken test.
