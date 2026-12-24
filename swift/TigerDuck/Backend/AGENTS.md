# Backend

Rules for `swift/TigerDuck/Backend/`: the TigerDuck backend clients, its auth tokens, cloud sync,
push registration, the course catalog and `APIVersionGate`.

- Cloud sync reaches the backend through `PushCoordinator`.
- A request whose body carries the app version the backend stores for the device (the sign-in,
  the device register) sets `BackendRequest.reportsVersion`, so `APIVersionGate` knows from
  when an `app_version_retired` answer judges this build.
- `APIVersionGate.blocksRequests` stops the whole app until it is updated. `DemoRequestRefusal`
  applies it to every `URLSession`; a connection made any other way, as `LiveMailClient`'s, asks it
  itself.
- Every write the backend settles by time goes through `BackendClient.sendStamped`, which sends
  the edit's `age_ms` measured as the request goes out; no device time is sent or compared with a
  backend time. An automatic course colour is the one write sent with an `hlc`, a time the
  snapshot named.
- Add Course searches the term's catalog from the backend (`CourseCatalog/`) on the device and
  sends the school nothing, with no school query or fallback to one.
- Nothing derived from school data, the course and assignment uploads, goes before the
  sign-in's first pull from the backend is applied (`Sync/FirstPullGate.swift`).
