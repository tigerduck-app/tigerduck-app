# Account state

What the app keeps of a signed-in school account, and what clears it when the account signs out
or another one signs in. `SignOutPlan.school(_:)` in `swift/TigerDuck/Account/SignOutPlan.swift`
is the one sign-out path; why it runs in this order is in
`docs/decisions/0026-one-sign-out-path.md`. Each `AccountScoped` store deletes its files and keys
by name, so a store this process never built is cleared too.

`tools/check_account_state.py` reads the table at the end, and the Architecture workflow runs it
on every pull request. Every Keychain key in `AppConstants.KeychainKeys` and `AuthTokenManager`,
every `Defaults` key declared in a `Defaults.Keys` or `AccountKeys` extension of the app target
and every file a source under `swift/TigerDuck/Persistence/` names needs a row; each file store there deletes its own
files in `forgetAccount(in:)`. A row of the school account
(`school`) or the library account (`library`) names the function or property that clears it, and
its body must mention it; a Keychain key of either is also deleted by the fresh-install wipe,
`FreshInstallKeychainPurge.keys`, and a `Defaults` key of either is an `AccountKey`, written with
the `SignIn` it was read for. `device` rows outlive any account: preferences, the device's own identity and
public school data. Every `AccountScoped` type must be in one account's list in `SignOutPlan`.

## Stores the check cannot read

| Store | Cleared by |
|---|---|
| School session cookies, the Moodle and SSO cookies | `AuthService.endSchoolSession(departing:)` and `MoodleTokenService.signOut()` |
| Shared URL cache and the in-app browser's website data | `AccountSignOutCleanup.clearAllCachedPages`, in the sign-out calls a sign-in waits for |
| The TigerDuck browser's website data, in a store of its own on disk, and its downloads still in flight | `BrowserData.reset()`, the school's `AccountScoped` store, and at each sign-in in `AuthService.login`; what it could not remove the next browser clears before it loads (`browserDataState`) |
| The TigerDuck browser's finished downloads, in the Documents folder the Files app shows, and their ledger (`saved_downloads.json`) | kept at a sign-out and an account switch, like the device's own files; the student deletes them in Files, or in the app (the downloads list or Storage), which deletes only a file that still matches its recorded SHA-256 (`SavedDownloads`); a ledger the app cannot decode is kept beside it under a new name, and one from a newer app is left as it is |
| Delivered notifications of the account | `AuthService.logout()` and again at the end of the sign-out calls; School Mail's thread stays |
| Answers shared between callers (Moodle enrolment, classroom usage, enrolled course numbers) | `AuthService.endSchoolSession(departing:)` |
| Imported class tables of the account (`imported_class_tables.json`) | `ImportedClassTableStore.forgetAccount(in:)` deletes the file by name, and `removeAll()` empties the store in memory, both in `SignOutPlan.school(_:)` |
| The demo account's clubs, shown in `ClubDirectory` and `ClubActivities` in memory only, and the server statuses it shows as ok in `ServerStatusTracker` | `DemoAccount.leave(for:)`, which the sign-out and `DemoAccount.resume`, when the kept key is no longer the demo's, both run: it empties the demo's course changes, drops the demo's own club subscriptions, shows the stored clubs again and resets the server statuses |
| The class table's display settings and the home page's layout and tabs (`scheduleDisplayDocument`, `homeLayoutDocument`, with their unsent marks) | kept at a sign-out for the same student's return: `AuthService.logout()` notes a digest of the student id in the Keychain's `displayChoicesOwner`, and a sign-in on a device that keeps no account, as anyone else, clears them (`DisplayChoicesOwner.forgetChoices(unlessOwnedBy:)`) |
| Moodle file downloads in flight | `MoodleFileDownloads.cancelAll()`, in the first step of `SignOutPlan.school(_:)` |
| `AppEnvironment`'s conflicts, pending overrides, refreshes and polling | `SignOutPlan.school(_:)` |
| Courses deleted in the last two minutes, which a full sync keeps hidden | `LocalEdits.recentCourseDeletions` holds them for one sign-in of the school `AccountSession` (`SignInBound`) |
| Uploads, outbox and pending document pushes | `PushCoordinator.forgetUploads()`, `CloudSyncCoordinator.settleForSignOut()` |
| Feature view models (scores, class table, empty classroom, calendar, information system, Moodle course pages) | they reload when the school `AccountSession`'s ticket changes and when `CourseStore` or `AssignmentStore` changes, which the sign-out notes |
| Widgets and the Watch | `DeviceSurfaceSyncer` rebuilds them from the cleared caches when the stores and the sign-in state change; the widgets' App Group keys are `Widget-snapshot-v1` and `Widget-people-v1`, the added class tables, which an empty list removes; `appLanguageTag`, the language chosen in the app, and `shownAppIcon`, the icon on the Home Screen, are the device's and stay |
| Live Activities | `LiveActivityCoordinator.endAll()` in the sign-out calls |
| The backend's device registration | the unregister in the sign-out calls, sent with the kept session until it lands |
| SwiftData | holds nothing: the models are value types the caches persist |
| School Mail's cached pages, bodies and search index | `MailCache.clearAll()`, from School Mail's sign-out (`MailAccountManager.logout()`), which its next sign-in waits for |
| The compose screen's recipient suggestions | nothing stored: `MailComposeContacts` ranks them in memory from School Mail's cached pages and holds them for the sign-in the screen opened in (`SignInBound`) |

School Mail and the library are accounts of their own, with a session and a sign-out plan each,
which a school sign-out keeps. School Mail's keys live in `MailSettingsStore` and
`MailCredentialStore`, written with School Mail's sign-in, and its sign-out clears them; the library's sign-out is
`LibraryService.signOutLibraryOnly()`.

## Stored state

| Store | Name | Scope | Cleared in |
|---|---|---|---|
| keychain | `accessTokenKey` | school | `swift/TigerDuck/Backend/Auth/AuthTokenPair.swift` `clear` |
| keychain | `departingSessionKey` | school | `swift/TigerDuck/Backend/Auth/DepartingSessionList.swift` `store` |
| keychain | `displayChoicesOwner` | device |  |
| keychain | `expiresAtKey` | school | `swift/TigerDuck/Backend/Auth/AuthTokenPair.swift` `clear` |
| keychain | `libraryPassword` | library | `swift/TigerDuck/School/Library/LibraryService.swift` `forgetAccount` |
| keychain | `libraryToken` | library | `swift/TigerDuck/School/Library/LibraryService.swift` `clearToken` |
| keychain | `libraryTokenExpiry` | library | `swift/TigerDuck/School/Library/LibraryService.swift` `clearToken` |
| keychain | `libraryUsername` | library | `swift/TigerDuck/School/Library/LibraryService.swift` `forgetAccount` |
| keychain | `moodlePrivateToken` | school | `swift/TigerDuck/School/Moodle/MoodleTokenService.swift` `drop` |
| keychain | `moodleToken` | school | `swift/TigerDuck/School/Moodle/MoodleTokenService.swift` `drop` |
| keychain | `password` | school | `swift/TigerDuck/Account/AuthService.swift` `logout` |
| keychain | `pushDeviceId` | device |  |
| keychain | `pushDeviceSecret` | device |  |
| keychain | `refreshTokenKey` | school | `swift/TigerDuck/Backend/Auth/AuthTokenPair.swift` `clear` |
| keychain | `refreshTokenUsesKey` | school | `swift/TigerDuck/Backend/Auth/AuthTokenPair.swift` `clear` |
| keychain | `studentId` | school | `swift/TigerDuck/Account/AuthService.swift` `logout` |
| defaults | `academicCalendarCache` | device |  |
| defaults | `academicCalendarETag` | device |  |
| defaults | `accentColorHex` | device |  |
| defaults | `accentGradient` | device |  |
| defaults | `accentGradientOnLiveActivities` | device |  |
| defaults | `accentGradientOnWatch` | device |  |
| defaults | `accentGradientOnWidgets` | device |  |
| defaults | `appAppearance` | device |  |
| defaults | `appHasBeenInstalled` | device |  |
| defaults | `appHome` | device |  |
| defaults | `appIcon` | device |  |
| defaults | `appLanguage` | device |  |
| defaults | `assignmentLiveActivityLeadTime` | device |  |
| defaults | `assignmentMarksSyncedOnce` | school | `swift/TigerDuck/Backend/Sync/SyncProgress.swift` `forget` |
| defaults | `assignmentReminderOffsetsData` | device |  |
| defaults | `browserAddressBar` | device |  |
| defaults | `browserAppearance` | device |  |
| defaults | `browserDataState` | device |  |
| defaults | `browserDesktopSites` | school | `swift/TigerDuck/Features/Browser/BrowserSites.swift` `forget` |
| defaults | `browserZoom` | school | `swift/TigerDuck/Features/Browser/BrowserSites.swift` `forget` |
| defaults | `bulletinPushEnabled` | device |  |
| defaults | `bulletinReadIds` | device |  |
| defaults | `bulletinsSyncedAt` | school | `swift/TigerDuck/Stores/Bulletins/BulletinFeed.swift` `forgetListSession` |
| defaults | `categoriesSyncedOnce` | school | `swift/TigerDuck/Backend/Sync/SyncProgress.swift` `forget` |
| defaults | `classPreparingLeadTime` | device |  |
| defaults | `classTableSelectedSemester` | school | `swift/TigerDuck/Account/SchoolAccountKeys.swift` `forgetAccount` |
| defaults | `classroomMandarinDisplay` | device |  |
| defaults | `cloudSyncEnabled` | school | `swift/TigerDuck/Backend/Sync/CloudSyncPreference.swift` `setEnabled` |
| defaults | `clubSubscriptions` | school | `swift/TigerDuck/Stores/Clubs/ClubSubscriptions.swift` `forget` |
| defaults | `clubSubscriptionsPushPending` | school | `swift/TigerDuck/Stores/Clubs/ClubSubscriptions.swift` `forget` |
| defaults | `configuredTabsData` | device |  |
| defaults | `crashLaunchAccounts` | device |  |
| defaults | `courseChanges` | school | `swift/TigerDuck/School/Calendar/CourseChangeStore.swift` `forgetAccount` |
| defaults | `courseChangesList` | school | `swift/TigerDuck/School/Calendar/CourseChangeStore.swift` `forgetAccount` |
| defaults | `courseChangesVersion` | school | `swift/TigerDuck/School/Calendar/CourseChangeStore.swift` `forgetAccount` |
| defaults | `courseEvaluationReportedPages` | device |  |
| defaults | `courseEvaluationRules` | device |  |
| defaults | `courseEvaluationUnsureCourses` | school | `swift/TigerDuck/School/NTUST/CourseEvaluationService.swift` `forgetAccount` |
| defaults | `courseEvaluationCheck` | school | `swift/TigerDuck/Stores/CourseEvaluation/CourseEvaluationReminder.swift` `forgetAccount` |
| defaults | `courseEvaluationCheckAttemptedAt` | school | `swift/TigerDuck/Stores/CourseEvaluation/CourseEvaluationReminder.swift` `forgetAccount` |
| defaults | `courseRowIdsSeen` | school | `swift/TigerDuck/Backend/Sync/SyncProgress.swift` `forget` |
| defaults | `defaultAppIcon` | device |  |
| defaults | `demoSignedIn` | school | `swift/TigerDuck/Account/Demo/DemoAccount.swift` `forgetAccount` and `swift/TigerDuck/Account/Demo/DemoAccount.swift` `leave` |
| defaults | `emptyClassroomBuilding` | school | `swift/TigerDuck/Account/SchoolAccountKeys.swift` `forgetAccount` |
| defaults | `emptyClassroomBuildingOrder` | device |  |
| defaults | `internalTestFlightBuild` | device |  |
| defaults | `manualGrades` | school | `swift/TigerDuck/Account/SchoolAccountKeys.swift` `forgetAccount` |
| defaults | `flipToLibraryEnabled` | device |  |
| defaults | `guessDepartmentsInCourseMembers` | device |  |
| defaults | `inboxNotifications` | device |  |
| defaults | `hasCompletedOnboarding` | device |  |
| defaults | `holidayNotifyOverrides` | school | `swift/TigerDuck/School/Calendar/AcademicCalendarStore.swift` `forgetHolidayOverrides` |
| defaults | `holidayOverrideEditClocks` | school | `swift/TigerDuck/School/Calendar/AcademicCalendarStore.swift` `forgetHolidayOverrides` |
| defaults | `holidayOverrideEditFloors` | school | `swift/TigerDuck/School/Calendar/AcademicCalendarStore.swift` `forgetHolidayOverrides` |
| defaults | `holidayOverridesAwaitingUpload` | school | `swift/TigerDuck/School/Calendar/AcademicCalendarStore.swift` `forgetHolidayOverrides` |
| defaults | `homeAssignmentFilter` | device |  |
| defaults | `homeLayoutDocument` | school | `swift/TigerDuck/Stores/HomeArrangement.swift` `forget` |
| defaults | `homeLayoutPushPending` | school | `swift/TigerDuck/Stores/HomeArrangement.swift` `forget` |
| defaults | `invertSliderDirection` | device |  |
| defaults | `isAssignmentReminderEnabled` | device |  |
| defaults | `isLiveActivityEnabled` | device |  |
| defaults | `lastPromptedUpdateAt` | device |  |
| defaults | `lastPromptedUpdateVersion` | device |  |
| defaults | `lastReportedUnparseableStoreVersion` | device |  |
| defaults | `lastSeenCoursesResetAt` | school | `swift/TigerDuck/Backend/Sync/SyncProgress.swift` `forget` |
| defaults | `lastShownWhatsNewVersion` | device |  |
| defaults | `lastUpdateCheckAt` | device |  |
| defaults | `libraryStoredPasswordRefusals` | library | `swift/TigerDuck/Account/StoredPasswordLockoutBackoff.swift` `library` |
| defaults | `libraryStoredPasswordRefusedAt` | library | `swift/TigerDuck/Account/StoredPasswordLockoutBackoff.swift` `library` |
| defaults | `macConfiguredTabsData` | device |  |
| defaults | `mailTextZoom` | device |  |
| defaults | `marksNowOnClassTable` | device |  |
| defaults | `moodleOpenTarget` | device |  |
| defaults | `moodleReportCheckedAt` | device |  |
| defaults | `notificationPermissionReported` | device |  |
| defaults | `notificationSettingsPushPending` | school | `swift/TigerDuck/Backend/Sync/NotificationSettingsSyncer.swift` `cancelPushes` |
| defaults | `notificationSettingsPushSendsEveryField` | school | `swift/TigerDuck/Backend/Sync/NotificationSettingsSync.swift` `forget` |
| defaults | `notificationSettingsSyncedPreferences` | school | `swift/TigerDuck/Backend/Sync/NotificationSettingsSync.swift` `forget` |
| defaults | `ntustCredentialsPresent` | school | `swift/TigerDuck/Account/AuthService.swift` `markCredentialsChanged` |
| defaults | `ntustStoredPasswordRefusals` | school | `swift/TigerDuck/Account/StoredPasswordLockoutBackoff.swift` `ntust` |
| defaults | `ntustStoredPasswordRefusedAt` | school | `swift/TigerDuck/Account/StoredPasswordLockoutBackoff.swift` `ntust` |
| defaults | `ntustStoredPasswordUnansweredAt` | school | `swift/TigerDuck/School/NTUST/SchoolPasswordPosts.swift` `setStoredPasswordRefusals` |
| defaults | `ntustStoredPasswordWrong` | school | `swift/TigerDuck/School/NTUST/SchoolPasswordPosts.swift` `setStoredPasswordRefusals` |
| defaults | `penPalLink` | school | `swift/TigerDuck/Stores/PenPalLinkModel.swift` `forgetAccount` |
| defaults | `penPalPushEnabled` | device |  |
| defaults | `penPalRequestsWaiting` | school | `swift/TigerDuck/Stores/PenPalRequestStore.swift` `forget` |
| defaults | `penPalsDocument` | school | `swift/TigerDuck/Stores/PenPalPreferences.swift` `forget` |
| defaults | `penPalsDocumentPushPending` | school | `swift/TigerDuck/Stores/PenPalPreferences.swift` `forget` |
| defaults | `penPalsPageDocument` | school | `swift/TigerDuck/Stores/PenPalsPageOrder.swift` `forget` |
| defaults | `penPalsPagePushPending` | school | `swift/TigerDuck/Stores/PenPalsPageOrder.swift` `forget` |
| defaults | `pendingConflictCategories` | school | `swift/TigerDuck/Backend/Sync/SyncProgress.swift` `forget` |
| defaults | `pendingCrashReports` | device |  |
| defaults | `pinMyselfInCourseMembers` | device |  |
| defaults | `pushDeviceSecretRefused` | device |  |
| defaults | `pushServerEnabled` | device |  |
| defaults | `pushServerURLOverride` | device |  |
| defaults | `scheduleDisplayDocument` | school | `swift/TigerDuck/Stores/ScheduleDisplay.swift` `forget` |
| defaults | `scheduleDisplayPushPending` | school | `swift/TigerDuck/Stores/ScheduleDisplay.swift` `forget` |
| defaults | `schoolDataSyncedAt` | school | `swift/TigerDuck/Account/SchoolAccountKeys.swift` `forgetAccount` |
| defaults | `schoolDepartment` | school | `swift/TigerDuck/Account/SchoolAccountKeys.swift` `forgetAccount` |
| defaults | `semesterResetAt` | school | `swift/TigerDuck/Persistence/CourseFiles.swift` `forgetAccount` |
| defaults | `semesterResetClocks` | school | `swift/TigerDuck/Persistence/CourseFiles.swift` `forgetAccount` |
| defaults | `serverPushUserOptOut` | device |  |
| defaults | `showAssignmentScenario` | device |  |
| defaults | `showClassPreparingScenario` | device |  |
| defaults | `showInClassScenario` | device |  |
| defaults | `showsAssignmentScores` | device |  |
| defaults | `shownServerPopupIds` | device |  |
| defaults | `skippedUpdateVersion` | device |  |
| defaults | `ssoLoginTimestamp` | school | `swift/TigerDuck/School/NTUST/NTUSTSessionManager.swift` `cancelTasksAndForgetSignIn` |
| defaults | `syncAssignments` | device |  |
| defaults | `syncCourses` | device |  |
| defaults | `syncPreferencesPushPending` | device |  |
| defaults | `textFileDarkTheme` | device |  |
| defaults | `textFileFontSize` | device |  |
| defaults | `textFileShowsLineNumbers` | device |  |
| defaults | `textFileShowsWhitespace` | device |  |
| defaults | `textFileWrapsLines` | device |  |
| defaults | `useEnglishClassroomAbbreviation` | device |  |
| defaults | `useEnglishCourseAbbreviation` | device |  |
| defaults | `versionReportedBuild` | device |  |
| defaults | `visualPreset` | device |  |
| cache | `archived_assignments.json` | school | `swift/TigerDuck/Persistence/AssignmentFiles.swift` `forgetAccount` |
| cache | `assignments.json` | school | `swift/TigerDuck/Persistence/AssignmentFiles.swift` `forgetAccount` |
| cache | `bulletin_details/` | school | `swift/TigerDuck/Persistence/BulletinFiles.swift` `forgetAccount` |
| cache | `bulletin_summaries.json` | school | `swift/TigerDuck/Persistence/BulletinFiles.swift` `forgetAccount` |
| cache | `calendar_events.json` | school | `swift/TigerDuck/Persistence/CalendarEventFiles.swift` `forgetAccount` |
| cache | `classroom_usage.json` | school | `swift/TigerDuck/Persistence/ClassroomUsageFiles.swift` `forgetAccount` |
| cache | `closed_unsubmitted_assignments.json` | school | `swift/TigerDuck/Persistence/AssignmentFiles.swift` `forgetAccount` |
| cache | `club_activities.json` | device |  |
| cache | `club_directory.json` | device |  |
| cache | `course_color_map.json` | school | `swift/TigerDuck/Persistence/CourseColorFiles.swift` `forgetAccount` |
| cache | `course_custom_colors.json` | school | `swift/TigerDuck/Persistence/CourseColorFiles.swift` `forgetAccount` |
| cache | `course_custom_names.json` | school | `swift/TigerDuck/Persistence/CourseFiles.swift` `forgetAccount` |
| cache | `courses_*` | school | `swift/TigerDuck/Persistence/CourseFiles.swift` `forgetAccount` |
| cache | `deleted_courses.json` | school | `swift/TigerDuck/Persistence/CourseFiles.swift` `forgetAccount` |
| cache | `ignored_courses.json` | school | `swift/TigerDuck/Persistence/AssignmentFiles.swift` `forgetAccount` |
| cache | `inbox.json` | school | `swift/TigerDuck/Persistence/InboxFiles.swift` `forgetAccount` |
| cache | `locally_completed_assignments.json` | school | `swift/TigerDuck/Persistence/AssignmentFiles.swift` `forgetAccount` |
| cache | `moodleDir` | school | `swift/TigerDuck/Persistence/MoodleFiles.swift` `forgetAccount` |
| cache | `moodleFilesDir` | school | `swift/TigerDuck/Persistence/MoodleFiles.swift` `forgetAccount` |
| cache | `moodle_color_waits.json` | school | `swift/TigerDuck/Persistence/CourseColorFiles.swift` `forgetAccount` |
| cache | `moodle_course_id_map.json` | school | `swift/TigerDuck/Persistence/MoodleFiles.swift` `forgetAccount` |
| cache | `moodle_enrolled_course_ids.json` | school | `swift/TigerDuck/Persistence/MoodleFiles.swift` `forgetAccount` |
| cache | `picked_course_colors.json` | school | `swift/TigerDuck/Persistence/CourseColorFiles.swift` `forgetAccount` |
| cache | `portal_links_*` | school | `swift/TigerDuck/Persistence/PortalLinkFiles.swift` `forgetAccount` |
| cache | `score_report_*` | school | `swift/TigerDuck/Persistence/ScoreReportFiles.swift` `forgetAccount` |
| cache | `saved_downloads.json` | device |  |
| cache | `selection_dropped.json` | school | `swift/TigerDuck/Persistence/CourseFiles.swift` `forgetAccount` |
| cache | `server_dropped.json` | school | `swift/TigerDuck/Persistence/CourseFiles.swift` `forgetAccount` |
| cache | `user_added_courses.json` | school | `swift/TigerDuck/Persistence/CourseFiles.swift` `forgetAccount` |
| cache | `withdrawn_courses.json` | school | `swift/TigerDuck/Persistence/WithdrawnCourseFiles.swift` `forgetAccount` |
