# Proposal

## Why

The class Live Activity already shows the next class, its room and its time from before it starts,
so the separate "class starting soon" notification (即將上課) repeats it. The owner decided on
2026-12-02 to remove the reminder from the backend, iOS and Android and keep only the Live
Activity; people who had it on simply stop getting it, with no notice.

## What Changes

- **BREAKING** The backend stops filing and sending class reminder pushes, and cancels those already
  queued when it deploys.
- The notification settings document keeps accepting a `courses` section from apps that still send
  it, and ignores it, until Android ships its removal.
- iOS removes the Class reminders settings page, its search entry, its keys, the `courses` section
  of the settings sync, the What's New page that introduced it and the debug menu's test reminder.
- Onboarding and notification text stops promising class reminders (new copy, approved by the
  owner first).
- The portal drops the class reminder push check and its feature counts, keeping labels for old
  rows.
- Android removes its reminder screen, scheduler, receiver and channel in its own repository, on
  Sam's schedule; the shared localization keys go after both apps have shipped.

Out of scope:

- The class Live Activity, its "starting soon" phase and its sounds, which keep the
  `class_preparing` names.
- Assignment, exam and bulletin notifications.
- Deleting stored `courses` sections, old `push_jobs` rows or the `course` channel value in the
  database; retention prunes old rows.
- A migration that clears the iOS keys left on devices; they are no longer read.

## Capabilities

### New Capabilities

- `class-notifications`: how the apps tell a student a class is about to start, now the Live
  Activity alone, and how settings from older apps are treated.

### Modified Capabilities

- `course-changes`: "Online class in pushes" and "Assessment in pushes" no longer cover a class
  reminder.

## Impact

- Backend (`tigerduck-backend`): `server/push/course_reminders.py` (removed; `PERIOD_RANK` and
  `period_start` move), `pipeline.py`, `notification_copy.py`, `scheduler/runtime.py`, `config.py`,
  `routes/push_check.py`, `payload.py`, `job_payloads.py`, an Alembic data migration, the portal's
  users, student and app-version routes and pages, tests, `server/AGENTS.md`, the READMEs,
  `MIGRATE.md` and `docs/`.
- iOS: `App/AppDefaults.swift`, `App/AppConstants.swift`, `LiveActivityPreferencesStore.swift`,
  Settings catalog and pages, `ClassReminderSettingsView.swift`, the four
  `Backend/Sync/NotificationSettings*` files, `WhatsNewCoursePages.swift`, `WhatsNewCatalog.swift`,
  `DebugSettingsView.swift`, tests, `docs/account-state.md`, ADR 0002, the READMEs and
  `openspec/specs/course-changes`.
- Localization: new values for `onboarding_permissions_subtitle` and `notification_setup_description`
  now; deleting `settings_class_reminder*` and `notification_class_preparing_{title,content_fallback,channel_*}`
  later.
- Android (`tigerduck-android`): its own pull request.
- Deploy order: backend first, then the iOS release.
