# UI tests and App Store screenshots

> How the app is driven by XCUITest on an invented dataset, and how the App Store
> screenshots come out of the same journeys (issue #152). Modelled on flyfun-weather
> (`designs/references/ios-release.md` §A8 there).

## Pieces

| Piece | Where | Role |
|---|---|---|
| Showcase fixture | `ConnectStatsUITests/fixtures/showcase/` | `activities.db`, `track_<id>.db` (recent activities only), `settings.plist`. Committed, ~3 MB |
| Generator | `ConnectStatsTests/ShowcaseFixtureGenerator.swift` | Writes the fixture through the app's model code |
| Fixture tests | `ConnectStatsTests/GCTestShowcaseFixture.swift` | Record (`FIXTURE_RECORD=1`), leak guard, install + load, date shift |
| Fixture mode | `ConnectStats/src/UITestFixture.swift` (`@objc GCUITestFixture`) | Debug-only: install the fixture at launch, gate startup network and prompts |
| UI tests | `ConnectStatsUITests/` (target + shared scheme `ConnectStatsUITests`) | Base class, smoke journeys, store journey |
| Capture | `scripts/ios_screenshots.py` | Runs the store journey per device, exports `NN-screen.png` |
| Upload | `asc.py screenshots` / `stage --screenshots` | Checksum sync to App Store Connect (already existed) |

## The fixture

- **Invented, never derived from real data.** Every sample db in the repo is real (GPS,
  names, devices) and must not be used. The generator simulates a runner who also rides,
  swims, lifts, hikes and skis: two years (104 weeks to an anchor day), ~500 activities,
  a habit per weekday, seasons (southern hemisphere), a ski week in July, two races a year,
  a little progression. Deterministic: SplitMix64 with a fixed seed (not
  `Double.random(using:)`, whose output Swift doesn't promise).
- **Place: Sydney.** Runs and rides on Centennial Park's Grand Drive (an oval, ~3.6 km)
  and an inner loop, hikes in the Blue Mountains (Wentworth Falls), ski days at Thredbo
  (no GPS), swims and strength in "Sydney" (no GPS; recent strength has sets and heart rate). Chosen because the leak guard
  rejected New York, San Francisco and Vancouver: the real sample data has activities
  within 50 km of each. Routes are drawn in a local km frame (`Route`), not on real paths,
  so at close zoom a track can cut a corner.
- **Built with the app's code**, as the FIT importer does: `GCTrackPoint(coordinate2D:at:for:in:)`,
  `GCLap(summaryValues:starting:at:for:)`, `updateSummaryData`, a test-mode
  `GCActivitiesOrganizer` `registerActivity`, then `saveTrackpoints:andLaps:`. The schema is
  whatever the app writes today. Summary values are set from the simulation (distance,
  time, speed, HR, cadence, power, elevation gain/loss, max values, calories); the app
  fills only what is missing.
- **Ids** `__connectstats__9000001`..., `downloadMethod = FitFile`: the activities look like
  ConnectStats ones, and an activity without a track db never tries to download one.
  Locations are set, so the reverse geocoder never runs. Device meta: "Pacer 9".
- **Tracks only for the last 42 days** (28 activities): older ones are summary only (no
  map). Keeps the fixture ~3 MB; the screenshots use recent activities.
- **Settings**: one profile, no service, first run done, metric (app level, top of `settings.plist`). Written through `GCAppProfiles`.
- **Leak guard** (`FixtureLeakGuard`): fails if any fixture coordinate is within 50 km of a
  begin location or track point in the real sample dbs (`ConnectStatsTests/samples`,
  `connectstatstestapp/samples`), or if any activity name, place, username or device from
  them appears (exact, case-insensitive), or if `settings.plist` has a login. Generic
  names collide too ("Easy run", "Long run", "Sunday long run" did): rename, don't loosen.
  Record mode deletes a fixture that fails, so it can't be committed by accident.
  `testShowcaseFixtureIsInvented` runs on every local unit-test run. Xcode Cloud has no
  source tree when it runs the tests, so tests that read files of the repo are skipped there
  (`GCTestShowcaseFixture.skipWithoutSourceTree`).

Regenerate (then commit the folder):

```bash
TEST_RUNNER_FIXTURE_RECORD=1 xcodebuild test -project ConnectStats.xcodeproj -scheme ConnectStats \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -only-testing:ConnectStatsXCTests/GCTestShowcaseFixture/testRecordShowcaseFixture
```

Regenerate after a db schema change that existing databases get by migration only if the
migration matters to a screen; the app migrates the fixture on open like any user db.

## Fixture mode

- `CS_UITEST=1` + `CS_FIXTURE=<folder>` in the launch environment. `isActive` reads it only
  under `#if DEBUG && targetEnvironment(simulator)`: a Release build never does, and neither
  does a device (installing wipes Documents; a developer's phone holds real data). The
  ConnectStats **Debug** config defines `SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG` for
  this (before #152 no app Swift used `#if DEBUG`, and the flag wasn't set). HealthStats
  compiles the file without it (always inactive).
- `installIfRequested()` is the first call in `didFinishLaunching`: wipe Documents, copy
  the `.db` and `.plist` files, shift dates. Any failure is a `fatalError`: a UI test must
  never run on whatever the simulator had.
- **Dates move by whole days** so the newest activity is today (yesterday if its time of
  day is still to come): `gc_activities.BeginTimestamp` and in each track db `gc_track`,
  `gc_laps`, `gc_track_extra`, `gc_sets` `Time`. Add a column there if the fixture ever stores another
  date (weather, health).
- `CS_HEALTH=<file>` adds invented Garmin nights (`ConnectStatsUITests/fixtures/health/nights.json`, the shape of the
  server's `health_days`), moved so that the last is today's, with the curves of that last day. Only the tests that need them ask, so the
  App Store screenshots don't change.
- `CS_PHOTOS=1` gives the activities drawn photos (`UITestPhotos`): two side by side and one apart in Centennial
  Park, one without a location. Off otherwise, so no other test and no screenshot shows any.
- Gated while active: `handleAppRating`, the App Store review prompt
  (`startSuccessfulSwift`), `requireLogin`, background sync, push registration, remote
  status, the startup refresh, and the services screen that `profileRequireSetup` opens
  when no service is set up (`startWorkflow`). `firstTimeEver` is forced true, so no
  upgrade migration runs on the fixture: the UI tests never exercise those migrations.
- Not gated: pull to refresh still calls the services (none enabled, nothing happens);
  map tiles come from Apple's servers.

## Journeys

- Elements by `accessibilityIdentifier` only: `activityCard-<id>`, `nightRow-<id>`, `sportChip-<type>`, `healthDayScreen`, `dayPrevious|dayNext`, `statsType`, `statsType-<type>`, `statsHealth`, `weekSummaryCard`,
  `activityDetail`, `trackLoading`, `trackUnavailable`, `detailMap`, `detailChartOpen`, `kpi-<field>`, `metricGroup-<field>`, `metricGraph-<field>`, `lapValue-<field>`, `healthItem-<id>`, `numberCard`, `numberValue`, `numberClose`, `numberRelated-<field>`, `numberHistory-<0...11>`, `numberWay-graph|laps|overTime`, `numberLaps`, `numberLap-<n>`, `oneFieldScreen`, `lapRow-<n>`, `exerciseRow-<n>`, `setRow-<n>`, `muscleCard`, `muscleDrawing`, `muscleMetric`, `muscleRow-<muscle>`, `muscleNote`, `muscleUnread`, `muscleDownload`, `trackGraph`, `fullMap`, `mapMenu`, `mapShowPhotos`, `mapPhoto-<id>`,
  `photo-<id>`, `photoImage`, `photoMap`, `photoShare`, `photoClose`,
  `statsScreen`, `calendarScreen`, `settingsScreen`, `servicesScreen`, and `tab.activities|details|calendar|stats|settings`
  on the tab items. On iPad the system draws the tabs at the top and may drop the ids, so the helper falls
  back to the English title there; no `details` tab on iPad.
- Launch: orientation pinned (iPhone portrait; iPad landscape), `TZ=Australia/Sydney` (the fixture's zone, so times of day are
  as generated), `en-GB` language and locale (with the fixture's metric units).
  The stats period is pinned to week by a launch argument: it is remembered in `UserDefaults`,
  which installing the fixture does not reset.
- `SmokeUITests`: list, detail + track graph + lap screen, strength exercises + sets + set screen, an activity without a track, full map, stats, calendar,
  settings, first run (`testFirstRunOpensServices`, on a copy of the fixture with `config_last_used_version` at 0), photos (page, zoom, share sheet, full map), the number card and every way back from it (`testNumberCard`, `testNumberToItsHistoryAndBack`), the numbers of the stats (`testStatsNumbers`). Through the tabs on both. `testIPadPortraitAndRotation` goes
  through the iPad's tabs in portrait and turns it with a graph open, `testIPadPortraitHealth` through Garmin health there.
  `testMuscleStats` skips itself from 1 to 7 January: the fixture has no strength session yet that year.
- `ScreenshotUITests.testCaptureStoreScreenshots`: skipped unless `CS_SCREENSHOTS=1`.
  iPhone `01-list 02-detail 03-graph 04-map 05-stats 06-calendar`; iPad the same without
  `02-detail` (`01-list` shows the list and the detail side by side). Keep
  `EXPECTED`/`IPAD_SKIPS` in the script in step.
  A 3 s settle before each capture, 6 s for maps (tiles).
- Captures use `XCUIScreen.main.screenshot()`: on the iPad simulator `app.screenshot()` came
  out sideways and cropped. The screen capture is whole but in the panel's portrait buffer,
  so the script turns iPad PNGs a quarter left (`sips -r 270`): the iPad set is landscape
  2752x2064 (`asc.py` accepts either orientation). The capture's EXIF Orientation (8 on
  iPad) survives `sips`, and App Store Connect honours it, turning the shot a second time,
  so `export` strips the `eXIf` chunk from every PNG: the pixels are the truth.
- `goBack` takes the `BackButton` of the last navigation bar: on iPad the list column has
  its own bar.
- The map card needed a tap fix in the app (see `ui-modern-foundation.md`); `tap(_:until:)`
  retries a tap until the expected screen shows.

```bash
xcodebuild test -project ConnectStats.xcodeproj -scheme ConnectStatsUITests \
  -destination 'platform=iOS Simulator,name=iPhone 17'
python3 scripts/ios_screenshots.py [--if-changed] [--wait] [--device NAME] [--appearance dark]
```

## Screenshot script

Per device: boot, uninstall the app, status bar override (9:41, full; the iPad bar also
shows the host's date, which `simctl` doesn't override), appearance, run
the store journey with `TEST_RUNNER_CS_SCREENSHOTS=1` (xcodebuild strips the prefix),
clear the status bar, export attachments (`xcresulttool export attachments`), keep
`NN-*`, delete stale PNGs, fail on a missing screen. `manifest.json` records the commit
per device and appearance; `--if-changed` skips unless `CAPTURE_INPUTS` (modern UI,
theme colours, strings, fixture mode, `ConnectStatsUITests/`, the script) changed. Output
in `build/` (gitignored). `release-ios` asks before capturing (Step 7b).

## Not here

Localised screenshots, device frames, captions; weather and health data in the fixture;
derived best-effort curves (stats records) are not precomputed; CI does not run UI tests.
