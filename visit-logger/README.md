# Visit Logger: works without signal

A small SwiftUI app for a field agent who visits shops all day and logs each visit,
often with no signal. Log a visit, see today's visits, and trust that nothing is lost
when the network drops.

## What it does

- **Today** screen: today's visits, newest first. Each row shows the shop, outcome,
  note, time, an optional shop-front photo, and its sync state:
  *Saved on phone, waiting to sync*, *Syncing…*, *Synced*, or
  *No connection. Retry 3 in 8s* (with a live countdown).
  A banner at the top says whether you're online and how many visits are waiting.
- **Log a visit** form: shop name, outcome (order placed / follow up / no sale /
  shop closed), a note, and an optional photo.
- Visits are saved to disk **before** the form closes, and survive app restarts.
- Sync goes to a fake server that behaves like a bad field connection. Failed uploads
  are retried with exponential backoff (2s, 4s, 8s … capped at 5 min) and right away
  when the connection comes back.
- A **Network test** panel (antenna button, top left) lets you simulate no signal and
  set how often the fake server fails, so you can watch retries without airplane mode.

Stretches done: shop photo, and unit tests (sync/retry logic and every ViewModel).
Not done: the screen recording.

## How to run

Requirements: Xcode 16 or newer (the project uses Xcode 16's folder-synced groups), iOS 17+ simulator.

```sh
git clone <this repo>
open VisitLogger.xcodeproj
```

Pick an iPhone simulator and press Run. No signing or accounts needed for the simulator.

To try the offline path:
1. Tap the antenna button and turn on **Simulate no signal** (or turn on airplane mode / disconnect your Mac's network).
2. Log a few visits. They show *No connection* and a retry countdown.
3. Quit the app from the app switcher and reopen it. The visits are still there.
4. Turn signal back on. Everything flips to *Synced* within a second or two.

### Unit tests

In Xcode press **⌘U** (Product → Test). Or from the terminal:

```sh
xcodebuild test -project VisitLogger.xcodeproj -scheme VisitLogger \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

The `VisitLoggerTests` target has 19 unit tests. CI runs them on every push (`.github/workflows/ci.yml`).

| File | Covers |
|---|---|
| `SyncTests.swift` | A visit is on disk before any network call; offline visits fail, back off (2s → 4s) and sync once the network returns; server errors are retried; reconnecting retries immediately; visits survive a restart; an upload in flight when the app died is re-sent; backoff is capped; JSON file round-trip. |
| `SyncStatusDescriptionTests.swift` | Sync status text and the retry countdown. |
| `ViewModelTests.swift` | Today shows only today's visits, newest first; summary and online/offline banner text; retry only offered for unsynced rows; pull-to-refresh and navigation; the form can't save without a shop name, passes every field to the service, and keeps what was typed if saving fails; network panel writes through and clamps the failure rate. |
| `MockVisitService.swift` | Test double the ViewModels are tested against. |

## Architecture: MVVM + SwiftUI

```
View  ──binds to──▶  ViewModel  ──calls──▶  VisitService (protocol)  ──▶  Repository / store / sync
(SwiftUI)            (@Observable)            LiveVisitService
```

- **Views** only render a ViewModel and forward user actions to it. No business logic,
  no direct access to storage or sync.
- **ViewModels** (one per screen) turn model data into display-ready text and state, and
  handle input. They depend on the `VisitService` protocol, not on concrete classes, so
  they're unit-tested with a mock. They don't import SwiftUI or UIKit.
- **Services**: `LiveVisitService` is the UI's single source of truth; it wraps
  `VisitRepository` (storage + sync), the fake server, NWPathMonitor and photo storage.
- **Models**: plain value types.

Everything is in one app target, in folders you can see in Xcode:

```
VisitLogger.xcodeproj
App/VisitLogger/
  App/VisitLoggerApp.swift          composition root: builds LiveVisitService + TodayViewModel
  Models/
    Visit.swift                     visit + sync status, and the payload sent to the server
    SyncStatusDescription.swift     how a sync state reads on screen ("Retry 3 in 8s")
  ViewModels/
    TodayViewModel.swift            screen 1
    VisitRowViewModel.swift         one row of screen 1
    LogVisitViewModel.swift         screen 2
    NetworkSettingsViewModel.swift  network test panel
  Views/
    TodayView.swift                 screen 1
    VisitRowView.swift              row with live sync badge
    LogVisitView.swift              screen 2 + PhotosPicker
    NetworkSettingsView.swift       network test panel
  Services/
    VisitService.swift              protocol the ViewModels talk to
    LiveVisitService.swift          real VisitService
    VisitRepository.swift           actor that owns visits: save, sync, retry
    VisitStore.swift                JSON file on disk, atomic writes; in-memory store for tests
    SyncAPI.swift                   server protocol + FakeSyncAPI (offline / flaky / dedupes by id)
    RetryPolicy.swift               exponential backoff
    NetworkMonitor.swift            NWPathMonitor
    PhotoStore.swift                photos saved as resized JPEGs on disk
VisitLoggerTests/                   unit tests (see above)
```

## How "nothing is lost" works

All in `VisitRepository`:

1. **Save first, sync later.** `add` writes to disk and only then returns. The network is never on the save path, so the form works the same with or without signal.
2. **Every status change is persisted**, so a restart resumes where it left off.
3. **Idempotent uploads.** Each visit gets a UUID on the phone, which the server uses to dedupe. If the app dies mid-upload, that visit comes back as *pending* on launch and is simply sent again.
4. **Never give up.** Failures back off exponentially but keep retrying; the connection coming back (NWPathMonitor) or the app returning to the foreground triggers an immediate pass. Swipe a row for *Retry now*, or pull to refresh.
5. **One upload at a time, oldest first**, guarded so overlapping triggers don't double-send.

Choices I made deliberately:
- **A JSON file instead of Core Data / SwiftData.** A field agent logs tens of visits a day; one atomic file write per change is simple, crash-safe and easy to test. I'd move to SQLite (GRDB) or SwiftData once there's history, search or multi-day data.
- **Fake server checks the real network.** It throws *No connection* when the phone has no network *or* the in-app switch is on, and fails a configurable share of requests when online, so both "no signal" and "flaky signal" get exercised.
- **Photos stay on the phone** as files; the payload only says a photo exists.

## What I'd do next

- **Real backend + background sync:** a URLSession client with the visit id as an idempotency key, and `BGTaskScheduler` / background URLSession so visits sync even if the agent never reopens the app.
- **Upload photos** separately via a background upload task, after the visit itself syncs (small data first, big data later).
- **Distinguish permanent failures** (e.g. 4xx validation errors) from temporary ones, and surface those to the agent instead of retrying forever. Add jitter to the backoff.
- **Edit / delete visits**, with conflict handling once the server can change them too.
- **Storage:** SQLite/SwiftData with migrations, prune old synced visits and photos.
- **UI tests** for the offline flow, and a camera capture option (PhotosPicker only today, since the simulator has no camera).
- **Auth, multiple agents, and a sync log** for support.
