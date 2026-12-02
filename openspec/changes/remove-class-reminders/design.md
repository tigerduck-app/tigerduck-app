# Design

## Context

See proposal.md for why. Today, read on `tigerduck-backend` `origin/dev` and this repository's `dev`:

- The backend files `course_reminder` jobs (channel `course`) up to 48 hours ahead
  (`server/push/course_reminders.py` `scan_course_reminders`, every 10 minutes from
  `server/scheduler/runtime.py`), rechecks each before sending, and sends only to iPhones and iPads
  (`pipeline.py`). Android posts its own reminders from exact alarms.
- `course_reminders.py` also holds `PERIOD_RANK` and `period_start`, which
  `server/course_announcements/checks.py` and `extractor.py` import.
- The settings document has no PATCH route: PUT (`server/routes/settings_docs.py`) and the sync
  upload (`server/sync/upload.py`) store any section as sent. Only `_course_prefs` reads `courses`.
- iOS keeps the setting in `Defaults` and `LiveActivityPreferencesStore`, syncs it through the four
  `Backend/Sync/NotificationSettings*` files (`NotificationSettingsReconcile` seeds `courses` for every
  user), and schedules nothing locally. Its JSON merge keeps sections it does not know.
- The Live Activity's "starting soon" phase shares the `class_preparing` naming (`ScheduleScenario`,
  `live_activity_*_class_preparing` keys, `show_class_preparing`) and stays.

## Goals / Non-Goals

**Goals:**

- No class reminder the backend sends reaches any device after it deploys, including ones already
  queued. Android's own alarms stop with its removal release.
- Apps that still send `courses` keep saving their settings without errors.
- The Live Activity, its course-change hold and its copy behave exactly as before.

**Non-Goals:**

- Telling users the feature is gone (owner decision).
- Cleaning stored data that nothing reads any more.

## Decisions

### D1. Remove the code, not switch it off

The scan, recheck, payload builder, config, pipeline branch and portal check go; nothing stays
behind a flag.

Lost option: a default-off flag. The owner asked for complete removal, and a dormant path still has
to be kept compiling and tested.

### D2. Cancel queued reminders in the same deploy

An Alembic data migration marks pending `push_jobs` with channel `course` and their pending
deliveries cancelled, with a reason, before the new code serves. It is safe to run again (it touches
only rows still pending), and its rollback in `MIGRATE.md` restores nothing, since the old code
would file new reminders on its next scan anyway.

Lost options:
- Let queued jobs drain for 48 hours: with the copy builder and the iPhone-only rule gone, they
  would reach Android tokens as silent messages and iPhones with a body and no title.
- Keep the pipeline's course branch for one more release, then remove it: two backend deploys for
  rows a single statement cancels.

### D3. Accept and ignore `courses`, stop writing it from iOS

The backend keeps storing whatever sections arrive; with `_course_prefs` gone nothing reads
`courses`. iOS stops seeding and uploading it, and its merge leaves a section another device wrote.
The Android pull request does the same; the section is never deleted from stored documents.

Lost option: rejecting `courses` with a 422. Android builds before its removal would fail every
settings save (Sam's request).

### D4. Shared period helpers move to the academic calendar

`PERIOD_RANK` and `period_start` move to `server/academic_calendar/periods.py`, beside the terms,
and `course_announcements` imports them from there; the `period_start` test moves with them. The
other helpers in `course_reminders.py` are used only by the reminder and its tests, and go.

Lost option: keeping a slimmed `course_reminders.py` for the two helpers: the module name would
describe a feature that no longer exists.

### D5. Shared keys go last; changed text goes first

`onboarding_permissions_subtitle` and `notification_setup_description` get new values in
`app-translation` before the app pull requests, approved by the owner. The keys only the reminder
uses (`settings_class_reminder*`, `notification_class_preparing_{title,content_fallback}` and
Android's channel keys) are deleted in one `app-translation` pull request after both apps' removals
have shipped and the backend no longer reads its title key.

### D6. Leave device keys and old rows

iOS removes the setting's `Defaults` keys and their rows in `docs/account-state.md`; values left on
devices are never read again, so no migration clears them. The database keeps the `course` value in
the channel check and old rows until retention prunes them; the portal and Grafana keep the
channel's label for those rows.

## Risks / Trade-offs

- [A reminder filed between the migration and the old workers stopping] → the deploy note runs the
  migration once the old containers have stopped.
- [Removing `course_reminders.py` breaks an import elsewhere] → D4 moves the two shared helpers
  first, and the backend suite runs in full.
- [The Live Activity loses behavior that lived beside the reminder in `pipeline.py`] →
  `_held_by_course_changes`, `_rechecked`, `_class_day` and `_classes_quiet` are edited, not removed,
  and the existing Live Activity tests in `test_push_pipeline.py` stay and must pass.
- [Users who relied on the reminder notice it is gone] → accepted by the owner; the Live Activity
  covers the class.

## Migration Plan

1. `app-translation`: new onboarding and notification setup text.
2. Backend: remove the reminder, move the helpers, cancel queued reminders; deploy.
3. iOS: remove the setting and the `courses` sync; ships in the next iOS release.
4. Android: Sam's pull request, on his schedule.
5. `app-translation`: delete the reminder-only keys after 3 and 4 have shipped, then bump the pins.

Rollback: redeploying the previous backend resumes reminders on its next scan; the iOS release
cannot be rolled back, but an older backend works with it.
