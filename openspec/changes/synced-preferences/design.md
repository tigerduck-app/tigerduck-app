# Design

## Context

See proposal.md for why. What shapes the approach:

- A settings document is opaque JSON per student and namespace on the backend, compared and
  swapped by revision (`GET`/`PUT /settings/{namespace}`); a full sync and the change feed carry
  the documents too. `club_subscriptions` keeps a time beside each value and the app merges by it
  (decision record 0030), and its sync step keeps keys it does not know.
- The `pen-pals` change moves that merge and its syncer into one shared place.
- The backend already has the namespaces `schedule_display` and `home_layout`; the Android app
  writes neither (its maintainer, 2026-12-09). It also has a `user_course_skipped_dates` table
  that a full sync serves, written only by `/v3` routes keyed by the backend's course row.
- On the device: ignored club activities are `AccountKey ignoredClubActivities` (activity ID to
  its day); skipped days are on the course record (`SDCourse.skippedDates`); the display settings
  and the layouts are plain defaults keys, the layouts as encoded data.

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

### D4. Entries that expire are dropped by rule, not by an edit

An ignore whose day has passed and a skip of a term that ended are removed by whichever device
writes next. Every device applies the same rule to the same data, so two devices cannot disagree.

### D5. The first sync

A device that has never written a document stamps its current values with the time of that sync.
A value still at its default is not written at all, so a device that never touched a setting
cannot overwrite one that did.

## Risks / Trade-offs

- [Two devices with wrong clocks] → the same limits as club subscriptions: a time in the future is
  clamped when read.
- [A phone and a tablet want different tabs] → the owner chose to sync them; a device without a tab
  bar ignores them.
- [`club_subscriptions` gains a key older apps do not know] → both apps keep unknown keys when they
  write (decision record 0030).

## Migration Plan

Backend first: one namespace, nothing else. Then the app. Rollback of the app leaves the documents
on the backend, unread.
