# Design

## Context

See proposal.md for why. What shapes the approach:

- A settings document is opaque JSON per student and namespace on the backend, compared and
  swapped by revision (`GET`/`PUT /settings/{namespace}`); a full sync carries the documents and
  the change feed only a document's new revision, after which the app reads it.
  `club_subscriptions` keeps a time beside each value and the app merges by it (decision record
  0030), and its sync step splices what it writes over the stored JSON, so a key left out stays.
- The `pen-pals` change moves that merge and its syncer into one shared place.
- The backend already has the namespaces `schedule_display` and `home_layout`; the Android app
  writes neither (its maintainer, 2026-12-09). It also has a `user_course_skipped_dates` table
  that a full sync serves, written only by `/v3` routes keyed by the backend's course row.
- On the device: ignored club activities are `AccountKey ignoredClubActivities` (activity ID to
  its day); skipped days are on the course record (`SDCourse.skippedDates`); the display settings
  and the layouts are plain defaults keys, the layouts as encoded data.

- The display settings and the layouts are device-wide keys today (`device` in
  `docs/account-state.md`), and the Mac keeps its own tabs (`macConfiguredTabs`).
- `Backend/AGENTS.md` keeps device times away from edits the backend stamps. These documents the
  backend only stores, and their times are the device's, as decision record 0030 set for club
  subscriptions.

## Goals / Non-Goals

**Goals:**

- One merge and one syncer for every document here, the ones `pen_pals` uses.
- A device that updates loses nothing it had.

**Non-Goals:**

- A new kind of synced record on the backend.
- Per-kind switches.

## Decisions

### D1. Every kind is a settings document of timed values

```json
{"<key>": {"value": true, "at": "2026-12-09T03:00:00Z"}}
```

`schedule_display` holds one entry per setting. `home_layout` holds `sections` and `tabs`, each a
whole list with one time. `course_skips` holds one entry per `<term>/<course number>/<day>` whose
value says skipped or not. Ignored activities go under a new `ignored` key of `club_subscriptions`,
one entry per activity ID with its day.

Lost: the notification document's field-by-field JSON merge (decision record 0002). It has no
times, so two devices that both changed a value cannot be ordered.

### D2. Skipped days are a document, not the backend's table

Lost: `user_course_skipped_dates`. It has no `/v4` write route and no time per edit, and its key is
the backend's row for a course, which a re-upload replaces; using it means new routes, a reconcile
step and stamps for one list of dates. The table stays as it is and nothing here reads it.

### D3. Lists are replaced whole

A home layout is an order, so merging two orders element by element can give one neither device
chose. The later list wins. Entries the app does not know are kept in place when it writes.

### D4. Removing is a timed value; expiring is a rule

Stopping an ignore and restoring a skipped day write the entry with the opposite value and a new
time. Leaving the entry out could not win a merge against a device that still holds it.

An ignore whose day has passed in Taipei and a skip of a term that ended are removed by whichever
device writes next. Every device applies the same rule to the same data, so two cannot disagree.
Because the sync step keeps keys left out, the `ignored` map and the skips are written whole, not
spliced.

### D4a. Synced settings become the account's

A value that follows a student cannot stay device-wide, or the next student to sign in on the
phone would get it and send it on as their own. The five display settings and the two layouts move
to per-account keys, written with the `SignIn`; an entry in `Migrations/` gives the device's
current values to the student signed in at the update, and `docs/account-state.md` gets the rows.
The Mac's tabs stay as they are.

### D5. The first sync

Nothing recorded when a value from before the update was set. A device that has never written a
document writes each such value that differs from the default with the earliest time there is, so
any change made after the update wins over it, and between two devices' old values the one stored
first stays. A value still at its default is not written, so a device that never touched a setting
cannot overwrite one that did. Setting a value back to its default after the update is a change
and is written with its time.

Lost: stamping old values with the time of the first sync. A tablet offline for months would then
replace what the phone changed last week.

## Risks / Trade-offs

- [A device with a fast clock] → its changes win until its time has passed, as with club
  subscriptions today, which accept a time in the future. Not made worse here and not fixed here.
- [A phone and a tablet want different tabs] → the owner chose to sync them; a device without a tab
  bar ignores them.
- [`club_subscriptions` gains a key older apps do not know] → both apps keep unknown keys when they
  write (decision record 0030).

## Migration Plan

Backend first: one namespace, nothing else. Then the app. Rollback of the app leaves the documents
on the backend, unread.
