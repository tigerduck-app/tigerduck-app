# Proposal

## Why

A student who signs in on a new phone gets their courses, colours and club subscriptions back, but
not the club activities they ignored, how their class table looks or how their home page is laid
out. Those live only on the old phone.

## What Changes

- Three more kinds of a student's choices follow them between their devices while TigerSync is on:
  - ignored club activities, in the `club_subscriptions` document they belong with;
  - class table display settings (periods A to C, room, today's courses pinned, required courses
    outlined, card text size), in the `schedule_display` document;
  - the home page's sections and the tab bar's tabs, in the `home_layout` document.
- Each value carries the time it was set, and two devices merge value by value, as club
  subscriptions do.

Out of scope:

- App icon, accent colour, appearance and language, which stay each device's own.
- Mail mute rules and mail notification settings: nothing about mail goes to the backend.
- Bulletin read state, which the backend does not share between devices.
- Imported class tables, which stay on the device (decision record 0034).
- Skipped class days. The app reads them but no screen sets one, so there is nothing of the
  student's to sync; syncing them belongs with the screen that will.
- A switch per kind in TigerSync's settings: these follow the master switch, as club
  subscriptions do.
- The Android app, which keeps these on the phone today and may adopt the same documents.

## Capabilities

### New Capabilities
- `synced-preferences`: which of a student's choices follow them between devices as settings
  documents, and how two devices' values merge.

### Modified Capabilities

None. `sync-order`'s "A synced document merges per field" already states the merge these follow.

## Impact

- Backend (`tigerduck-backend`): nothing. `schedule_display` and `home_layout` exist as settings
  namespaces and no client writes them yet.
- Apple apps: `swift/TigerDuck/Stores/Clubs/ClubActivities.swift` and the club subscriptions
  document, the display and layout keys in `swift/TigerDuck/App/AppDefaults.swift`, new documents beside
  `swift/TigerDuck/Backend/Sync/ClubSubscriptions*`, the full sync, the change feed, the
  sign-out warning and the sign-in.
- Depends on `pen-pals` only for the shared merge and syncer its `pen_pals` document extracts.
