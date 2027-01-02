# 0001. Pin TLS public keys in code, failing soft after expiry

Status: superseded by [0025](0025-remote-tls-pins.md)

## Context

The app's sessions with NTUST hosts carry NTUST SSO credentials, the long-lived Moodle `wstoken`
and `privatetoken`, and the library bearer token; School Mail sends the mail password over IMAP
and SMTP. The threat is campus Wi-Fi with a hostile MDM root CA installed in the device trust
store: system trust accepts certificates issued by it, so it cannot refuse that man in the middle.

The Android app pins the same hosts in `app/src/main/res/xml/network_security_config.xml`
(`tigerduck-app-android`), with the same pin set and the same expirations.

## Decision

- `swift/Shared/TLSPinningDelegate.swift` is a `URLSessionDelegate` that checks the SHA-256 of
  each certificate's SubjectPublicKeyInfo (the value Android's `pin-set` uses) against a
  per-host pin set. It is installed on every session that carries those secrets. Hosts outside
  the pin table fall through to system trust, so it is safe on a session that also reaches
  other hosts.
- Each pin set holds the leaf and the intermediate, so a leaf rotation that keeps the
  intermediate does not break the app. The `ntust.edu.tw` set also holds TWCA SSL
  Certification Authority (TWCA CYBER Root CA), which NTUST's newer certificates come from, so
  a renewal through either TWCA intermediate keeps working. The `api.lib.ntust.edu.tw` set also
  holds Sectigo Public Server Authentication Root E46 and Root R46: every renewal of that host
  since 2022 changed both its key and its issuer, and Sectigo issues new certificates only under
  these two roots (https://github.com/tigerduck-app/tigerduck-app/issues/537). In December 2026
  the host moved to SSL.com, so the set also holds SSL.com TLS Issuing ECC CA R2 and its root.
- Each pin set has its own expiration date, six months after the leaf it pins expires. The
  intermediate pins carry the set through that leaf's renewal, and a build that is never
  updated stops pinning within months if the chain moves to an intermediate it does not pin.
- `swift/TigerDuck/Mail/Transport/MailTLSVerifier.swift` applies the same rules to
  IMAP and SMTP: the system chain and the hostname must pass, then some certificate's SPKI must
  be in the host's pin set. Its custom verification callback replaces all of BoringSSL's
  checks, hostname included, so its own chain and hostname evaluation is the connection's only
  validation.
- After a pin set's expiration date both fall back to system trust instead of failing, as
  Android's `expiration` attribute does, so a build that was never updated keeps working when
  TWCA rotates the chain (https://github.com/tigerduck-app/tigerduck-app/issues/92). They log
  it at `.fault`, which Console and sysdiagnose flag.
- Nothing lets a user bypass a failed pin check.

## Alternatives

- ATS `NSPinnedDomains` in Info.plist: declarative, but it has no fail-soft expiration, and a
  delegate's `useCredential(URLCredential(trust:))` cannot override its rejection, because the
  system enforces it beneath `URLSessionDelegate`. Both were tested.

## Consequences

- Pins must be rotated before they expire, in both repositories at once; diverging pin sets
  break one platform before the other. `swift/TigerDuckTests/TLSPinningDelegateTests.swift`
  fails 45 days before any pin set expires, as Android's `NetworkSecurityConfigTest` does, so
  CI asks for a build with new pins in time, and the post-expiry fault in the system log shows
  a missed rotation. The `tls-pin-rotation` skill has the steps.
