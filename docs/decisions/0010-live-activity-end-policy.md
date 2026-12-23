# 0010. End Live Activities only for expiry, duplicates, quiet days, skipped or ended classes, done assignments or unavailability

Status: accepted

## Context

Identity is the scenario-scoped `snapshot.composedActivityId` on the device and in the
backend's push path alike, so several activities can run at once: the backend pre-starts later
slots by push-to-start (a classPreparing activity and its inClass follow-up are distinct) and
ends each with the end job it files when the device registers its update token
(`server/routes/live_activities_v3.py` in `tigerduck-app/tigerduck-backend`), while the
resolver returns one snapshot at a time. ActivityKit does not end an activity when its
`staleDate` passes. The backend checks holidays only when a start push fires
(`server/push/pipeline.py`), so a holiday published later, or "still have class" switched off
after an activity appeared, never reaches one already running. An assignment activity's end
job is filed for its due date, so it stays until then after its assignment is submitted,
ignored or marked done (https://github.com/tigerduck-app/tigerduck-app/issues/329). A class
skipped for the day after its activity appeared stays until its countdown ends
(https://github.com/tigerduck-app/tigerduck-app/issues/276), and so does one whose meeting a
course change shortens or splits, counting down to the old end. While Live
Activity is unavailable (`effectiveLiveActivityEnabled` is false), the backend can still start
activities from a schedule uploaded earlier.

## Decision

- Not being the current resolved target is never a reason to end an activity; it ends by its
  backend end job or its own countdown (`scheduleAutomaticEnd`).
- `LiveActivityCoordinator.pruneRunningActivities` runs on every `apply`, for each element of
  `Activity.activityUpdates` and once when the coordinator starts, and ends only:
  - activities whose countdown target has passed;
  - extra live copies of one `activityId`, keeping the one with an APNs update token, else the
    lowest `Activity.id`;
  - class activities on a day classes do not meet, by the academic calendar and the user's
    "still have class" choices; assignment activities stay;
  - class activities of a class the user skipped or a course change cancelled that day, by the
    course and day their `snapshot.sourceId` names (`CourseTimeSlot.isSkipped(slotId:in:)`);
  - class activities of a class already over by that day's changed times
    (`CourseTimeSlot.hasEnded(slotId:in:at:)`): the end of the piece with the activity's id, or,
    when a change dropped that piece, of every piece of its meeting not cancelled;
  - assignment activities whose assignment is in the assignment cache and no longer outstanding
    by `LiveActivityScenarioResolver.isOutstanding` (submitted, ignored or marked done), looked
    up by `snapshot.sourceId`; one missing from the cache stays;
  - every assignment activity while assignments are not synced, since registering its update token
    sends its content to the backend; class activities stay;
  - every activity while Live Activity is unavailable, with no update token registered.
- The rules are static functions over `RunningActivityFacts`, testable without ActivityKit:
  `endReason` (`instanceIdsToEnd` is its batch form) and `duplicateInstanceIdsToEnd`. `apply`
  asks `canStart` after the prune's await, since its snapshot was resolved before it.

## Alternatives

- Ending every activity that is not the current target: it ended every pre-started activity
  when the app came to the foreground, which
  https://github.com/tigerduck-app/tigerduck-app/pull/65 and
  https://github.com/tigerduck-app/tigerduck-app/pull/196 each fixed by removing the rule.
- No prune, leaving expiry to `staleDate` and end jobs: expired activities lingered on screen,
  so https://github.com/tigerduck-app/tigerduck-app/pull/76 restored the prune, and the rule
  with it.

## Consequences

- `LiveActivityCoordinatorTests` pins these functions, not the loop: a branch such as
  `else if !isCurrentTarget { await end(...) }` added to it would pass every test, so review
  loop changes against this record.
- A new end reason goes into `endReason`, and into `canStart` if it should also stop a start.
