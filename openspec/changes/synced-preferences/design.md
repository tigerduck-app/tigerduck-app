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
  writes neither (its maintainer, 2026-12-09).
- On the device: ignored club activities are `AccountKey ignoredClubActivities` (activity ID to
  its day); the display settings and the layouts are plain defaults keys, the layouts as encoded
  data with custom section titles and nested shortcuts (`Features/Home/HomeLayout.swift`).
- The course record has skipped days (`SDCourse.skippedDates`) that widgets, the Watch and the
  Live Activity read, but nothing in the app calls `toggleSkip`, so no student has any.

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

`schedule_display` holds one entry per setting. `home_layout` holds `layout` and `tabs`, each
whole with one time and the number of the format that wrote it. Ignored activities go under a new
`ignored` key of `club_subscriptions`, one entry per activity ID with its day.

Lost: the notification document's field-by-field JSON merge (decision record 0002). It has no
times, so two devices that both changed a value cannot be ordered.

### D2. A layout travels whole, and says which format wrote it

A layout is an order with titles and nested entries, so merging two element by element can give
one neither device chose; the later layout wins whole. A newer app may hold sections or tabs an
older one cannot draw, and the older one writing its list back would lose them. So each layout
carries a format number, and a device that reads a higher number than it knows keeps its own
layout to itself until it is updated: the newer one stays on the backend whatever its time, the
device keeps showing and changing its own, and sends none. The same holds for an entry whose
format is not a whole number, and for one of a known format whose value is not the part's: a
writer that broke the rule loses nothing, and the two do not converge until one is fixed.

A section's title is left out while it is the one its type has, so each device shows it in its
own language; a title the student typed travels.

Lost: keeping unknown entries in place when an older app writes. It needs a rule for where an
unknown section goes in a list it was never in, for its title and its nested entries, and for
unknown tabs counting toward the limit of tabs; the format number needs none.

### D3. Removing is a timed value; expiring is a rule

Stopping an ignore writes the entry with the opposite value and a new time. Leaving the entry out
could not win a merge against a device that still holds it.

An ignore whose day passed in Taipei more than a day ago is removed by whichever device next
writes a change; the day of grace keeps a phone whose date is a little ahead from removing one
that still counts. Because the sync step keeps keys left out, that write takes the expired entries
out of the stored JSON by name, and leaves an entry it cannot read and the fields it does not
know of one that stays.

Lost: writing the removal when nothing else changed. A device whose date is days ahead would
remove an entry that a device with the right date still holds and writes back, each write waking
the other through the change feed, for as long as the dates disagree. An expired entry therefore
stays in the stored document until some device has a change to write.

### D4. Synced settings become the account's

A value that follows a student cannot stay device-wide, or the next student to sign in on the
phone would get it and send it on as their own. The five display settings and the two layouts move
into the account's two documents as the device holds them, each under one per-account key written
with the `SignIn`: the document is also what the device shows, so a value and its time cannot
drift apart. An entry in `Migrations/` gives the device's current values to the student signed in
at the update, and `docs/account-state.md` gets the rows. On iOS the widgets draw course names
from the App Group's copy of the text size, which follows the document; the Mac's stay at the
default (decision record 0004). A sign-out leaves both documents on the device, with their times
and unsent marks, and notes a digest of the student id: the same student who signs in again,
TigerSync on or off, finds them. A sign-in of anyone else on a device that keeps no account
clears both, what was set with nobody signed in, as the Mac's settings allow, included. The Mac
neither reads nor writes `home_layout`.
A text size chosen in an earlier build is kept at the nearest step to what it drew, as the range
grew to 0.5 to 2.0 and the default size by a tenth. The widgets keep the base size their fixed
rows are laid out for, and draw a size past what the rows hold at the limit.
When nobody is signed in at the update the old values are dropped: the device no longer knows
whose they were, and the next student to sign in must not send them on as their own. The Mac's
tabs stay as they are.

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

- [A device with a fast clock] → as with club subscriptions today: a time in the future is
  accepted, and a device stamps its next change after the latest time it has seen, so a device
  that has read the fast one's change can still change the value. One that has not, cannot until
  that time has passed. Not made worse here and not fixed here.
- [The device's values at the update were set by an earlier student] → the keys are device-wide
  today, so the student signed in at the update already sees and uses them; they become that
  student's. A custom section title typed by the earlier student goes with them.
- [A phone and a tablet want different tabs] → the owner chose to sync them; the Mac keeps its own.
- [A student who updates while signed out loses their display settings and layout] → once, and
  only then; the other choice is the next student's account carrying them.
- [A setting changed on the device while nobody is signed in, as the Mac allows] → it is the
  returning student's, sent with its newer time, and goes when anyone else signs in.
- [A change the backend has not taken when the student signs out] → it is sent when the same
  student signs in again and lost when anyone else does, so the sign-out warns of it while
  TigerSync is on.
- [`club_subscriptions` gains a key older apps do not know] → both apps keep unknown keys when they
  write (decision record 0030).

## Migration Plan

The app only; the backend already has the three namespaces. Rollback of the app leaves the
documents on the backend, unread.
