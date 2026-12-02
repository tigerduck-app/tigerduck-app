# Tasks

Backend tests run on xs-mac with the backend's pytest script; app builds and tests through
`remote-xcb`. Each pull request follows `review-before-push`.

## 1. Pull request 1 (app-translation): text that no longer promises class reminders

- [x] 1.1 Draft new zh-Hant and en values for `onboarding_permissions_subtitle` and `notification_setup_description` (Apple and Android groups) in `$H/copy-review/remove-class-reminders.md`; verify the owner approves the file
- [x] 1.2 Write every locale, regenerate, and merge per the `translation-change` skill; verify `check_sources.py keys`, `check_sources.py untranslated` and the localization unit tests pass

## 2. Pull request 2 (tigerduck-backend): stop class reminders

- [x] 2.1 Move `PERIOD_RANK` and `period_start` to `server/academic_calendar/periods.py` with their test, and point `course_announcements` at them; verify the course announcement tests pass
- [x] 2.2 Add an Alembic data migration that cancels pending `push_jobs` with channel `course` and their pending deliveries; verify a migration test that a pending reminder is cancelled, a sent one is untouched, and a second run changes nothing
- [x] 2.3 Remove `course_reminders.py`, its scan job, config settings, recheck, payload builder, iPhone-only rule and copy inputs, keeping `_held_by_course_changes`, `_rechecked`, `_class_day` and `_classes_quiet` for the Live Activity; verify the Live Activity tests in `test_push_pipeline.py` pass unchanged and a test that a scheduler run files no `course` job
- [x] 2.4 Add a test that a settings document with a `courses` section is stored by PUT and by the sync upload; verify it passes
- [x] 2.5 Remove the `class_reminder` push-check kind and the portal's class reminder counts and labels, keeping the `course` channel's label for old rows; verify the portal tests and its web build pass
- [x] 2.6 Update `server/AGENTS.md`, the READMEs, `docs/` and add the `MIGRATE.md` entry (migration once the old containers stop, rollback restores nothing); verify `rg -n 'course_reminder|class reminder|scan_course_reminders'` finds only history and the cancel migration
- [ ] 2.7 Run the full backend suite; verify every result line in the pull request body

## 3. Pull request 3 (TigerDuck): remove the setting from iOS

- [x] 3.1 Remove the Class reminders page, row, destination, search entry and `ClassReminderSettingsView.swift`, then run `tools/check_macos_sources.py --write`; verify `SettingsCatalogTests` and a search for 上課提醒 and "class reminder" that lists nothing
- [x] 3.2 Remove the `courses` section from `NotificationSettingsDocument`, its local preferences, reconcile seeding and sync, keeping a section another device wrote; verify the settings sync tests, with a new one that a stored `courses` section survives a sync
- [x] 3.3 Remove the setting's `Defaults` keys, its `LiveActivityPreferencesStore` fields and `docs/account-state.md` rows; verify `tools/check_account_state.py` and the Live Activity preference tests pass
- [x] 3.4 Remove the What's New class reminder page and the debug menu's test reminder; verify the What's New catalog tests pass
- [x] 3.5 Bump the `app-translation` pin to pull request 1; update ADR 0002, the READMEs and `docs/improvement-ideas.md`; verify `tools/localization/check_keys.py` and `check_comments.py check --base origin/dev`
- [x] 3.6 Run the full phone suite, the Watch suite and the macOS build; verify every result line in the pull request body

## 4. Pull request 4 (app-translation): delete the reminder-only keys

- [ ] 4.1 After the iOS release and Android's removal have shipped and the backend is deployed, delete `settings_class_reminder*`, `notification_class_preparing_title`, `notification_class_preparing_content_fallback` and Android's channel keys; verify the localization checks pass, then bump the pin in the app and backend

## Workflow follow-up

- Send Sam the plan over the tunnel; Android's removal (screen, scheduler and receiver, the channel deleted on upgrade, the `courses` sync) is his pull request.
- Deploy the backend before the iOS release.
- Archive the change with `openspec archive remove-class-reminders` after pull request 4 merges.
