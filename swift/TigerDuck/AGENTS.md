# App target

Rules for `swift/TigerDuck/`, the iOS app and its native macOS build.
`docs/decisions/0028-v4-layout.md` explains the folders, the shared homes and the size budget.

## Conventions

- `App/AppEnvironment.swift` is the composition root, built once per process. Features read auth
  and protected-access state from `app.authService` instead of keeping their own copy.
- Feature view models are `@Observable` and show cached data before the network fetch.
- Screens and devices see course, assignment and colour changes by observing their stores
  (`AppDataRevision`, `StoreObservation`); other cross-feature updates use the
  `NotificationCenter` names in `AppConstants`.
- Styling goes through `TigerDuckTheme`, `VisualPreset` and `VisualStylePolicy`, with no spacing
  or color system of a feature's own.
- Schedule code reads the time through `Support/Clock/AppClock`, so the debug clock override
  applies.
- `AppLogger`'s `os.Logger`s write only to the device's system log; `captureError` and
  `breadcrumb` log as private, which a logging profile can reveal, so they still scrub tokens,
  passwords and URL query strings first.
- Console and a sysdiagnose show `.public` values without a logging profile. Log errors and
  their descriptions as `.private`, and course data and backend ids too: course numbers and
  keys, device, Live Activity and token ids, and request paths that hold one. Fixed labels,
  counts, booleans and status codes stay `.public`.
- A rule with no screen and no I/O that the Watch app or an extension also needs goes in
  `swift/Packages/TigerDuckCore/`, which every target links. Other code the Watch app also needs
  goes in `swift/Shared/`, which the widget and Live Activity extensions do not compile. What the
  Watch app and one of those extensions both need goes in `swift/TigerDuck/Shared/`, in the
  membership exceptions of each target that compiles it, as `CourseBlockRoom.swift` is.

## Shared homes

Each rule below has one home; call it instead of writing the rule again.
`tools/check_architecture.py` fails a second copy of the rules it knows.

- Signed-in account, sign-out, writes after a sign-out: `Account/AccountSession.swift`.
  A store of one account's data conforms to `AccountScoped`.
- The sign-in a write or send belongs to: a `SignIn` handed to the store or request, which drops
  it once that sign-in has ended (`docs/decisions/0029-account-bound-writes.md`). An account's
  `Defaults` key is an `AccountKey` (`Account/AccountKey.swift`), written `Defaults[.key, for: signIn]`.
- Courses and assignments, and every edit to them: `Stores/CourseStore.swift`,
  `Stores/AssignmentStore.swift`.
- Course colors: `Stores/CourseColorStore.swift`.
- The cached Moodle assignments: `AssignmentFetch` in `School/Moodle/`.
- The notifications page Home's bell opens: `Stores/Inbox/`. A new kind of notification is a case
  of `InboxItem.Content`, and its source, a case of `InboxSource`, hands all it found to
  `InboxDocument.take`, which tells what is new. Devices keep the list: never rename
  a stored case or its labels, and make a new field of `InboxItem` optional.
- Dates and times a page shows: `Support/Extensions/Date+Formatting.swift`, from the styles in
  TigerDuckCore's `DateText`, in every language alike. Pages about one item and lasting facts
  show the year; lists leave out this year's. VoiceOver gets the `spoken…` form.
- Settings: a `Defaults` key in `App/AppDefaults.swift`; a raw `UserDefaults` key goes through
  `Persistence/AppUserDefaults.swift`, which also names the App Group the extensions share.
- Term codes: `AcademicTerm` in TigerDuckCore.
- Today's classes, now and next: `ClassTimeline` in TigerDuckCore.
- Days without classes, from the terms and holidays: `QuietDayCalendar` in TigerDuckCore.
- Taipei dates: `TaipeiTime` in TigerDuckCore.
- A class time range on any screen, widget, Watch face or Live Activity, and its VoiceOver form:
  `TimeRange` in TigerDuckCore.
- A button behind a list row: `RowSwipeButton` in `UI/SharedUI/`. What is hard to undo says so and
  takes a swipe to the row's other edge; the rest runs half way. Deleting shows the outlined trash.
- Dragging an item of a row, column or grid to another place: `UI/SharedUI/Reorder/`. A row is a
  `ReorderDrag(.row)`, which holds the item in its line; on Home's edit page the items move freely.
- A course name underlined for an assessment, and the underline's color, in the app, the widgets
  and the Live Activity: `CourseName` and `AssessmentInk` in `Shared/AssessmentMark.swift`.
- What this device may send or apply: `Backend/Sync/SyncPolicy.swift`.
- Whether an upload already went out: `Backend/Sync/SendLedger.swift`.
- Requests to the TigerDuck backend: `Backend/Client/BackendClient.swift`.
- A cached answer revalidated with its ETag: `ConditionalGet` in `Backend/Client/ConditionalGet.swift`.
- A full sync's categories: one `CategoryReconciler` each, in `Backend/Sync/Reconcilers/`.
- Freshness of a cached answer: `Persistence/FreshnessPolicy.swift`.
- Data a page keeps on the device, loaded before the page is first opened: one more `CacheListEntry`,
  with its own name and lifetime, that loads and stores it as the page does. `CacheList` in
  `Stores/Moodle/` runs them one at a time. Devices keep the names: never rename one, and raise
  its `version` when the page needs more than the stored copies hold.
- The demo account's data: `Account/Demo/demo.json`, shared with the Android app's
  `app/src/main/assets/demo.json`; a change here comes with an Android issue to copy it.
- Waiting for a state: `StateSignal` in `Support/Concurrency/`; for a time: `AppClock.sleep(until:)`
  in `Support/Clock/`.
- Deep links and sheets: `App/Routing/AppRouter.swift`.
- What a launch, a return to the app and a sign-in run, and in which order:
  `App/SceneActivation.swift`. Removing delivered assignment reminders once due, on a return to
  the app as on each background push, is `App/PushAppDelegate.swift`'s, through
  `DeliveredNotificationCenter`.
- Widget, Watch and Live Activity refresh: `Devices/DeviceSurfaceSyncer.swift`.
- Words the Watch, a widget or the Live Activity show in the language chosen in the app:
  `AppLanguage` in TigerDuckCore. The widgets and the Live Activity read it from the App Group
  (`Persistence/AppLanguageStore.swift`), where `WidgetSnapshotWriter` writes it, and hand it to
  their views with `.appLanguage(_:)` (`Shared/AppLanguageEnvironment.swift`).
- Copying text to the pasteboard on iOS and macOS: `Support/Pasteboard.swift`.
- Asking a server again before its failure shows as a red status dot:
  `TransientRetry.run` in `Support/Concurrency/TransientRetry.swift`, around the request of a fetch
  that records a status. It waits 1, 3 and 5 seconds, only after a failure of the network or the
  server (`isTransient`), never after a refusal or a try that posted the stored password or began
  while a sign-in that posted it was under way, which the school counts toward a lockout, and
  never for the demo account. IMAP answers Mail's sign-in, so only one whose answer was lost
  (`MailClientError.signInUnanswered`) ends the tries. A refresh the user asks
  for calls `TransientRetry.hurry()` before any guard that would drop it, except one over
  `PullLimit`, which sends nothing: `pullToRefresh`, `RetryButton` and, on the Mac,
  `RefreshButton` count every refresh by hand. The library code keeps
  its own retry (`LibraryPasswordRetry`, the code cycle's backoff) and is not wrapped.
- A long-press or right-click menu: `appContextMenu` in `UI/ContextMenu/`, never SwiftUI's
  `.contextMenu` (`docs/decisions/0032-app-context-menu.md`).

## Anti-patterns

- Gate protected NTUST screens on `NTUSTProtectedAccessState(signedIn:isEmpty:)`, not on cookie
  validity or `isNTUSTAuthenticated` alone; silent re-auth is expected.
- Do not call `AuthService.login` to re-authenticate silently: it harvests a new Moodle token
  and drops the course cache. The Moodle token renews itself on `.invalidToken`.
- Launch code contacts the TigerDuck backend only once onboarding is complete; a fresh install
  builds `AppEnvironment` before the user has seen a screen. Check `hasCompletedOnboarding` as
  `AppEnvironment.init` and `SceneActivation.refresh()` do; `completeOnboarding()` starts both. A
  sign-in on its login page, past the privacy and TigerSync pages, already loads the data.
- `AuthService.login` returns once the school took the password. What needs Moodle or the backend
  after it calls `refreshTokenIfNeeded` or `ensureBackendSignedIn`, which join the sign-in under way.
- `TigerDuckApp.init` reads `UserDefaults`, the Keychain and the app's files only in the closure
  `TigerDuckApp.makeLaunch` hands `AfterFirstUnlock`, since before the first unlock after a
  restart they read as empty. A background entry point that can run earlier, as
  `BackgroundRefresh` does, asks `FirstUnlock.storedDataReadsBack()` first
  (docs/decisions/0024-launch-before-first-unlock.md).
- Do not trigger a Live Activity refresh for presentation-only changes such as `visualPreset`.
- Do not put a plain `.onTapGesture` on content in a ScrollView or lazy grid, or a plain tap or
  long-press over all of it; since iOS 18 the former fires only on a second tap and the latter
  eats each child's first tap. Use the helpers in `UI/ViewHelpers/View+ScrollSafeGesture.swift`.
