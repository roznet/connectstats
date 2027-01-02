# Modern UI foundation

> What exists of the new UI layer (`ui-modernization.md` §4) and why it is built the way it
> is. Notes for the next agent; the plan and the screen specs stay in `ui-modernization.md`.

**Status (2027-01):** the only UI of the app. Built in issues #120 to #124, default since
2026-12-10; the classic UI, its switch and Google Maps were deleted in #197. "Legacy" below means
that deleted UI (last in tag 11.2, when you need to read it), or, as "legacy engine", the Obj-C
statistics code that is still in use. What was deleted and what replaced it: "The classic UI is
gone" below.

## Files

The code is Swift under `ConnectStats/src/UI/`, in the ConnectStats target (the abandoned
HealthStats target still lists the files; ignore it).
Tests are in `ConnectStatsTests/GCTestActivityRowBuilder.swift`, `GCTestModernUI.swift`,
`GCTestModernUIPerformance.swift`, `GCTestModernListParity.swift`, `GCTestModernSnapshots.swift`,
`GCTestActivityDetailBuilder.swift`, `GCTestActivityDetailStore.swift`,
`GCTestTrackChartSpecBuilder.swift`, `GCTestTrackGraph.swift`, `GCTestModernStats.swift`,
`GCTestModernStatsAnalysisScreens.swift`, `GCTestModernOneField.swift`, `GCTestNumberCard.swift`,
`GCTestStatsPeriod.swift`.

| File | Role |
|---|---|
| `Theme/Theme.swift` | `Theme` tokens: colours, radii, spacing, fonts, sport colour + SF Symbol per type, contrast table |
| `Theme/MetricFormatter.swift` | The only `GCNumberWithUnit` → text path (`FormattedMetric`) |
| `Bridge/ModelObserver.swift` | `RZChildObject` + notifications → coalesced `AsyncStream<ModelChange>` |
| `Bridge/ActivitiesSplitController.swift` | iPad: the Activities tab, the list beside the activity or under it in a narrow window |
| `Components/ChartPointChooser.swift` | A tap on a chart: the nearest dot and its row (`ChartPointRow`), or a button per bar (`chartColumns`) |
| `ViewModels/StatsPeriod.swift`, `Stats/StatsPeriodScreen.swift` | One week, month or year: what is in it, and its screen |
| `Components/ReadableWidth.swift` | Keeps phone-width screens to 800 pt in a wide window |
| `ViewModels/ActivityRowModel.swift` | Row view model |
| `ViewModels/ActivityRowBuilder.swift` | `ActivityRowInput` (read from `GCActivity`), `ActivityRowBuilder`, `L10n` |
| `ViewModels/PeriodSummary.swift` | `PeriodTotals.week` (wraps `GCHistoryAggregatedStats`), `PeriodSummaryBuilder` |
| `List/ListFiltering.swift` | `ListQuery` (search terms, chips derived from the search), `SportChip`, `ListFilter` |
| `List/ActivityListStore.swift` | `@MainActor @Observable` store: filter, observe, rebuild off main, row actions, refresh, `ServiceErrorReport` |
| `List/ModernActivityListViewController.swift` | Collection view list, search controller, swipe/context menu, refresh control, alerts |
| `Components/ActivityCardView.swift` | SwiftUI activity card (PR 116 layout), compare / ignored tags |
| `Components/ListHeaderView.swift` | Sport chips + "this week" card |
| `ViewModels/ActivityDetailModel.swift` | Detail view model: header + KPIs, metric groups, info, weather, health, laps |
| `ViewModels/ActivityDetailBuilder.swift` | `ActivityDetailInput` (read from `GCActivity`), `HealthItemSource`, `ActivityDetailBuilder` |
| `ViewModels/LapRowModel.swift` | `LapRowModel`, `LapRowInput`, `LapRowBuilder` (relative speed bars) |
| `ViewModels/ActivityMapModel.swift` | `ActivityMapModel`, `TrackSample`, `ActivityMapBuilder` (gradient buckets, lap markers, bounds) |
| `ViewModels/MapPointSelection.swift` | Full map tap and fastest km/mile: `MapPointIndex` (nearest point), `PointValueSeries` (10 s values), `MapSelectionData` (card text, fastest window) |
| `ViewModels/TrackChartModel.swift` | Chart card model and builder (provisional, see below) |
| `Detail/ActivityMapProvider.swift` | `ActivityMapProvider` protocol, `AppleActivityMap` (MapKit for SwiftUI), bucket colours |
| `Detail/ActivityDetailStore.swift` | `@MainActor @Observable` store: current activity, summary on main, map + chart on the worker |
| `Detail/ActivityDetailView.swift` | SwiftUI detail screen and its cards |
| `Detail/ActivityFullMapView.swift` | Full map screen |
| `ViewModels/ActivityPhotosModel.swift` | Library photos of an activity: `ActivityPhotoMatcher` (pure), `ActivityPhotosBuilder`, `PhotoMatchInput`, `PhotoPosition` |
| `ViewModels/PhotoGrouping.swift` | Photos on the full map: `PhotoGrouping` and `PhotoMapArea` (pure) |
| `Detail/ActivityPhotoLibrary.swift`, `Detail/ActivityPhotoViews.swift` | PhotoKit access behind `ActivityPhotoSource`; photo card, thumbnails and map markers |
| `Detail/PhotoViewer.swift`, `Detail/PhotoShareFile.swift` | Photo page (zoom, map); the shared file without its location, `PhotoShare` |
| `Detail/UITestPhotos.swift` | Drawn photos for the UI tests (`CS_PHOTOS`) |
| `ViewModels/TrackGraphSeries.swift` | Plain rows (`nil` = missing) for the track graph: stop breaks, smoothing in m/s, the legacy auto window |
| `ViewModels/TrackChartSpecBuilder.swift` | Rows → `ChartSpec` (line, scatter, steps, curve, lap and stroke bands), palette slots |
| `ViewModels/TrackGraphModel.swift` | `TrackGraphConfig` (what the user picked), `TrackGraphData` (read from the activity), `TrackGraphBuilder` → `TrackGraphModel` |
| `ViewModels/TrackGraphSource.swift` | Reads `TrackGraphData` through the legacy engine (series, best rolling, histogram, zones, cumulative difference, scatter pairing) |
| `ViewModels/LapDetailModel.swift` | Lap summary under the chart: lap row, values by category, swim lengths |
| `Detail/TrackGraphStore.swift` | `@MainActor @Observable` store for the track graph / lap screen, builds on the worker |
| `Detail/TrackGraphScreen.swift` | SwiftUI track graph, lap and swim lap screen (one screen), `TrackGraphStyle` |
| `Detail/ModernActivityDetailViewController.swift` | Detail tab host, pushes the full map and the track graph / lap screen |
| `../GCModernDetailBridge.{h,m}` | Obj-C: `groupedFields` for Swift (the detail's value groups) |
| `Number/NumberCardModel.swift` | `NumberRef` (a number that can be tapped), `NumberWay` (the ways it has), card and lap list models, `NumberCardBuilder` |
| `Number/NumberCardSource.swift` | Reads a number, its laps and the activities before it |
| `Number/NumberCardStore.swift`, `Number/NumberCardView.swift` | The open card of a screen; the card, `numberCard(_:actions:)` (beside or sheet), the lap by lap screen |
| `Number/NumberNavigator.swift` | Pushes what a number leads to, over the screen it was tapped on |
| `ViewModels/StatsControls.swift` | `StatsControls`: every slicing control of the stats screen as one value, to and from `GCStatsMultiFieldConfig` |
| `ViewModels/StatsSource.swift` | Reads the stats inputs through the legacy engine: buckets, current and previous period, trend, records, Fields |
| `ViewModels/StatsDashboard.swift` | Dashboard inputs, `StatsDashboardModel`, `StatsDashboardBuilder` (tiles, bars, trend, records) |
| `ViewModels/StatsAnalyses.swift` | Analysis card inputs, `StatsAnalysesModel`, `StatsAnalysesBuilder` (cumulative, performance, best rolling, derived history specs and legends) |
| `ViewModels/StatsAnalysesSource.swift` | Reads the four summary analyses through `GCModernStatsBridge`, in display units |
| `ViewModels/PerformanceLoad.swift` | Fitness and Fatigue (#209): `PerformanceLoad` (pure: load per calendar day, exponential averages), `PerformanceSource` (reads the loads, for the card, the screen and the one-field chart), `StatsAverageDays` |
| `ViewModels/StatsLists.swift` | Fields and Calendar view rows and their builders (comparison rules of the legacy cells) |
| `Stats/StatsStore.swift` | `@MainActor @Observable` store: controls, builds the view on screen on the worker |
| `Stats/StatsScreen.swift` | SwiftUI stats screen: control bar, options sheet, Dashboard, Fields, Calendar |
| `Stats/ModernStatsViewController.swift` | Stats tab host, pushes the analysis screens and the one-field screen |
| `ViewModels/OneFieldStats.swift` | `OneFieldConfig`, one-field inputs, `OneFieldModel`, `OneFieldBuilder` (scatter, history, histogram, performance specs, period rows) |
| `ViewModels/OneFieldSource.swift` | Reads the one-field inputs through `GCModernOneFieldBridge`, in the legacy history's units |
| `Stats/OneFieldStore.swift`, `Stats/OneFieldScreen.swift` | One-field store and screen, `ModernOneFieldViewController` host (pushed from Fields) |
| `../GCModernOneFieldBridge.{h,m}` | Obj-C: the calls of the classic one-field screen as data (history, scatter + regression, history graph, histogram, performance, periods) |
| `../GCModernStatsBridge.{h,m}` | Obj-C: best rolling curves without creating one, the summary analyses as data (`GCModernStatsAnalysis`), list filter of a period |
| `ViewModels/StatsAnalysisScreens.swift` | Options of the four analysis screens, their inputs, `StatsAnalysisScreenModel`, `StatsAnalysisScreenBuilder` (charts through `StatsAnalysesBuilder`, best rolling points) |
| `ViewModels/StatsAnalysisScreensSource.swift` | Reads the analysis screens through `GCModernStatsAnalysesBridge`, with their options |
| `Stats/StatsAnalysisStore.swift`, `Stats/StatsAnalysisScreen.swift` | Store and SwiftUI screen of one analysis: chart, legend, options sheet, best rolling points and rebuild |
| `../GCModernStatsAnalysesBridge.{h,m}` | Obj-C: the analyses with every legacy option (cumulative by unit, `GCStatsDerivedHistory`), best rolling months and activity of a point, `GCModernBestRollingRebuild` |
| `Calendar/DayMarkersBuilder.swift` | Dots per day for the month view (max 3, overflow flag), month interval with padding |
| `Calendar/CalendarStats.swift` | Day / week / month buckets of a day and the stats cards with their comparison cycle |
| `Calendar/CalendarStore.swift` | `@MainActor @Observable` calendar store: month, day, sport, segment, comparison; builds on the worker |
| `Calendar/MonthCalendarView.swift` | `UICalendarView` wrapped for SwiftUI, reloads only the days whose dots changed |
| `Calendar/CalendarScreen.swift`, `Calendar/ModernCalendarViewController.swift` | Calendar tab screen and host |
| `Settings/SettingsModel.swift` | Sections and rows of the settings form (normal, debug), `DebugTapCounter` |
| `Settings/SettingsStore.swift`, `Settings/SettingsScreen.swift` | Settings form and its store |
| `Settings/ServicesModel.swift`, `ServicesStore.swift`, `ServicesScreen.swift` | Services and accounts form, HealthKit source picker |
| `Settings/HealthSwitchStore.swift`, `HealthSwitchScreen.swift` | Garmin health switch: consent, new login, and deletion as a separate button |
| `Settings/ProfilesScreen.swift`, `HealthZonesScreen.swift`, `LogScreen.swift`, `DebugActionsScreen.swift`, `CacheScreen.swift`, `FilterSettingsScreen.swift` | Settings sub-screens |
| `Settings/ModernSettingsViewController.swift` | Settings tab host: pushes the sub-screens, help and blog in Safari, bug report flow |
| `../GCModernSettingsBridge.{h,m}`, `../GCModernServicesBridge.{h,m}` | Obj-C: every settings / services read and write with the legacy side effects, sign in and out through the unchanged request classes |

Colours: `ConnectStats/Media.xcassets/Theme/Theme*.colorset`, one per `Theme.ColorToken`.

## Theme

- Tokens are semantic (`card`, `textSecondary`, `accentInk`, `sportCycling`). Views never
  use a hex value or branch on the appearance.
- **Dark** is the PR 116 palette. **Light** is a proposal, chosen to pass AA, to be
  reviewed by Brice in the simulator:

  | Token | Light | Dark |
  |---|---|---|
  | background / card / cardBorder | `F4F5F8` / `FFFFFF` / `DDE1EA` | `0E1015` / `181B24` / `252A38` |
  | textPrimary / textSecondary | `12151C` / `596173` | `F5F7FA` / `8E95A9` |
  | accent (fill only) / onAccent | `E2FA48` / `0E1015` | same |
  | accentInk (text, lines) | `4A5A00` olive | `E2FA48` volt |
  | sport run, bike, swim, hike | `006DBE`, `D30000`, `8C6500`, `886532` | `98D3FF`, `FFA0A0`, `FFD466`, `C8A26A` |
  | sport fitness, ski back, ski down, other | `BA11B7`, `007683`, `636D74`, `596173` | `F169EF`, `00C9DF`, `BDC3C7`, `8E95A9` |
  | chart 1, 2, 3 | `2B59D1`, `00808F`, `C9471A` | `5B8CFF`, `38D9F5`, `FF8A5B` |
  | sleep deep, light (REM = chart 2, awake = chart 3) | `2443A8`, `4F78E0` | `3D63D6`, `7FA6FF` |

- `Theme.contrastPairs` lists every fg/bg pair the UI uses; `testThemeContrast` checks
  each in both appearances (4.5:1 text, 3:1 graphics). **Add a pair when a view starts
  using a new combination**, or the test proves nothing.
- Type pill and icon badge tint is `Opacity.pillTint = 0.10`. PR 116 used 0.14, which put
  dark cobalt (4.45) and violet (4.32) text under 4.5:1.
- Every sport colour except other is the legacy skin's
  (`ios14Skin` `kGCSkinKeyActivityCellDarkerBackgroundColor`): exact in dark, same hue
  darkened in light to pass 4.5:1 on the card. Only running, cycling, swimming, hiking,
  fitness, backcountry and downhill ski have a colour; every other type (walking, tennis,
  multisport, cross-country ski, ...) uses `.other`. The detailed type key is tried before the primary key (ski types have primary
  `winter_sports`). Unknown keys fall back to `.other`, never nil.

## MetricFormatter

- Conversion to the unit system and the digit count come from `GCUnit`, so numbers match
  the legacy UI.
- Plain decimal units (`GCUnit`, `GCUnitLinear`, `GCUnitInverseLinear` with no fraction or
  compound unit, not time format) are formatted in Swift with the **locale's** decimal and
  grouping separators. `GCUnit` prints `%.1f`, i.e. always `12.3`, wrong in French. The
  Swift path is also much cheaper than `String(format:)`, which matters for 10k rows.
  Tie-breaking is to-nearest-even on the scaled value; printf rounds the exact binary
  value, so a value like `0.15` can differ in the last digit from the legacy UI.
  `testFormatterMatchesGCUnitDigitsSweep` compares both on 20k values under 1000 and
  expects no difference; if it ever finds one, switch `fixed` to `String(format:)`.
- Everything else (durations, pace `mm:ss`, dates, `GCUnit` subclasses with their own
  formatting) is delegated to `formatComponents()`; a `.` in a purely numeric component is
  swapped for the locale separator. Text with letters (e.g. `5 ft 3 in`) is left as
  `GCUnit` printed it, so a `.` can remain there.
- Not thread safe (unit cache): one instance per build.

## Row builder

- `ActivityRowInput` is read from `GCActivity` once; the builder is a pure function of
  `(inputs, unit system, locale, calendar, now)`. Tests build inputs by hand, no database.
- **Missing is not zero:** a value that is nil, NaN/inf or `<= 0` is absent. Primary slots
  (distance, duration, pace/speed) are fixed and show a dash; the secondary strip (HR,
  elevation gain, power) lists only present values. Same rule as the legacy list.
- Pace vs speed caption follows `GCActivityType.isPacePreferred`, the same switch that
  picks the speed display unit.
- **Day rows** (`GC_TYPE_DAY`) use the generic card with distance and duration only, no
  time of day. On day activities the field flags carry health data
  (`altitudeMeters` = floors, `power` = cycling distance, `cadence` = steps, see
  `GCFieldsDefs.h`), so the input never reads them. Health-specific rows wait for the
  decision on server-side health data.
- Strings use keys `ui.*` in `Localizable.strings` (en, fr), read through
  `L10n.bundle(for: locale)` so a test can pick fr explicitly. `String(localized:)` would
  only follow the app language.
- Date text: "Today"/"Yesterday" relative to `now`, else `EEEdMMM` (`EEEdMMMy` for another
  year), then short time. Day and minute-of-day strings are cached per build: date
  formatting is the slowest step.

## Observation and the store

- `ModelObserver` attaches to the parents it is given (typed `RZParentObject` so tests can
  use a bare one) and observes `kNotifyOrganizerLoadComplete`, `...ListChanged`,
  `...Reset` → `.activitiesChanged`, `kNotifySettingsChange` → `.settingsChanged`,
  `GarminHealth.didChange` → `.healthChanged`.
  Organizer `notifyForString:` with an activity id → `.activityUpdated(id)`; note the
  organizer also sends the id when an activity is **added**, after it is already in
  `activities`, so "found in the organizer" does not mean "known". Two guards: a new
  activity in `registerActivity` also posts `kNotifyOrganizerListChanged` (only the
  modern screens observe it, so stats and calendar rebuild too), and the list store
  treats an id missing from its last build (`knownIds`) as a list change. Before both, a
  downloaded activity stayed off the modern list until the screen was recreated.
- Coalescing happens on main over `coalesceInterval` (0.1 s): `.activitiesChanged`
  absorbs row updates, duplicates dropped, last `.webStatus` kept.
- It detaches in `deinit`. The dependency holders do not retain children.
- `ActivityListStore.reload()` takes `organizer.activities` on main (the organizer swaps
  the array on its worker), builds and indexes off main (`build` is `nonisolated static`,
  used by the perf test), and publishes only the latest generation. A row update for a
  known id is rebuilt on main (one row), unless it reaches beyond the row: the activity's
  match against the filter changed (the organizer filter must follow) or it is in this
  week (the card's totals), which rebuild the list.
- The store rebuilds when the day changed since the last build (`refreshIfDayChanged`,
  called in `viewWillAppear`), so "Today" does not go stale.

## List screen and the switch

- `UICollectionView` list layout, diffable data source of **ids** (not models), cells by
  `UIHostingConfiguration`. A list change uses `applySnapshotUsingReloadData` (no diff on
  main); a content-only change reconfigures visible items.
- Header = the section's supplementary header (not pinned), a SwiftUI view that reads
  `store.header` through observation, so chips and card update without a list reload.
- Tap → `GCAppGlobal.focusOnActivityId`, i.e. the detail tab (iPhone) or the activity beside the list (iPad).
- The roots are built in `GCTabBarController.loadView` (iPad: see "iPad" below); `ui-architecture.md` has
  the shell.

## Night rows (issue #188)

Garmin's nights as slim rows between the activities (`ViewModels/NightRow.swift`,
`Components/NightRowView.swift`). Data: `GarminHealth.shared.days`, see `service-integrations.md`.

- A tap opens the [Day screen](#day-screen-issue-188).
- **A night is not an activity.** `ActivityListStore.ids` stays activities only (filters, stats, calendar, chips,
  compare, empty state); `items` is what the list shows, with ids `night-<date>`. Hence no swipe action, preview,
  comparison or total can meet one.
- **Placed by the moment of waking up**, so a clock change or a flight can't misplace one; shown with the
  clock of the night (`sleep_utc_offset_s`). Nights older than the last activity have no row, else the list would end
  with nights alone.
- Hidden while a search, a chip or the quick filter narrows the list, and with the setting "Nights in the list"
  (`CONFIG_LIST_NIGHT_ROWS`, only offered when there are health days).
- A night without data has no row. Only last night, not synced yet, has a quiet one, from 4 in the morning.
- Score and word are Garmin's and are said to be by VoiceOver. No good or bad colour on HRV or resting HR.
- A row is built when its cell shows (`nightRow(_:)`): the list build only places them, in the 50 ms budget.
- An Apple Health day row of the same date stays as it was: the night row has no steps, nothing is counted twice.

## Day screen (issue #188)

`Health/HealthDay*.swift`, builder `ViewModels/HealthDayModel.swift`. One date of Garmin's health data around its night, with
the day's activities. Pushed over the list (a night row) and the calendar (the night of the selected day, hidden while a
sport is chosen: `CalendarStore.night`).

- Numbers come from the synced days, so they are there offline. Curves (stages through the night, Body Battery) come from
  `health_day`: the kept answer first, then the server unless the day is complete. Without either the screen says so.
- **The day is the watch's** (`day_start_ts`): it decides which activities belong to it and the clock of the curves. The night has its
  own time zone. Without the server's answer, the phone's calendar.
- Points more than 30 minutes apart aren't joined; `unmeasurable` stages are a hole.
- Each value stands beside its 28-day average with the number of values. The score says "Garmin".
- The screen closes when the profile or the user changes (`HealthDayStore.onClose`).

## Health in Stats (issue #188)

A choice at the end of the sport menu, only there when there are health days (`Stats/HealthStatsStore.swift`,
`HealthStatsView.swift`, builder `ViewModels/HealthStatsModel.swift`). Apart from `StatsControls`: its sport goes to
the legacy engine, and health is no sport.

- 4 weeks, 3 months or a year, ending today. Sleep is a bar per night with the average of the nights, a bar per week over a year.
  HRV and resting HR are dots with the 7-day average, in front of the usual range ("Usual range" below).
- **A missing night is a gap**, never 0, and is counted in the caption. Not counted as missing: the nights before the first one, and
  last night when it isn't synced yet.
- The 7-day average needs 3 values, on the line and for the number on top, else there are only the dots. That number is the average up to today, with how many
  nights it has.
- With little history the axis starts at the first day, with at least 14 days.
- Weight is Apple Health's latest, as in the activity detail.

### Usual range (issue #209, part B)

`GarminHealth/GarminHealthUsual.swift` (pure), drawn by `HealthTrendCards`, which knows nothing of its screen: used in
Health stats and under the graph of the Performance screen, and easy to put elsewhere.

- **Range of a date:** average +/- 0.75 standard deviation of the daily values of the 60 days before its last 7. It moves
  with the date: a flat band would judge an old week by what is usual today.
- **HRV on the logarithm, the 7-day average too** (a plain one is always a little higher, so it would lean to "above").
  So this number can be a little under the 7-day average Claude gets from the server (`GarminHealthAverage`, plain).
- **Why 0.75** (`GarminHealthUsual.width`, the owner's choice, 2026-12-28; the plan had 0.5): with nights as alike as real ones (lag-1 correlation of 0.3 to 0.5), a
  simulation has 35 to 45% of days outside at 0.5 with nothing unusual, 15 to 25% at 0.75, 5 to 12% at 1. To look at
  again with a few months of data.
- 21 values at least, provisional until 60 days after the first value. A flat series still has half a unit each side.
- Below, within or above is decided on the rounded numbers, so that the words never contradict what is shown.
- **Performance screen:** same dates as the graph above, health or not, so a new user's month is a small part of six. It
  doesn't follow the zoom of the graph. Nothing at all without days (off, not offered) or without the graph, and no
  hint that health exists: the owner said no (2026-12-28). `needs_permission` keeps what is there.
- No good or bad colour, no single number, no "ready".

## Search, chips, quick filter (issue #121)

- **The organizer filter is shared state**: stats ("use filter", title = `lastSearchString`)
  and the calendar read `organizer.filteredActivities`. So the store owns it: each
  published build pushes the filter into the organizer **by id** (`filterMatching`), or
  `filterForQuickFilter` / `clearFilter`.
- Matching runs off main with `GCActivitySearch`, parsed on main first (its element cache
  is a lazily built global). The ids are applied on main in O(n) set lookups.
  `filterForSearchString`'s debug consistency log (stats drill-down count/sum) is bypassed;
  the debug state is cleared instead.
- **Chips compose with the search**: a chip is the type key as a search term (what the
  stats drill-down writes: `running weekof …`). The selected chip is derived from the
  terms, never stored (`ListQuery.selectedChip`), so chips and search cannot disagree
  (the PR 116 bug). Tapping replaces any type term and keeps the rest.
- **The selected chip matches by type** (issue #226), with the rule of the card and the stats
  (`GCActivityTypeSelection`, primary type), so the list and the card count the same sport. `ListSearch`
  does it: `GCActivitySearch` alone reads `running` as text and also finds a walk named "Running errands".
  Typed by hand the word lights the chip, so it is the chip. It stays text in quotes, and for a type the
  history doesn't have. The legacy list (`filterForSearchString`) still matches text.
- Quick filter = `CONFIG_QUICK_FILTER` (same key as the legacy list had), applied with the
  search, same rule as the organizer (`ignoreForStats(activityFocus)`: no days, no
  multisport parents, **no ignored activities**). Button only when
  `isQuickFilterApplicable`.
- Search bar applies after a 0.3 s pause, Return applies at once. A search the legacy list
  left in `lastSearchString` is picked up on start. `focusOnListWithFilter` sets the
  search. `kNotifyLocationRequestComplete` re-runs the search (`near me`).
- Debug mode is no longer toggled by typing the token in search: tap the version in the
  modern settings 5 times, on or off (works in App Store builds; no row does it).

## Actions, refresh, errors (issue #121)

- Swipe right: compare (mark/clear, `selectedCompareActivityIndex`, an **index** into the
  organizer's array as before). Swipe left: ignore/use (`skipAlways`, saved to the db).
  Not on day rows, as in the legacy list. The same actions are in the context menu, with
  Open. The long press preview is the detail screen itself (`ActivityDetailScreen`) on a store
  pinned to that row (`ActivityDetailStore(activityId:)`), so it needs no current activity.
- Compare is list state (`store.compareId`, read from `organizer.compareActivity()`, which
  drops the marker on the current activity), passed to the card at configure time; only
  the old and new rows are reconfigured. Ignored is row data (`ActivityRowModel.isSkipped`);
  toggling it rebuilds the list, since the "this week" card excludes ignored activities.
  Neither dims the card: dimming would put text under the contrast minimum.
- Refresh: pull → `searchRecentActivities` on the worker. The observer now attaches to
  `GCAppGlobal.web()`: statuses update the refresh title, `NOTIFY_END` ends it,
  `NOTIFY_ERROR` becomes `.webError` (never coalesced away) → resource-not-found offers to
  delete the current activity (by id), else `ServiceErrorReport` (same text as the legacy
  `reportServiceError`, but no alert when there is nothing to say). Alerts are only
  presented when the list is on screen, like the legacy list.
- `viewDidAppear` does what the legacy list did on appear (`ensureDetailsLoaded`,
  `startupRefreshIfNeeded`, spinner sync): with the modern list on, the legacy one never
  appears, so before #121 there was no startup refresh.
- `ActivityListStore.reload()` still reads `GCActivity` values off main while the organizer
  may update them (rows, `GCActivitySearch.match`, and now `GCHistoryAggregatedStats` for
  one week): an open question (thread safety vs the 8 ms budget), not fixed yet.
  What it shares with every other build, the caches of `GCField` and `GCFieldCache`, is locked: two
  reloads close together do run at the same time, and crashed when both registered a field.

## "This week" card

- `PeriodTotals.week(containing: now, …)` pre-selects the week's activities, then lets
  `GCHistoryAggregatedStats` (weekly buckets, `gcIgnoreModeActivityFocus`) sum them, so
  the numbers are the stats tab's. Week start = calculation calendar (setting). `now` is
  explicit; an empty week says so, no fallback to the last active week (PR 116 did).
- **No totals before `organizer.loadCompleted`** (issue #226): the list is first built from
  `gc_activities` alone, where elevation and the ignored flag are missing, so the card says
  "Loading…". The organizer sets the flag before it notifies: the other way round the card
  could read it too early and stay there.
- Follows the selected chip's sport, not the rest of the search. Count = count of the
  duration field (every activity has one; not every one has a distance).
- Tap → `GCAppGlobal.focusOnStatsSummary()`.

## Snapshot tests

`GCTestModernSnapshots`: in-house, no package. Fixed view models rendered in a
`UIHostingController` in a `UIWindow` (light/dark × small/AX3), compared with PNGs in
`ConnectStatsTests/Snapshots/` through `#filePath`, tolerance 0.5% of pixels. A missing
reference is recorded and fails once; `SNAPSHOT_RECORD=1` re-records. The folder is also
copied into the test bundle (folder reference, Resources phase): Xcode Cloud runs the tests
on a machine without the source tree, so there the references come from the bundle and
nothing is recorded. Only compared on 3x screens: on a 2x one (iPhone SE, one of the Xcode
Cloud simulators) the layout rounds differently, so the comparisons are skipped.
The host has `safeAreaRegions = []`: otherwise the status bar inset is applied or not
depending on when the host app's scene is up, and renders come out 54 pt taller in some runs.
`testAppearanceReachesRendering` checks the harness actually changes appearance and size.

UI tests (XCUITest, issue #152) drive these screens through `accessibilityIdentifier`s
(`activityCard-<id>`, `detailMap`, `trackGraph`, `statsScreen`, ...): keep them when
reshaping a screen, see `ui-testing.md`.

## Performance

`GCTestModernUIPerformance`: 10k invented activities and a night a day, build + index off main must be
< 50 ms, the main-thread snapshot of 10k ids < 8 ms. Budgets apply to optimized builds;
an -Onone test run asserts 10x and prints the time.

## Activity detail (issue #122, first PR)

- The detail is a tab on iPhone, beside the list on iPad. `focusOn*` go through
  `showDetailForCurrentActivity`.
- Store: the summary (`ActivityDetailInput` → `ActivityDetailBuilder`) is read and built on
  main, as the legacy detail; the map and chart need trackpoints (db read or download), so
  they are built on `GCAppGlobal.worker()` and published if still the current generation.
  An organizer update for the shown or compare activity id rebuilds; when the track becomes
  ready the summary is rebuilt once (laps and graphable groups need it). Series are read as
  converted copies (`dataSerieConvertedToUnit:`): `timeSerieForField` can return the
  activity's cached calculated serie, which converting in place would change for everyone.
  Coming back to the same activity keeps the map and chart; every queued track build bumps
  `generation`, so only the last one queued is published.
- **No track on the server (#176):** `isTrackUnavailable` replaces `isLoadingTrack` while the download is on hold
  (`service-integrations.md`). Detail, full map and track graph then show `TrackUnavailableText`. The full map
  takes this from the detail's store, and builds again when the track arrives while it is open.
- **No track will come (#234):** `hasNoTrack`, when the source can't send one (`trackCanBeDownloaded`). The detail then shows
  neither spinner nor text, only no map, chart or laps: `TrackUnavailableText` speaks of our server and of pulling to ask
  again, which is wrong here. `isLoadingTrack` is only for a track on the phone not read yet, or one that can be asked.
- **Known risk, same as legacy:** main (summary, auto-lap choice, `forceReloadTrackPoints`)
  and the worker (map, chart) read the same `GCActivity`, whose lazy caches are mostly not
  locked. The legacy detail shares it the same way; not made safe here.
- Pull to refresh awaits the reload: it ends at the next track publish, or after the
  download (`NOTIFY_END` then publish, or a web error) when one runs, with a 60 s safety
  timeout; `deinit` resumes any waiter.
- **KPI tiles:** the first four present of distance, duration, pace/speed, HR, elevation
  gain, power, calories. Missing or `<= 0` is absent, never a 0 tile. Metric groups come
  from `groupedFields` (via `GCModernDetailBridge`, because `GCActivity+Fields.h` imports the
  generated Swift header and cannot be in the bridging header) and keep the legacy rule:
  a related max of a weighted mean is shown in the primary's unit (max pace as a pace).
- **Health section is the extension point** for server health data: items come from
  `ActivityDetailInput.healthSources` (`HealthItemSource`). Today one source, the local
  weight at the activity date (legacy parity). Adding server data = one new source.
- **Laps:** same fields as the legacy lap cell; relative bar = lap speed / fastest lap speed,
  in the reference unit (m/s), so a pace unit never gives an inverted ratio. Swim laps with
  no distance are "Rest"; an active swim lap shows its stroke (only when the lap stores
  one: a missing stroke reads "Drill" in `directSwimStroke`) and, with a length count
  (`SumNumLengths`), the legacy "Int 3 · 4 len" title. The auto-lap choice is a menu (not for swims, as legacy); it calls
  `changeSelectedTo:` on main and rebuilds.
- **Map:** `ActivityMapBuilder` mirrors `GCMapRouteLogic`: value per trackpoint from
  `timeSerieForField` by time, moving average 10 for noisy fields over every valid point
  before thinning to 2000 points (as legacy), quantile buckets (4), inverted when lower is
  better. For a lower-is-better unit the moving average is taken on speed (1/pace) and
  inverted back, so it never averages paces (legacy averages the paces; changed on purpose,
  it only moves colours and the legend range). The window is samples, not time, so it spans
  different durations with smart recording. A pace of 0 or below (a stop) is missing on
  the map and the chart, smoothed or not. Thinning keeps the first point of every lap, so
  each lap gets its marker. Consecutive points with the same
  bucket make one `MapPolyline` segment, each starting at the previous end (no gaps).
  Compare activity = grey track behind (legacy colours by cumulative difference instead).
  Map type is remembered in `UserDefaults` (`net.ro-z.connectstats.modern.mapType`), not `CONFIG_USE_MAP`.
- **Map card tap:** the card is a `Button` around the MapKit map with hit testing off; MapKit
  still took the touch, so the full map never opened. A clear `contentShape` overlay on top
  takes it (found by the UI tests, #152). Keep it if the card is reshaped.
- **Chart card is provisional:** one track field over elapsed minutes, field menu, compare
  behind, y reversed when lower is better, tap opens the track graph screen (a group's graph button too). The series is
  thinned (every n-th point), never averaged: an averaged pace series is a wrong pace.
  Thinning can drop short peaks, so the card is not for reading extremes (max HR, power).
- Pushed screens (PR 1): legacy lap / swim lap and track graph through `GCModernDetailBridge` (a
  fresh track graph, not the inline graph's configuration). Replaced in PR 2 by `TrackGraphScreen`.
- **Full map: tap a point, fastest km/mile (issue #169):** `MapReader` turns a tap into a
  coordinate, and the provider also converts a point 44 pt away so the tolerance is a
  fingertip at any zoom. `MapPointIndex.nearest` scans every valid trackpoint (equirectangular
  distance; on an out and back the closest passage wins, the first on a tie); off the track clears. The card
  shows elapsed time and recorded distance at the point and every graphable track field, the
  colour field first, each **averaged over 10 s** around the point (legacy showed the raw
  1-second value of the colour field only; a single GPS second of pace is noise). Pace
  averages as speed (a mean over samples, so approximate for irregular recording); a stop (no value, or pace 0) and a field with no sample in the window
  are left out, never 0. The lookup data is built once per activity on the worker, the card
  is formatted on tap. Fastest km or mile (mile when the distance unit is miles) is a toggle
  in the map menu, computed on the worker with the legacy `calculatedRollingLapFor:` (needs
  `GCActivity+CalculatedLaps.h` in the bridging header); the window is a wide casing under
  the gradient with flags at both ends and a card with its time and where it starts
  ("not available" when the activity is too short). The
  point card wins over the fastest card while a point is selected. Camera does not move on
  tap (legacy recentred).
- Not carried over yet: map lap panel, scrubbing along the track (needs a selection binding
  on rzutils `ChartView`), single-lap map on the lap screen, inline graph style cycling and swipe; the list's long-press preview is still the
  legacy one; detail snapshot tests.

## Number card (issue #238)

Tap a number, see it another way. **A number opens its card. A graph, a lap or a row of a list opens its screen directly**, so
the card never adds a tap. In an activity: the tiles at the top, the groups, the weight, the values of a lap. In Stats: the tiles, the
values of the Periods view and of a period's screen, the weight ("Numbers in Stats" below).

- **To make a number tappable:** describe it with a `NumberRef` (field, primary type, place), open it on the screen's
  `NumberCardStore`, put `numberCard(_:actions:)` on the screen and take the actions from a `NumberNavigator`. Add
  `NumberTapMark`: what leads somewhere says so, and only that.
- **`NumberWay.available` alone decides the ways:** a graph when the activity has the track, laps and over time when at least two have the
  value.
- **Same sport = what the field's stats use:** the primary type, trail running with running, without ignored activities nor the values
  `standardFilterForField:` leaves out. So the card and the screen it opens agree
  (`testCardsAgreeWithTheActivityAndTheStats`). This activity's own value always shows.
- **The 12 end with this activity**, they aren't the 12 latest: an old activity is in its own card.
- **A gap is not a zero.** A stored 0 counts only where 0 is a value (elevation gain, temperature). Totals are bars from 0;
  the rest are dots between the lowest and the highest, a faster pace higher.
- **Same unit as where it was tapped**, the whole history included: the fastest speed of a run is a pace, as in its group. The stats screen
  of a maximum keeps the unit of the field.
- **Totals of calculated laps are not offered** (`lapsHave`): `accumulateFieldsFrom:` adds up the value of every point, which for
  the elevation gain is the altitude. The lap screen still shows that wrong number, without a card.
- **Beside or sheet by the width of the screen** (`NumberCardLayout`, 675 pt), not by the device, nor `.inspector`: that follows the size class,
  which is regular in the 500 pt beside the list on an 11-inch iPad. Beside, the card stays when a screen is pushed and follows the activity or the
  lap; a sheet closes first.
- **Everything is pushed over the screen**, the stats and another activity too (`ModernActivityDetailViewController(activityId:)`,
  which doesn't change the organizer's current activity). Switching tab or activity would lose the way back.
- The weather's temperature is plain: it isn't a field, so it has no stats.

### Numbers in Stats

- **A period is a `StatsPeriod`** (`ViewModels/StatsPeriod.swift`): its start and how the stats were cut (`Slicing`: sport, exact or primary,
  unit, calendar / rolling / to date, search). `StatsStore` and `OneFieldStore` keep the slicing **of what is on screen**, not of the
  controls, which can be ahead of it while a build runs. Reading it again gives the row's own numbers (`testEveryPeriodReadsAsItsRow`).
- **Rolling periods carry their reference date.** `GCStatsCalendarAggregationConfig.referenceDate` is "now" at each call: read twice, it
  gives two sets of periods, and a start that is in none of them.
- **Its value is read on main** from its own activities only (`StatsSource.bucket(of:)`), the 12 periods on the worker with the aggregation of
  the Periods view. Known limit: with rolling months from the 29th to the 31st, the very first period can miss up to 3 days.
- **An empty period is a real 0 for a total and a gap for an average**, and can't be opened.
- The highest and lowest of a period are text: the aggregation doesn't say which activity they are.
- **`StatsPeriodScreen`** is where a bar, a row of a field's screen and *Its activities* lead: the period's numbers, then its activities with the
  field it was reached from. Pushed, so the way back stays; the Activities tab searched on the period is one tap further, for calendar
  periods only (the list can't search the others).
- **The bars of the summary** are buttons over the chart (`chartColumns`), so VoiceOver has them too. Beside them, and on the title, a tap
  still shows the Periods view. The trend opens its field, cumulative: the same lines, for more periods.
- **Dots and nights are too small to be buttons:** `ChartPointChooser` takes the nearest to a tap, circles it, and `ChartPointRow` under the
  chart names it and opens it. It starts on the latest, so it works without the chart. It reads the plot with `.chartOverlay` from outside
  `ChartView`, which needs no change in rzutils.
- **A dot of the scatter is the activity that gave its y.** The dates come from `gradientSerie`, in the order of the points. Health
  measures have no activity, so no row.
- **Health:** a night or a dot opens its day. Not the sleep bars over a year: each is a week. `HealthDayViewController` opened from Stats
  pushes its activities; from the list and the calendar they go to the Activities tab as before.
- **Identifiers:** one on a card replaces those of everything inside it. Put it on the card's header (`HealthStatsCard.id`).

## Photos

The card under the map with the library photos taken during the activity.

- **Opt-in** (owner's decision, 2026-12-27): "Add photos to activities" in Services and accounts, off by
  default. iOS asks for access only then. The key is new (`ActivityPhotoLibrary.configKey`): the legacy
  `CONFIG_SHOW_PHOTOS` may hold an old value, which is no opt-in.
- **Dynamic**: looked up on the worker each time the activity shows. No photo, thumbnail or identifier
  is stored or sent. (The legacy photo code stored identifiers; it was never called and is deleted.)
- **Matching** (`ActivityPhotoMatcher`): 10 minutes either side, then only what is more than 2 km from the
  route is dropped. PhotoKit can't filter on location, and Apple's picker can't be limited to a date range,
  hence the library access. The end is the last trackpoint, as `endTime` can leave out pauses.
- **No track on the phone**: 2 km plus the distance covered, from the start. **Indoors**: time only.
- **Photos without a location** can't be judged: folded under a "Show" row, so that a picture saved from a chat
  doesn't pass for one of the activity. Screenshots are left out.
- **Selected photos only** (`.limited`): the card and the setting say that some may be missing.
  Use `authorizationStatus(for: .readWrite)`: the old call answers `authorized` for limited access.
- **Where it was taken** (`PhotoPosition`, issue #206): the photo's own location, else an estimate from the track at
  that time, between the two points around it. By time, never by the closest point (out and back). None before the
  start or after the end. An estimate is drawn dashed and labelled, and never goes on the full map.
- **Photo page** (`PhotoViewer`): `UIScrollView` zoom inside the page `TabView`, because SwiftUI gestures take the
  swipe. A 4096 px image is read only while zoomed in. **One map for all pages**, hidden while zoomed; its room is
  kept when one photo of the set has no position, so that the photo doesn't jump between pages. It works on the
  photos as they were when it opened: one deleted since says so.
- **Sharing** always leaves the location out (EXIF and XMP GPS), and the page says so under the map. The encoded
  picture is copied with `CGImageDestinationCopyImageSource`; `withoutLocation` checks the result and makes a
  JPEG when the location is still there (raw), so it never returns a file that has it. Only the GPS location goes:
  place names typed in the IPTC by another app and what a camera writes in its maker notes stay. A
  `UIActivityViewController`, as `ShareLink` can't leave out "Save Image", which needs a permission the app doesn't
  have. The temporary file goes at the next share or launch, not when the sheet closes: the app that got it may still
  be reading it.
- **Photos on the full map**: a toggle in the map menu, there only with a located photo, off at first
  (`net.ro-z.connectstats.modern.mapPhotos`). The provider reports metres per point (`onScale`), the screen groups
  (`PhotoGrouping`, a group sits at its first photo), the provider draws. The automatic camera frames all that is
  drawn, so it would follow the photos and the groups in a loop: `draw` holds the camera first, and moves it only
  if a photo is out of view. Images load once their marker comes within a screen of the view.
- **Taps**: the map's tap looks for a photo before a track point, and the marker has its own tap too, as it isn't
  known which of the two MapKit gives it to; opening twice is harmless.
- Tests give invented images through `ActivityPhotoSource`.

## Strength sets (issue #180)

Layers: header tiles (sets, reps, work time "of" duration, HR) → exercises card → sets of an
exercise → set screen (`TrackGraphScreen` with `setIndex`) → "as recorded in the file".
`ViewModels/StrengthSession.swift` (raw messages → sets), `ViewModels/StrengthModel.swift`
(`StrengthBuilder`), `Detail/StrengthViews.swift`.

- **Skipped** (owner's decision): 0 reps recorded **and** under 10 s (`StrengthSet.skippedBelow`).
  Shown as "Skipped – 0 reps", never hidden, so that a user can report a wrong one; left out of
  the totals. 0 reps for longer is a hold. No reps recorded is not 0.
- **Exercise**: rules ported from the server (`exercise_view` in `connectstats_mcp/detail.py`; keep
  them the same). Candidates and unknown are never merged with a named exercise.
- **Names**: `ConnectStats/exercise_names.json`, English only, a copy of the server's. To update:
  `python3 mcp_server/make_exercise_names.py <FitFileParser>/python/Profile.xlsx` there, then copy.
- **Weight** is shown in the unit of the file (`weightUnit`), not the app's: plates are kg or lb.
- **Heart rate** of a set: trackpoints in its time, weighted by time, a sample holding at most
  30 s. The server uses the watch's `split` instead, so it can differ by a beat or two.
- The laps card still shows if such a file has laps.

## Muscles worked (issue #194)

The "Muscles targeted" card, above the exercises card of a strength activity. Everything takes a list of
sessions: one for an activity, a period's for Stats. `ViewModels/MuscleTable.swift` (`Muscle`,
`MuscleTable`, `MuscleTally`: pure counting) -> `ViewModels/MuscleModel.swift` (`StrengthBuilder.muscles`,
text and shades) -> `Detail/MuscleViews.swift` (`MuscleCard`), `Components/BodyFigure.swift` (drawing).

- **Table**: `ConnectStats/exercise_muscles.json`, **gitignored**: the owner keeps it outside this repo and
  it changes over time, so the build phase "Exercise muscles" (`scripts/exercise_muscles.py`) writes it each time.
  With `EXERCISE_MUSCLES_EXPORT` set, any problem fails the build; without it (CI) the hand-written
  `exercise_muscles.sample.json` is used. `--check` is the release pre-flight.
- **Schema, version 1**: `version`, `revision` (of the content: anything saved from the table is stale when it
  differs), `muscles` (keys), `exercises` `{category: {number: [[main], [helping]]}}` with positions in `muscles`,
  `fallbacks` `{category: [[main], [helping]]}`, `notices` (licence texts to show). The app reads nothing from another
  version, with an unknown muscle or with one twice in an exercise: no card rather than a wrong one. Every muscle needs a case of `Muscle`,
  a shape, a name in both languages and an entry in the sample's `muscles`.
- **17 muscles**, the table's. The issue listed 19 with the shoulder in three parts, which the table can't tell apart.
- **Main and helping are never added up** ("15 + 12"). A helping set counts half, for the shade and the order only.
  Shades are relative to the most targeted muscle shown; a targeted one has at least the first shade.
- **Never guessed**: uncertain or unknown exercises, and those without muscles in the table, are counted in a note.
  Skipped sets are left out as elsewhere. No category fallback for warm-ups, cardio, bands, poses...
- **Wording**: *targeted*, never load, effort or recovery: the sets don't say how hard a muscle worked.
- **Drawing**: only the paths of MuscleMap / react-native-body-highlighter (MIT, notices in Settings >
  Licences, with those of the table), not the package: we need one colour, two figures and a tap. Converted once to M/L/C/Z. The upper glute shape is
  the abductors, the shoulder blade the shoulders. A tap takes the closest muscle within 9 pt.
- Tests must hold for the real table and for the sample: rules are tested on a table of their own.
- **Stats** (`Stats/MuscleStatsStore.swift`, `MuscleStatsCard`): the same card under the header of the
  dashboard, for strength (or fitness with its sub-types), over the week, month or year the header counts.
  `ViewModels/StrengthPeriod.swift` picks the activities and reads `gc_activities_strength_sets` (`database-schema.md`).
  - **The raw sets are saved, not the totals**: rules and table apply when the card is built, so nothing goes stale
    and `revision` isn't needed. The issue asked for a summary; the raw rows are as small.
  - Sessions never read come from the phone first (memory, track db, FIT file), one per turn of the worker. The rest is
    downloaded in batches of 15, by itself only with the setting for missing details on Wi-Fi, else with a button. A
    batch that brings nothing stops it until the user asks. Sessions that are no longer
    in what's on screen (another type or period) are dropped between two batches.
  - Never shown as complete when it isn't: "3 of 12 sessions not read yet", "Not targeted in the sessions read".
    Sessions from other services have no FIT file: "Without a record of their sets".
- Not yet: weight.

## Track graph, lap and swim lap screens (issue #122, second PR)

Spec: `ui-modernization.md` §5.2, decided with Brice 2026-12-03. One SwiftUI screen
(`TrackGraphScreen`) serves the track graph (tap on a graphable field or the chart card) and
the lap screen (tap on a lap: same chart, `lapIndex` set, the lap highlighted, the lap's
values under it, prev/next lap in the toolbar). For swims the lap screen also lists the
lengths with their stroke, and the strokes colour the chart.

- **Layers.** `TrackGraphSource` (worker, legacy engine) → `TrackGraphData` → pure
  `TrackGraphBuilder` → `TrackGraphModel` with a `ChartSpec` → rzutils `ChartView`. Every
  statistic is the legacy one (histogram 30 buckets, zone buckets, best rolling and its
  standardized curve, cumulative difference, scatter pairing by interpolation and the
  regression). The only computation done here is the smoothing, see below. Builders are unit
  tested on plain rows; nothing there reads `GCActivity`.
- **Only the selected view is computed.** Changing the view, field or axis rebuilds on the
  worker; `generation` drops stale builds, as in the detail store.
- **Missing is `nil`, never 0.** A non-finite value, a point with no value and a pace of 0 or
  less are missing. The standard filter drops speeds below `CONFIG_FILTER_SPEED_BELOW`, so a
  stop leaves no row at all: `breaking(at:)` inserts a missing row at every trackpoint x the
  serie lacks, for speed and pace only (a power or cadence of 0 is a value). Matching is by
  exact x, so both sides compute x the same way (tested on the distance axis). On the
  distance axis a stop repeats its distance: it takes no width, so there is no break and
  the smoothing window does not restart there, unlike on the time axis. A slow point dropped
  by the filter while still moving has its own distance, so it breaks the line on both axes.
- **Lap starts** are each lap's first trackpoint. A lap with no trackpoint starts where the
  next lap does (or at the end), so it has no band and its neighbours keep their ranges.
- **Smoothing** keeps the legacy sample window (auto = `estimateMovingAverageFor`, ported and
  tested against legacy; off, or 10 to 600 samples in the menu; second field fixed 10 when noisy) but
  averages in m/s and converts back to pace. A missing row restarts the window, so stops
  still break the line, and the first rows of a segment average what is there (legacy counted
  missing as 0 and dropped the first rows). Display only: no calculated track or cache
  changes.
- **Views** offered per field: line always; rolling best (no speed on a bike, `canHaveBestEfforts`) and histogram for speed, HR and
  power, not for swims (legacy list); time in zone when a zone calculator exists (for a lap:
  the lap's time over the activity's, same buckets); compare when a compare activity is
  set, for any field (legacy offered the cumulative difference from speed only).
- **Axes.** x is elapsed time or distance (display unit), never reversed. A pace axis is
  reversed and fits `.upTo(0.98)`; other axes fit everything. Power rolling best is on a
  linear x: rzutils has no log axis yet.
- **Colour.** The second field as colour uses the rzutils gradient; the legend names the ends
  (low/high, slow/fast) because `ChartView` fits the colours to the visible window, so fixed
  numbers would be wrong after a zoom. Palette slots are fixed in
  `TrackChartSpecBuilder.Palette` and filled by `TrackGraphStyle` from the theme.
- **ChartView keeps its zoom in `@State`:** the screen sets `.id()` from the chart identity
  (fields, second role, view, axis, lap), so a new chart starts unzoomed; changing smoothing
  or lap bands keeps the zoom.
- **Lap focus:** for a lap, the store calls `focusOnLapIndex:` after loading trackpoints, as
  the legacy lap screen; for a compound lap it reassigns shared trackpoints to that lap on the
  shared activity and is never undone (legacy behaviour). Known shared-state hazard: the
  modern detail's lap list and the bands read the same activity, so they see the reassigned
  laps after a compound lap was opened.
- **Lap values** come from `lap.availableFields(in:)` grouped by
  `GCFields.categorizeAndOrder` and the lap field mapping, converted to the display unit,
  category titles through `GCFieldsCategory.displayName(forCategory:)` (on main, its cache
  is not locked). A stored 0 is shown (0 m of ascent is a value), as legacy.
- Dropped on purpose (spec): the single-lap map on the lap screen, cumulative and buckets
  views, the legacy options screen.

## Stats screen (issue #123, first PR)

Behind the same switch: iPhone stats tab (`GCTabBarController.statsRootViewController`,
tab index 2); on iPad, a tab too (see "iPad").

- **State.** `StatsControls` is a value copy of `GCStatsMultiFieldConfig` (type, exact or
  primary type, view, period, lookback, period type, comparison, graph, list search). The store
  keeps both and converts on main, so the legacy drill-downs get the same slicing.
  `normalized()` keeps the combination valid (no "all" period outside Fields, the lookbacks
  each period offers in legacy, no to-date in Fields).
  Only the period is remembered between launches (#229; the rest of #101 is open), in
  `UserDefaults` and not with `configSet` + `saveSettings`: that announces a settings change,
  and `StatsStore` would rebuild all the statistics a second time. Stored at every change,
  one forced by `normalized()` included: leaving Fields on "all" stores year. A stored "all"
  (Fields only) opens the dashboard on year. The one-field screen's own
  period is not stored.
- **Control bar.** Type menu, view and period segments stay on top (`safeAreaInset`); the
  options sheet has the rest. Every legacy dimension is at most one tap further than today.
- **Numbers.** `StatsSource` reads everything through the legacy engine:
  `GCHistoryAggregatedStats` for buckets and the current and previous period (to the same
  point), `GCHistoryFieldSummaryStats` for Fields. The only sums done in Swift are the day by
  day totals of the trend and the maxima of the records, which the engine has no API for.
  Missing is `nil`; an empty bucket is a real 0 (nothing done that week) and is added by
  `StatsDashboardBuilder.filled`.
- **Dashboard.** Header with count and three tiles (distance, time, elevation gain) and their
  change against the previous period to the same point; bars of the last 12 weeks, 12 months
  or every year (the lookback control is for the Calendar view), peak in the accent; cumulative trend of this period against the
  previous one; records; analysis cards.
- **Records.** Longest distance, longest time, most elevation gain (activity known), and best
  efforts from the derived best rolling curves: run 1 km to marathon on speed, bike 5 s to
  60 min on power. `bestRollingAllTime` uses `groupedSeriesMatching`, because
  `derivedDataSerie:` creates and saves a serie. The activity of a best effort is found on
  tap only (it loads the tracks of one month).
- **Drill-downs.** The analysis cards open the modern analysis screens and the Fields
  rows the modern one-field screen (both below, part 2 step 2). Tiles, bars and the trend: "Numbers in Stats". The legacy summary page
  (`analysesController`) and cumulative graph stay in the bridge, unused by the modern tab.
- **Analysis cards (part 2 step 1).** Under the dashboard, in the legacy summary's order:
  cumulative, performance, best rolling, derived history. Each is a still `ChartView` with a
  legend, or the legacy "Not enough points"; "Pending..." until the first build. They are
  built after the dashboard on the same serial worker (`StatsStore.rebuildAnalyses`, own
  generation), and cleared only when the sport or the search changes.
  - Data: `GCModernStatsBridge` runs the legacy code and returns lines
    (`GCModernStatsAnalysis`): `cumulativeForField:` (the card's `rescaleWithinCalendarUnit`
    and `running:`), `bestRollingForField:year:date:` and `derivedHistoryForField:`.
    None calls `derivedDataSerie:`: a curve is looked up by key
    (`GCDerivedOrganizer derivedDataSerieForKey:`). The derived history lines come from
    `GCStatsDerivedHistory linesFor:maxPoints:`, which the legacy graph now uses too.
  - Cumulative: years (months under a year of data) laid over the current one, the newest six
    plus the best older one when it ends above them. Field menu: distance, time, elevation.
  - Performance: Swift, not the legacy averages: "Fitness and Fatigue" below.
  - Best rolling: this month, last month, this year, last year; the field menu lists the
    type's best rolling fields and also drives the derived history card (legacy shares one
    config). Speed is in the field's display unit (pace for running), from 400 m. Power is
    on a log x (`AxisSpec.scale`, rzutils PR 5), as the legacy default.
  - Tap: the card's modern full screen, on the card's field (below).
- **Charts.** rzutils `ChartView` with `interactive: false` (no zoom or ruler on a dashboard
  card) and the calculation calendar for the date ticks. Bars use `SeriesSpec.barWidth`, the
  y axis `AxisSpec.includesZero`, the x axis `.date(unit:)` (rzutils PR 4).
- **Every chart of the stats has an `.id()` with the extent of its data** (`ChartLayout.xExtent`).
  `ChartView` keeps its scroll in `@State`, and the data comes a moment after the choice that asked
  for it. An id from the choice alone restarts on the old data, then gets the new: going from history
  (dates) to distribution (values) stopped the app in 11.0 to 11.2 (#252).
- **Power.** Averaged across activities by time over the activities that have power, in the
  legacy engine itself (see `stats-graphs-modernization.md` §8). Tests in
  `GCTestModernStats.swift`, with golden aggregates of `test_activities_stats.db` in
  `ConnectStatsTests/golden/` (recorded when missing or with `GOLDEN_RECORD=1`).

## Analysis screens (issue #123 part 2, step 2)

One SwiftUI screen (`StatsAnalysisScreen`) and store (`StatsAnalysisStore`) per kind,
pushed from its card with the card's sport, `GCStatsMultiFieldConfig` and field. Same
layers as the cards: `StatsAnalysisScreensSource` (worker, legacy engine) → inputs → pure
`StatsAnalysisScreenBuilder`, which draws through `StatsAnalysesBuilder`, so **a screen with
its default options shows exactly its card** (tested against `test_activities_stats.db`).

- **Options** live in one value per kind (`Stats*ScreenConfig`), screen-local, not saved;
  the defaults are the legacy ones. They are in a sheet (toolbar button) and summarised
  under the chart title.
  - Cumulative: field (distance, time, elevation), unit (automatic as the card, week,
    month, year), periods shown (3, 6 + the best older one, all). The current one on top.
  - Performance: summable field (distance, time), multiplied by heart rate, power or
    nothing, lookback (3 m, 6 m, 1 y, all), days of the long and short term. The subtitle is
    the legacy description ("Performance Distance x Avg HR"). See "Fitness and Fatigue".
  - Best rolling: field, month (those with a curve, newest first), curves overlaid (month,
    previous month, year, previous year, all time; the card's four by default, at least
    one), log x for power (initial value from `CONFIG_POWER_CURVE_LOG_SCALE`, not written).
  - Derived history: field, method (max/trend, max, trend), drop, short and long x (the xs
    of the curves read, as the legacy pickers), lookback (1 to 12 months: "no lag" would
    read nothing), long and short term.
- **Bridge.** `GCModernStatsAnalysesBridge` holds the parameterised reads; the card
  methods of `GCModernStatsBridge` now call it with the card's options (so the golden
  analyses file guards both). Still never `derivedDataSerie:`: curves are looked up by key.
- **Interactive chart.** `ChartView` with zoom, scroll and the ruler. The ruler tolerance
  and narrowest zoom are per chart, in x units (`rulerTolerance`, `minimumSpan`): a day for
  daily performance points, half a period's day for cumulative, 1% of the extent on a
  linear best rolling x. The defaults (15, 30) are for seconds.
- **Best rolling points ("Best at").** `ChartView` gives no callback for the ruler, so the
  "value and activity" of the spec is a table: race distances (400 m to marathon) for
  speed, 5 s to 2 h otherwise, one value per shown curve. A value is the curve's own point
  within 1.5% (at least 15 m or 2 s) of the target, never interpolated; none is a dash.
  Tap a value: `bestRollingActivity(field:period:date:x:within:)` finds the activity on the
  worker (month curve directly, year and all time through `bestMatchingDerivedSerieFor:`;
  reads one month of tracks), then `focusOnActivityId`.
- **Rebuild analysis** (best rolling, the month shown): confirmation, then
  `GCModernBestRollingRebuild`, the legacy two stages (download the month's missing tracks
  with the derived calculation paused, then `rebuildDerivedDataSerie:`), driven by web end or
  error and `kNOTIFY_DERIVED_END`, with the stage shown. Unlike the legacy screen a
  notification moves only a running rebuild (legacy restarted one on any derived end while
  the screen was open). A web end leaves the download stage only when the tracks the rebuild
  asked for are there, or the web queue is idle (a failed download: it calculates without
  them and logs how many), so another request ending does not cut it short. The pause is
  lifted if the rebuild object goes away mid-download. No timeout.
- **Performance days are calendar days** (fixed in the legacy engine in this PR,
  `stats-graphs-modernization.md` §8): they used to start at the first activity's time of
  day and moved with the lookback. Now a lookback only adds or removes days, and the last
  values do not depend on it (tested).
- `GCStatsDerivedHistoryConfig setCurrentDerivedDataSerie:` with a field that has no
  curves keeps the current serie (it used to read past the end of the array);
  `availableDataSeries` reads the config's `derived` (the app's unless set, for tests).

## Fitness and Fatigue (issue #209, part A)

`PerformanceLoad.swift`, for the card, the Performance screen and the one-field chart, which
must agree. The classic UI and the watch thumbnail keep the simple averages of
`GCHistoryPerformanceAnalysis calculate` until #197.

- **Average:** each calendar day `value += (load - value) / N`, 42 days for Fitness and 7 for
  Fatigue, a rest day being 0. No shift of the long term. Chosen over fitted formulas or
  Garmin's load because none predicted better (see the issue), and the same for everyone.
- **From the first activity of the sport, never from the lookback**, or a day would change
  value with the days shown. The lookback only cuts the lines, and counts back **from today**,
  where the lines end: during a break they go down.
- **Scale:** 100 is the highest Fatigue of all the history of the sport, for the N chosen
  (`highestFatigue`), same for every lookback. One extreme week does compress the rest: on
  the sample database the 99th percentile is at 91 (running) and 75 (cycling).
- **"Still building up"** (card, screen, one-field) with fewer days of history than N.
- **Load of an activity:** `GCHistoryPerformanceAnalysis loadPerActivity`, field x scaling
  field. One without heart rate (or distance) **counts as rest**, as before; the screen says
  how many (`withoutLoad`). Only when no activity of the sport has the scaling field is the
  summable one used alone. That test is now over all the history, it was over the days read:
  a sport whose heart rate stopped a year ago goes down to 0 instead of switching to distance.
  Two activities with the same start time count once.
- Nothing is stored: no migration, no cache. 10k activities over ten years: about 15 ms in a
  debug build on a simulator. Golden values checked against a separate Python computation.

## One-field screen (issue #123 part 2, step 2)

Replaces `GCStatsOneFieldViewController` (and its popover `GCStatsOneFieldConfigViewController`
and the full screen scatter `GCStatsMultiFieldGraphViewController`), pushed from a row of
the Fields view. Those were deleted in #197.

- **Layers.** `GCModernOneFieldBridge` (Obj-C, worker) repeats the legacy controller's calls
  line for line → `OneFieldSource` → `OneFieldInput` → pure `OneFieldBuilder` →
  `OneFieldModel` (`ChartSpec`s + rows) → `OneFieldScreen`. No statistic is computed in
  Swift. Values stay in the unit the legacy history loads (global system; pace in min/km
  or min/mile), dates move to seconds since 1970.
- **State.** `OneFieldConfig`: `StatsControls` (calendar view: week/month/year, lookback,
  period type, comparison, bars or cumulative) + y field, x field, second chart
  (history / performance / histogram, legacy order). Opened from Fields as
  `configFromMultiFieldConfig:` does: calendar view, "all" becomes years, comparison in
  percent. Activity type, primary type and list search are inherited, not changeable here
  (as legacy).
- **Where each option is.** Period segments and the lookback menu on top; x picker in the
  scatter card header; second chart segments and bars/cumulative menu in its card; period
  type and comparison in the options sheet. Charts are interactive (zoom, ruler) in place,
  so the legacy full screen scatter has no equivalent screen.
- **From anywhere:** `OneFieldStore(field:organizer:)` opens it for a field and its sport, on the period last chosen in the
  stats. It reads the fields for the x picker itself, on the worker.
- **Parity, kept on purpose** (recorded in `golden/stats_one_field.txt` from the legacy code before it was
  deleted, and matched by `testGoldenOneFieldModern`; it can't be recorded again, so a mismatch is a
  bug or a deliberate change to explain, never a file to refresh):
  regression on the values as loaded (a pace regression is on min/km, not on speed); bars
  are the sum per period, or the plain mean of the activities' values for a field that
  does not sum (so a pace bar is the mean of paces, while the period row's average is
  total distance over total time); cumulative ignores the lookback; periods aggregate all
  activities, not the list search; performance is the card's (six months to today, #209);
  histogram 24 buckets (legacy drops the maximum value from the count).
- **Presentation changes.** Scatter points are one colour (legacy coloured them by date:
  `ChartView` colours lines, not points); bars of averages are a line broken where a period
  has no activity (legacy steps); histogram bars centred on their bucket; period comparison
  colour follows "better" by unit (legacy percent coloured any increase green, also for
  pace); the cumulative "(best)" older period is the lowest for a pace (legacy took the
  highest for every field, so the slowest period was called best). Period rows skip a statistic
  that is missing or 0, as the legacy cell (a 0 is never shown as a value).
- **To date.** The cut periods in colour, the full ones behind in grey (bars and lines).
  `cutOff` is read on main (`calendarConfig.cutOff` reads the app's organizer).

## iPad (issue #236)

Steps 1 and 2 (#237) of #235. The layout of each screen follows in later steps; here the screens are the iPhone's.

- **Tabs, one shell for both.** `GCTabBarController` is the root on iPhone and iPad. On iPad there is no
  Details tab: the Activities tab is `ActivitiesSplitController` (`GCActivitiesSplitController`), the list
  beside the activity. Stats, calendar and settings are full-width tabs. This replaces the two-column root
  whose bar buttons opened them in a column, and the three-column plan.
- **The device decides only that.** Everything else follows the window's width, which on iPad can be as
  narrow as a phone. Don't add a check on the device for a layout.
- **Settings is the last tab**, not a button: a button would be needed in every tab, and first run, the
  badge and `showServices` work as on iPhone.
- **Plain tab bar** (`UITabBarControllerModeTabBar`): with the tab sidebar there would be two sidebar
  buttons side by side, one for the tabs, one for the list.
- **The list beside the activity** from 800 pt (`minimumWidthBeside`), so every iPad in portrait but the
  mini. Below, the list floats over the activity, and is hidden if one is already open (`displayMode`). Set
  explicitly: left to the system, a mini in portrait squeezes both side by side. The preference is only set when
  the width crosses the limit, so a list the user has hidden isn't brought back by a layout.
- **Narrow window (collapsed split):** the list, and the activity pushed over it. `topColumn` keeps an
  activity the user opened, or a screen pushed over it, in view when the window shrinks; otherwise the
  list. The detail's navigation controller then sits in the list's stack, so
  `currentNavigationController` is the list's (Strava's sign in is presented from it).
- **Hiding the list:** the system's own sidebar button. No `displayModeButtonItem` of ours: it came out as
  a second, empty one that did nothing (#229).
- **An activity tapped in the calendar or the stats** goes to the Activities tab. The calendar and the
  stats stay as they were in theirs.
- **Garmin health and muscles are the same as on iPhone** (#237): the checks on the device were only staging. The
  switch is the account's, so health turned on on a phone shows on the iPad too. Texts say "this device".
- **A night opens its day in the list's column**, not over the activity: an activity of that day then opens beside
  it, and back is the list. In a narrow window the day is between the list and the activity, so "back from the
  activity" is when the detail has left the list's stack, not when the list shows.
- **Apple Health stays off on iPad** (`GCHealthKitRequest.isSupported`): what reaches an iPad, and how its activities
  match those already there, hasn't been checked. A wrong match gives duplicates.
- **All orientations, any window size:** no `UIRequiresFullScreen`. One window only
  (`UIApplicationSupportsMultipleScenes` is false): the organizer has one current activity.
- **Phone-width screens in a wide window** keep to `ReadableWidth.maximum` (800 pt): `readableColumn()`
  inside a `ScrollView`, `readableMargins()` on a `Form` or `List` (`ModernSettingsViewController` does it
  for every settings screen). The calendar's month is capped at 420 pt (`CalendarScreen.maxMonthWidth`):
  wider, `UICalendarView` shows the edges of the neighbouring months.

## The classic UI is gone (#197)

- **No switch.** `CONFIG_LEGACY_UI` and `CONFIG_MODERN_UI` are not read: someone who had switched
  back gets this UI, without a migration. Don't reuse either stored key for something else.
- **Obj-C that stays, and why.** `GCViewConfig` (choices shared by settings, stats, services),
  `GCStatsMultiFieldConfig`, `GCStatsDerivedHistory` and the `GCModern*Bridge` files: the statistics are
  still computed there. They hold no drawing code any more.
- **`GCTrackStats`, `GCTrackFieldChoices`, `GCTrackFieldChoiceHolder` live in `ConnectStatsTests/`.**
  No app code uses them, but recorded reference objects are checked through them. Don't bring them
  back in the app: the track graph is `TrackGraphSource`.
- **Google Maps**: package and key removed. Another map would be one more provider (`ActivityMapProvider`).

## Calendar and settings (issue #124)

- A tab each, on iPhone and iPad.
- First run and an incomplete profile open the services screen: `showSettingsServices` in
  `GCTabBarController`.
- The calendar reads `organizer.activities` directly (not the list filter), keeps its own
  sport choice, and opens an activity with `focusOnActivityId`.
- Settings stores have no write path of their own: every value goes through the two Obj-C
  bridges.
- **Few settings (#196).** A good default beats a setting. A removed setting's stored value is
  **not read any more**, so nobody stays stuck on an old choice, and there is no migration
  (`GCTestSettingsDefaults` stores the old values and checks that nothing changes). Fixed now:
  calendar periods (stats has its own picker), to-date up to the last activity, laps in actual
  time, bad values and bad accelerations filtered, no lap average adjustment, best curves
  computed, duplicates checked on import and on load. Data cleaning keeps its three limits.
- **Saved best curves are not recomputed** for a user who had changed the data cleaning switches:
  `GCDerivedOrganizer` skips what it has processed, so "Compute best for older activities" doesn't
  either. "Rebuild" in the best curves screen does, a month at a time. Changing a limit has the same effect.
- **Refresh at startup** is always on (`startupRefreshIfNeeded`), but nobody asked for it, so it
  must not interrupt: not when a service that is on is signed out (`canRefreshWithoutSignIn`: a sync
  opens the Garmin login, or shows an alert for Strava), nor offline (an alert at each launch). Not in the UI test fixture
  or in unit tests.
- **Field names** (language) is a debug row and applies in debug mode only: `setupFieldCache`
  ignores the stored choice otherwise. Set debug mode through `GCModernSettingsBridge`, which
  rebuilds the field cache.
- **Bug report**: what to send is asked for each report, never stored. The alert says what is in it;
  change the text when `createBugReportArchive` changes. The activities database also holds Apple
  Health values (`gc_health_measures`); Garmin's sleep and HRV are in their own file, not sent.
- Garmin's "Download activities" switch is `CONFIG_CONNECTSTATS_ENABLE` alone. `CONFIG_GARMIN_ENABLE`
  (the website) may still be true in old profiles, forced on by versions up to 11.2, and means nothing.
- Sign in: Strava's OAuth page is presented by the request from
  `GCAppGlobal.currentNavigationController` (the selected tab), so it works from a hosted
  SwiftUI screen unchanged.
