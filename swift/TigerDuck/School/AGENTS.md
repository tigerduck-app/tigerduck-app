# School

Rules for `swift/TigerDuck/School/`: NTUST sign-in and sessions, Moodle, the library, the
school's pages and their parsers, and the TLS pins of the school's hosts.

## Conventions

- NTUST-protected requests use `NTUSTSessionManager.shared`, the browser-like session whose
  cookie jar lives in the App Group, so the SSO session outlives a relaunch.
- A reader of a school page calls `SchoolServerError.check` on the answer before it reads the page or
  signs in again: a 5xx is the server's failure, which `TransientRetry` asks again, and a 429 is not.
- A session of `SchoolSessions.pinned` sends nothing to a host that answered 429 until its
  `Retry-After`, or a wait that doubles, has passed (`SchoolHostPauses`): each request fails at once with `URLError.resourceUnavailable`, as one never sent.
- Sign in lazily. Only a fetch that needs a service's page logs in, and `ensureAuthenticated`
  renews the SSO session alone. SSO logins queue through `SSOLoginService.oneAtATime`, and
  automatic posts of the stored password, an SSO sign-in's or a Moodle token renewal's, through
  `SchoolPasswordPosts.postingStoredPassword`; a sign-in the user typed does not wait for it.
- A post the school may have got but did not answer (a 429, a 403, a 5xx, a timeout, a dropped
  connection) is no refusal: the next automatic post waits `CredentialPost.unansweredPause`, and
  nobody is asked to sign in again. One that never left the device starts no wait.
- School answers are kept for a while and shared between callers (`SharedAnswers`); a pull
  fetches them again.
- A Moodle function that takes one id, asked about many, goes through
  `MoodleWebserviceClient.callTogether`: each request to Moodle costs over 200 ms.

## Anti-patterns

- Keep the cookie ssoam2 knows the device by (`SchoolDevice`), a sign-out included, and the
  service cookies SSO flows hold: the school mails the student about a sign-in from a new device.
- Never invalidate `NTUSTSessionManager.session`: flows keep it, and a request on an invalidated
  session ends the app with an exception. Sign-out calls `cancelTasksAndForgetSignIn()` instead.
- POST a password or a token through `swift/Shared/CredentialPost.swift`, its delegate for
  redirects and its target check for a form a page names. URLSession's default redirect
  handling sends the body again to a 307's or a 308's `Location`.
- A failed TLS pin check (`swift/Shared/TLSPins/`, `Mail/Transport/MailTLSVerifier.swift`) has
  one way around it, the user's Continue on a mismatch whose anchor is in the signed document's
  `prompt_roots`; add no other (docs/decisions/0025-remote-tls-pins.md).
