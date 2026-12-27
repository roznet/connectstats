# UI Modernization

> Rebuild the iOS UI layer, one screen at a time, in Swift on top of the existing model and
> services. The new UI uses a single modern visual design (the "Volt & Cobalt" look
> prototyped in PR 116, in light and dark). Once each screen is replaced, the legacy UI and the skin system are removed.

**Status:** phase 1 foundation and phase 2 (activity list) implemented behind the switch: skeleton in issue #120, parity in issue #121 (2026-12). Phase 3 started in issue #122: the detail screen and full map (first PR), lap, swim lap and track graph screens (second PR), iPad two-column split (third PR), all behind the switch. Phase 4 started in issue #123: stats dashboard (#137), the analysis cards on the summary (#139, part 2 step 1) and their modern full screens (part 2 step 2, §5.3); the one-field screen is next. Phase 5 (#124): modern calendar and settings on iPhone, then on iPad in the two-column split (calendar and settings in the list column, stats in the detail column; no three-column shell, owner's decision 2026-12-10). No cut-over before phase 6. See `ui-modern-foundation.md` for what exists and the decisions taken.
**Related:** `ui-modern-foundation.md` (what is built), `ui-architecture.md` (current UI), `swift-modernization.md` (language migration),
`data-model.md`, `service-integrations.md`.

---

## 1. Decision summary

| Question | Decision |
|---|---|
| Rewrite the app? | **No.** Model, importers, organizer, database and services stay as they are. Only the UI layer is rebuilt. |
| Build on PR 116? | **No.** PR 116 is used as the **visual spec** (screenshots, palette, SF Symbol mapping, layouts). Its code is not merged. |
| Keep old looks? | **No.** One design, in **light and dark** appearances following the system setting. The skins (Original, Dark, Dynamic, Native iOS13, 2021) go away with the legacy UI. |
| Maps | **Apple Maps only** at first, behind a map provider protocol so Google Maps can be added later without touching screens. |
| Calendar | Native **`UICalendarView`** month view with colour-coded activity dots per day, and a list below showing the selected day's activities or stats. No third-party library. Fallback: a custom SwiftUI month grid styled like it. |
| Features to drop | **None in stats and slicing.** Only presentation options and dead code are candidates. |
| How to ship? | Screen by screen, behind one "modern UI" switch for the whole app (owner, 2026-12), legacy screen kept until the new one reaches parity, then deleted. |
| UI technology | SwiftUI and Swift Charts for detail, stats, settings. `UICollectionView` + diffable data source with SwiftUI cells (`UIHostingConfiguration`) for long lists. Deployment target is iOS 26, so all of this is available. |
| Where logic lives | In Swift **view models** (value types) built from the existing model. Views do no aggregation, no unit conversion, no string building. |

---

## 2. Goals and non-goals

### Goals

1. Deliver the new visual design on every screen, iPhone and iPad.
2. Leave the code **simpler** than today: no `if skin` branches, no grid templates, no duplicated palettes.
3. Put a tested Swift boundary between UI and model: view models with unit tests.
4. Keep every feature users rely on (see the inventory in §5), or drop it deliberately and on record.
5. Correct units (metric/imperial via `GCUnit`), localization (en, fr), and light and dark
   appearances everywhere.
6. Smooth scrolling with large histories (10k+ activities) and no aggregation on the main thread.
7. Keep the depth of the statistics: every slicing dimension available today stays available
   (§5.3).

Rule: the new UI has no Garmin-direct features (login, Garmin settings rows, Garmin error
alerts). If a screen depends on a Garmin-only path, flag it and agree how to remove it or route it
through ConnectStats (see "Service modernization" in `swift-modernization.md`).

### Non-goals

- Migrating `GCActivity`, `GCActivitiesOrganizer`, `GCField`, the database or the service layer.
  These follow `swift-modernization.md` on their own schedule.
- Changing sync, duplicate handling or import behaviour.
- New analytics. The dashboard re-presents data the app already computes (§5.4).
- FitFileExplorer (macOS). Out of scope.

---

## 3. Current state (what we are replacing)

Facts from the code as of 2026-11:

- **Navigation shell** is built in code. `GCTabBarController` (iPhone, 5 tabs: List, Detail, Stats,
  Calendar, Config) and `GCSplitViewController` (iPad, list + detail only) are both picked in
  `GCAppSceneDelegate.swift`. Cross-screen navigation goes through the `GCAppActionDelegate`
  protocol (`focusOnActivityId`, `focusOnListWithFilter`, `focusOnStatsSummary`, ...), forwarded by
  `GCAppGlobal`.
- **Three rendering paths per screen**: legacy `GCCellGrid` (132 references in 28 files), the
  2021 Swift cells (`GCCellActivity`, `GCCellFieldValue*`), and branches on
  `[GCViewConfig is2021Style]` (11 call sites in 6 files).
- **Theming**: `GCViewConfigSkin` with 5 skins, string-keyed dictionaries, cached in a static
  `_skin` in `GCViewConfig.m`. `ios13Skin` and `ios14Skin` both set `skinName = kGCSkinNameDark`
  (an existing bug).
- **Updates**: screens `attach` to `GCActivitiesOrganizer`, `GCWebConnect` or `GCDerivedOrganizer`
  (RZChildObject, `notifyCallBack:info:`) and also listen for `kNotifySettingsChange`,
  `kNotifyOrganizerLoadComplete` and `kNotifyLocationRequestComplete`. Heavy work runs on the
  `GCAppGlobal` worker queue.
- **Localization**: `en.lproj` and `fr.lproj` `Localizable.strings` (317 entries each).
  `CONFIG_LANGUAGE_SETTING` only changes field-name language, not the UI language.
- **Units**: `CONFIG_UNIT_SYSTEM` applied via `[GCUnit setGlobalSystem:]`. All display goes through
  `GCNumberWithUnit`.
- **Tests**: `GCTestUserInterface` covers skin key parity and stats-config cycling. Snapshot
  tests (FBSnapshotTestController) exist only in the separate `connectstatstestapp`. No view
  controller or UI tests in `ConnectStatsTests`. CI builds only, runs no tests.

---

## 4. Target architecture

```
┌──────────────────────────────────────────────────────────────────┐
│ Views (Swift)                                                    │
│   SwiftUI screens, Swift Charts, SwiftUI cells in collection     │
│   views. Read Theme tokens. No model access.                     │
├──────────────────────────────────────────────────────────────────┤
│ View models (Swift value types, @MainActor stores)               │
│   ActivityRowModel, ActivityDetailModel, PeriodSummary, ...      │
│   Built by builders that are pure functions → unit tested.       │
├──────────────────────────────────────────────────────────────────┤
│ Adapters (Swift)                                                 │
│   ModelObserver: RZChildObject attach + NSNotification → async   │
│   change stream. Builders run off the main thread.               │
│   Formatting: GCNumberWithUnit, GCUnit, String(localized:).      │
├──────────────────────────────────────────────────────────────────┤
│ Model and services (Obj-C, MRC, unchanged)                       │
│   GCActivitiesOrganizer, GCActivity, GCHistoryAggregatedStats,   │
│   GCHistoryFieldSummaryStats, GCDerivedOrganizer, GCWebConnect   │
└──────────────────────────────────────────────────────────────────┘
```

### 4.1 Theme

- A Swift `Theme` namespace of **semantic tokens**, e.g. `Theme.Color.background`, `.card`,
  `.cardBorder`, `.textPrimary`, `.textSecondary`, `.accent`, `.sport(_ type: String)`,
  `Theme.Radius.card`, `Theme.Spacing.m`, `Theme.Font.metricValue`.
- Colours live in the asset catalog as **named colours with light and dark variants**, and the
  app follows the system appearance. Views never branch on the appearance themselves.
- Dark variant: the PR 116 palette (`#0E1015` background, `#181B24` card, `#252A38` border,
  volt `#E2FA48`, cobalt `#5B8CFF`, cyan `#38D9F5`, coral `#FF8A5B`).
- Light variant: has to be designed, not derived. Constraint: volt `#E2FA48` has almost no
  contrast on white, so in light mode volt is only used as a **fill** (with dark ink on top, as
  the PR 116 weekly card already does), and accent **text and lines** use a darker token
  (`accentInk`, an olive or the cobalt). Each token pair must pass WCAG AA (4.5:1 for text,
  3:1 for chart lines) in both appearances. Phase 1 includes a small contrast test over the
  token table.
- Fonts use text styles (`.body`, `.caption`, ...) with `monospacedDigit()` for numbers, so
  Dynamic Type works.
- Graph colours needed by existing RZUtils graph code (`GCSimpleGraph*`) during the transition are
  read from the same tokens through a small `@objc` bridge.
- `GCViewConfigSkin` is not extended. It is deleted in phase 6.

### 4.2 Observation bridge

- `ModelObserver` (Swift, `NSObject`, conforms to `RZChildObject`) attaches to the organizer, web
  and derived organizer, and observes the relevant notifications. It publishes a coalesced
  `AsyncStream<ModelChange>` (`.activitiesChanged`, `.activityUpdated(id)`, `.settingsChanged`,
  `.webStatus(...)`).
- Each screen owns an `@Observable @MainActor` store. On change it runs its builder on a
  background task and publishes the resulting view model. Organizer per-activity callbacks
  (`stringInfo != nil`) map to targeted row updates, not full reloads.
- MRC note: the observer is Swift (ARC). It must `detach` in `deinit`, since the RZUtils
  dependency lists hold weak/unretained references.

### 4.3 View models and builders

Builders are pure functions `(model inputs, unit system, locale, now) -> ViewModel`. Passing
`now` explicitly makes period logic testable and removes the "anchor on last activity" hacks
seen in PR 116.

| View model | Source | Used by |
|---|---|---|
| `ActivityRowModel` | `GCActivity` summary fields, type, date, location | List, calendar day list |
| `ActivityDetailModel` | `GCActivity`, `groupedFields`, weather, laps, `GCTrackStats` | Detail |
| `LapRowModel` | `GCActivity.laps`, auto-lap choice | Detail, lap screen |
| `PeriodSummary` | `GCHistoryAggregatedStats` / `GCHistoryAggregatedDataHolder` (sum, count, max, cutOff for to-date) | List header, calendar cards, stats dashboard |
| `SeriesModel` | `GCHistoryFieldDataSerie`, `GCSimpleGraphCachedDataSource` inputs | Stats charts |
| `BestEffortsModel` | `GCDerivedOrganizer` best-rolling series | Stats |
| `SettingsModel` | profile config keys | Settings |

Rules:
- Every displayed number is a `GCNumberWithUnit` converted to the user's unit system, formatted
  by one shared `MetricFormatter`. No `"%.1f km"`.
- Every string goes through `String(localized:)` with keys in `Localizable.strings` (en, fr).
- No aggregation code is written that `GCHistoryAggregatedStats`, `GCHistoryFieldSummaryStats` or
  `GCDerivedOrganizer` already provide. The one new piece is per-day buckets, today embedded in
  `GCCalendarDataSource` (`GCCalendarDataDateMarkers`), which is extracted into a reusable builder.

### 4.4 UI technology per screen

| Screen | Technology | Why |
|---|---|---|
| Activity list | `UICollectionView` (list layout) + diffable data source, cells via `UIHostingConfiguration` | Proven scrolling over thousands of rows, SwiftUI cell code, cheap targeted updates |
| Activity detail | SwiftUI `ScrollView` with sections; map through `ActivityMapProvider` (§4.6) | Static, layout heavy |
| Track graph, lap, swim lap | SwiftUI + Swift Charts | Replaces `GCSimpleGraphView` gestures with chart selection |
| Stats | SwiftUI + Swift Charts | Dashboard plus drill-downs |
| Calendar | `UICalendarView` (wrapped for SwiftUI) + SwiftUI day and period panels below | Native iOS look, no dependency, removes Kal (§4.7) |
| Settings | SwiftUI `Form` | Mostly standard rows |

### 4.5 Navigation shell

- Keep `GCTabBarController`, `GCSplitViewController` and the `GCAppActionDelegate` protocol, so
  `GCAppGlobal` callers (Spotlight, quick actions, URL handling) keep working unchanged.
- Each tab gets a factory: `ModernUI.isEnabled ? ModernListHost() : legacyList`.
- iPad: the modern UI uses a three-column `UISplitViewController` (sidebar: list, stats,
  calendar, settings; supplementary: activity list; secondary: detail). Today iPad has no stats or
  calendar tab and `focusOnStatsSummary` is a no-op there. Fixing that is in scope.
  **Superseded (2026-12-10):** the owner kept the two-column split; the modern calendar,
  settings and stats open from the list's bar buttons (`ui-modern-foundation.md`, "iPad").

### 4.6 Maps

Apple Maps only in the new UI, behind a provider protocol so Google can come back later as one
new type, without changing any screen:

```swift
protocol ActivityMapProvider {
    func makeView(for model: ActivityMapModel) -> AnyView        // or a UIView for UIKit hosts
    func update(_ view: AnyView, with model: ActivityMapModel)
}

struct ActivityMapModel {          // built by a builder, unit tested
    var track: [Segment]           // coordinates + gradient value per segment
    var laps: [LapMarker]          // markers, fastest-unit markers, or none
    var compareTrack: [Segment]?   // compare-activity overlay
    var selectedPoint: TrackPointInfo?
    var mapType: MapType           // standard, satellite, hybrid
    var wind: WindInfo?
}
```

- `AppleActivityMap` (MapKit for SwiftUI) is the only implementation at first.
- All map logic (gradient colours, lap markers, nearest-point lookup for tap selection) lives in
  `ActivityMapModel` builders, not in the provider, so a second provider only draws.
- This mirrors the split the legacy code already has (`GCMapViewController` with
  `GCMapAppleViewController` and `GCMapGoogleViewController`), with the logic moved out of the
  view controllers.
- The GoogleMaps package stays until phase 6, when the legacy map code is deleted. It is then
  removed from `Package.resolved` unless a Google provider has been written by then.

### 4.7 Calendar

**Functional requirement.** Two parts on one screen:
1. A **month view** that shows, for each day, which activities happened, colour coded by
   activity type.
2. Below it, a **customised list** for the **selected day**. It shows either the day's
   activities or the stats, switched with a segmented control. Tapping a day in the month view
   selects it and refreshes the list.

That is the whole scope. The other legacy day-tile modes (distance %, duration % arcs, numbers in
the tiles) are not carried over.

**Month view: `UICalendarView`.** iOS has a native month calendar, `UICalendarView` (UIKit,
iOS 16+). SwiftUI has no month view with content per day (the graphical `DatePicker` is a picker
only), so it is hosted with `UIViewRepresentable`. It provides:
- The system calendar look, month paging, accessibility and Dynamic Type for free.
- Day selection with `UICalendarSelectionSingleDate`. Its delegate drives the list below.
- Per-day **decorations**. The built-in `.default(color:size:)` draws a single dot, which is
  enough for one activity. Days with several activities use `.customView` to draw one dot per
  activity (capped at 3 or 4, then a "+"), each in its sport colour from the theme.
  The custom view must size itself (frame and `intrinsicContentSize`): `UICalendarView` does
  not lay it out with Auto Layout, and a constraint-sized `UIStackView` came out zero-sized,
  so multi-activity days showed nothing (`DayDotsView` draws its dots). Day keys are plain
  `DateComponents(year:month:day:)`: `Calendar.dateComponents` also sets `isLeapMonth`, which
  keeps `==` but changes the hash, so dictionary lookups missed.
- `calendar.firstWeekday` set from the app's first-day-of-week setting.
- `calendarView(_:didChangeVisibleDateComponentsFrom:)` to load the markers of the newly
  visible month, and `reloadDecorations(forDateComponents:animated:)` to refresh only the days
  that changed when the organizer updates.
- Styling is limited to tint and fonts, which suits the goal of a native look.

**List below: SwiftUI**, under the month view in the same screen.
- **Activities** segment: activity cards for the selected day (same card and swipe actions as the
  activity list). Tap opens the detail. Empty day: a short empty state.
- **Stats** segment: the selected day's totals, then the week and the month that contain that
  day, each compared with the previous week/month (percent, difference or value, as today).
- The segment choice is remembered.

**Data.** A `DayMarkersBuilder` (extracted from `GCCalendarDataSource`'s `GCCalendarDataDateMarkers`)
returns, for a month, the list of `(activity type, colour)` per day. The stats segment uses
`PeriodSummary` for day, week and month. Both builders are unit tested.

**Fallback.** If `UICalendarView` turns out too limiting during phase 5 (for example the dots
are too small to read the colours), the fallback is a custom SwiftUI month grid
(`Grid`/`LazyVGrid`) styled like the native calendar, a few hundred lines. Third-party calendars
(HorizonCalendar, JTAppleCalendar) were considered and rejected: they add a package to keep
pinned (see the ZIPFoundation note in `CLAUDE.md`) for little gain over either option.

### 4.8 File layout

New code goes under `ConnectStats/src/UI/` with one type per file:

```
ConnectStats/src/UI/
  Theme/            Theme.swift, MetricFormatter.swift, Colors in Media.xcassets/Theme/
  Bridge/           ModelObserver.swift, ModernUI.swift (switch), ThemeBridge.swift (@objc)
  ViewModels/       ActivityRowModel.swift, PeriodSummary.swift, ... + *Builder.swift
  List/  Detail/  Stats/  Calendar/  Settings/  Components/
```

Adding files to `project.pbxproj` is expected and fine.

---

## 5. Screen specs

Each screen lists what the **current** UI does (the parity checklist), and what the new screen does.
Policy (decision D5): nothing in statistics, slicing or analysis is dropped. Only presentation
options made obsolete by the single design, and dead code, are removed. Each one is named below.

### 5.1 Activity list

**Status:** checklist implemented in issue #121 (iPhone, behind the switch). Two items are
partial on purpose: the long-press preview reuses the legacy preview controller until the
detail screen brings the map provider (§4.6), and the debug-mode switch in settings is
shown in tester builds (and whenever debug is on) only.

**Current features (parity checklist)**
- Keep: one row per filtered activity, day/health rows for `GC_TYPE_DAY`.
- Keep: tap opens detail (`focusOnActivityAtIndex`).
- Keep: pull to refresh (`searchRecentActivities`), refresh title shows web status.
- Keep: per-service error alerts. "Deleted activity, delete in app too?" on resource-not-found.
- Keep: search bar with the full search syntax (`GCActivitySearch`): field comparisons
  (`dist > 10 km`, `heart < 150`, `pace < 5:00`), dates (month, weekday, year, `weekof`),
  `near [me] [distance]`, quoted phrases, substring fallback.
- Keep: quick filter (day vs activities) when applicable.
- Keep: mark/clear **compare activity** and **ignore/use** (`skipAlways`). Today these are grid
  cell buttons. Redesign as swipe actions and context-menu items.
- Keep: long-press preview (map or graph) with "Open". Redesign as a SwiftUI context-menu preview.
- Keep: `focusOnListWithFilter` entry point (used from stats and calendar drill-down).
- Hidden: typing the debug token in search toggles debug mode. Keep, moved to settings.
- Drop (presentation only): extended display (3 vs 4 rows) and `CONFIG_SHOW_PHOTOS` (the images
  cell is never called). The new card has one layout.

**New screen**
- Header: sport filter chips (types ordered by frequency) and a "this week" summary card
  (`PeriodSummary` for the current week, `now` explicit, no fallback to old data). Tap opens stats.
- Sport chips and search **compose**: the chip adds an activity-type term to the active search
  rather than replacing it, and the chip state is derived from the search, so the two cannot
  disagree (PR 116 bug).
- Row: activity card from PR 116 (icon badge, title, date, type pill, distance, duration,
  pace/speed, secondary strip HR / elevation gain / power), all values from `ActivityRowModel`.

### 5.2 Activity detail and pushed screens

**Status:** detail screen, map provider and full map implemented in issue #122 (first PR,
behind `GCModernUI`). Track graph, lap and swim lap screens implemented in the second PR
(`ui-modern-foundation.md`, "Track graph, lap and swim lap screens"). Not done yet: log x
axis for power (needs rzutils), the inline chart card still draws with Swift Charts directly.
The third PR puts the modern list and detail in the iPad split view (two-column interim).
No cut-over in #122 (decided 2026-12-03): default and legacy deletion move to phase 6 (#124).

**Current features (parity checklist)**
- Keep: header, loading status row while trackpoints download.
- Keep: inline map with gradient of the current graph field and compare-activity overlay. Tap
  opens full map.
- Keep: graph cell: tap cycles style, swipe changes field, compare activity drawn behind.
- Keep: field summary rows grouped by `groupedFields`, chart badge when graphable. Tap opens the
  track graph for that field.
- Keep: extra/metadata row (tap shows long description), weather, health (weight at date).
- Keep: laps header with the auto-lap choice. Tap opens the choice list (not for swims). All
  `GCActivityAutoLapChoices` options: recorded, accumulated, HR/power zones, best rolling
  power/HR/speed, ski runs, half/quarter distance and time, fixed distances, fastest km/mile.
- Keep: lap rows. Tap opens the lap screen, or the swim lap screen when `garminSwimAlgorithm`.
- Keep: pull to refresh (`forceReloadTrackPoints`). Spotlight user activity.
- **Track graph screen**: keep presets (moving average 30/60, x-field scatter), axis flip, options
  (field, x field, colour field, other field, smoothing 0 to 600 points, distance vs time axis).
- **Lap screen**: keep summary, single-lap map, highlighted graph, categorized fields, prev/next.
- **Swim lap screen**: keep lengths list toggle, prev/next.
- **Map screen**: keep gradient field cycling, map type cycling, lap markers (markers / fastest
  unit / none), tap a point for info, legend, lap panel, wind compass, compare overlay.
  Tap a point and fastest km/mile are back in the modern full map (issue #169), see
  `ui-modern-foundation.md`.
- Dead code: `exportImage` exists but nothing calls it. Delete it with the legacy screen. A real
  share action can be a later feature.

**New screen**
- Hero header (PR 116 "Option B"): sport-coloured card with title, date and location, type pill,
  4 KPI tiles. KPIs come from `ActivityDetailModel`, which picks fields that exist for the activity
  rather than hard-coding a fallback label.
- Rounded map card, chart card, metric cards, weather card, laps with relative speed bars.
- The sport tint behind the screen is a theme token per sport, not a hard-coded switch.

**Track graph, lap and swim lap screens (decided by the owner, 2026-12-03; issue #122, second PR)**
- One chart: a main field, and an optional second field shown as colour, as a second axis, or as
  the x of a scatter. Built with `TrackChartSpecBuilder`, drawn by the rzutils `ChartView`.
- A View menu with line, rolling best, histogram, time in zone, compare with another activity.
  Cumulative and buckets are dropped.
- x axis: time or distance, a toggle, as in the legacy screen.
- Smoothing stays sample-based (legacy window, automatic for noisy fields) but is done in m/s and
  converted to pace afterwards (`stats-graphs-modernization.md` §3.4).
- Pace y axis ignores its slowest 2% when fitting; the ruler shows the real value.
- Lap bands are off by default, with a toggle.
- The lap and swim lap screens are this chart with the lap highlighted, plus the lap's summary
  values (and strokes for swim): one chart screen, not three.
- A stop recorded as speed 0 (dropped by the standard filter) breaks the speed and pace line,
  not the power or cadence line.

### 5.3 Stats

**Status:** issue #123 (iPhone, behind the switch). #137: dashboard, persistent control bar,
options sheet, Fields and Calendar views. #139 (part 2 step 1, spec below): the four analysis
cards on the summary (cumulative, performance, best rolling, derived history). Part 2 step 2:
each card opens its modern full screen, and the one-field screen is modern (opened from
Fields). Details in `ui-modern-foundation.md`.

**Current features (parity checklist)**
- Three view choices: Summary, Fields, Calendar (calendar unit week, month, year).
  Lookback All/3M/6M/1Y. Period calendar, to-date, rolling. Comparison none/percent/difference.
- Summary: cumulative graph (distance, duration, elevation; tap/swipe cycles), performance
  analysis (6 months), best-rolling curve for the month, derived history. Long-press opens
  derived analysis and derived history screens.
- Fields: per-category field stats (min, max, avg, sum, count by week/month/year) with optional
  inline graphs. Tap opens the one-field screen (scatter Y vs X, history / histogram /
  performance, per-period rows).
- Calendar: graph plus per-period rows with comparison. Tap a period opens the list filtered to
  it.
- Config popover (`GCStatsMultiFieldConfigViewController`) with all of the above as segments.
- Activity type button: tap cycles, long-press opens selection.
- Derived analysis: field and month pickers, year and month best-rolling graphs, "Rebuild
  Analysis".
- Derived history: method, short/long X, lag and LT/ST periods.

**Rule for this screen: nothing is dropped.** Slicing and advanced statistics are the core of
the app. Every dimension in the checklist above (activity type, view choice, calendar unit,
lookback, period type, comparison, field, derived field and month, X field, graph type) must stay
reachable, and no more than one extra tap away than today. The redesign changes how these are
presented and organised, not what is available.

**New screen**
- Top: the PR 116 dashboard: Week / Month / Year segments, 3 KPI tiles, bar chart of buckets with
  the peak highlighted, trend curve, records. All data from `PeriodSummary` (built on
  `GCHistoryAggregatedStats` with `cutOff` for to-date) and `GCHistoryFieldSummaryStats` (max for
  records). Built with Swift Charts.
- Below: the existing analyses as cards (cumulative, performance, best rolling, derived history),
  each opening its full screen. Fields and Calendar views stay reachable. The config popover
  becomes a SwiftUI sheet driven by `GCStatsMultiFieldConfig`, which already holds the state and
  has regression tests (`testStatsConfig`).
- The dashboard does not hide the analyses. It is a summary on top, and the depth stays one tap away.
- Slicing controls become a visible, persistent control bar (activity type, period unit,
  lookback, comparison) instead of today's cycling nav-bar buttons and long-press popover. Same
  state (`GCStatsMultiFieldConfig`), more discoverable.
- Gap: there is no explicit all-time records list with the source activity. Build it as a
  `RecordsBuilder` on `GCHistoryFieldSummaryStats` (All) and derived series, and test it.

**Second PR (#123 part 2): the analyses, modern** (agreed with the owner 2026-12-04)

The first PR replaced the legacy summary's four inline graphs with two plain links to the
legacy summary page, so the summary lost what is distinctive about ConnectStats (best
rolling, fitness vs fatigue, best rolling over time). Part 2 puts them back on the summary,
then rebuilds their screens.

*Legacy reference* (`GCStatsMultiFieldViewController`, summary rows `GC_SUMMARY_*`):

| Row | Engine | Interactions |
|---|---|---|
| Cumulative | `GCHistoryFieldDataSerie` of `currentCumulativeSummaryField`, `gcGraphChoiceCumulative` per year (per month under a year of data) | tap / swipe: next field (distance, duration, elevation) |
| Performance | `GCHistoryPerformanceAnalysis` from last activity - 6 months, distance; long-term ("Fitness") vs short-term ("Fatigue") | none |
| Best rolling | `GCDerivedOrganizer` best rolling, `gcDerivedPeriodMonth` and `Year`: this month, previous month, this year, previous year; power on a log x (`CONFIG_POWER_CURVE_LOG_SCALE`), speed shown as pace | tap: next derived serie (month); swipe: next field; long-press: derived analysis screen |
| Derived history | `GCStatsDerivedHistory` on `GCStatsDerivedHistoryConfig`: best value at chosen x (`pointsForGraphs`) over time, LT/ST smoothing, absolute or drop mode | long-press: derived history screen |

*Step 1: inline analysis cards on the summary* (done, #139).
- Replace the `analysesCard` links with four chart cards under the dashboard, in the legacy
  order: cumulative, performance, best rolling, derived history. Each card is a non-interactive
  rzutils `ChartView` (as the dashboard charts) with a legend and title, and an empty state
  with the legacy wording ("Not enough points", "Pending...").
- Data through the legacy engine only, via a `StatsAnalysesSource` (or `StatsSource`
  extension) on the store's worker, returning `ChartSpec`s from a tested
  `StatsAnalysesBuilder`. Never call `derivedDataSerie:` from the summary (it creates and
  saves a serie); read existing ones as `bestRollingAllTime` does, through
  `GCModernStatsBridge`.
- The cards follow the control bar's activity type. Cumulative and best rolling keep a field
  cycle as a small menu in the card header (replacing tap / swipe). The month shown by best
  rolling is the period of the dashboard (current month by default).
- Tap a card opens its full screen: legacy at first (`analysesController`, the cumulative
  graph), modern since step 2.
- Card build stays off main and the dashboard renders first; the cards fill in after.

*Step 2: modern full screens*, one PR each or together, each pushed from its card. The four
analysis screens are done (`StatsAnalysisScreen`, `ui-modern-foundation.md`); the
one-field screen is a separate PR.
- **Best rolling** (replaces `GCStatsDerivedAnalysisViewController`): interactive curve, ruler
  with value and the activity that set the point (`bestRollingActivity`, on tap), choice of
  field, month and which curves are overlaid (month, previous month, year, previous year,
  all time), log x for power, "Rebuild analysis" with a confirmation and progress.
- **Derived history** (replaces `GCStatsDerivedHistoryViewController`): every option of
  `GCStatsDerivedHistory` in a sheet (method, long/short x, LT/ST lag periods and smoothing,
  absolute or drop, lookback); interactive chart.
- **Performance**: field (summable) and scaling field, lookback, LT/ST periods as in
  `GCHistoryPerformanceAnalysis`; interactive chart.
- **Cumulative**: field, calendar unit, years overlaid, current period highlighted.
- **One-field screen** (replaces `GCStatsOneFieldViewController`, opened from Fields):
  history, histogram, performance and scatter Y vs X with regression, per-period rows, X field
  picker. Done: `OneFieldScreen`, see `ui-modern-foundation.md`.

*Tests.* Golden fixtures of the legacy output on `test_activities_stats.db` for each analysis
before it moves (`stats-graphs-modernization.md` step 1); builder tests for the specs (series,
legend, units incl. pace and imperial, log x for power, empty states). `testStatsConfig` stays
green.

*Out of scope:* iPad stats (phase 5, #124), the engine swap (`stats-graphs-modernization.md`
steps 2 to 5).

### 5.4 Calendar

**Current features (parity checklist)**
- Month grid with 6 day-tile modes: markers by type, distance %, duration % (per-type arcs, max
  day highlighted), distance, duration, speed/steps as text.
- Table under the grid: activities of the selected day, or weekly + monthly summary with
  comparison to the previous period (tap cycles percent / difference / value).
- Activity type button limited to types in the visible month.
- Activity rows: tap opens; legacy cells also had compare and ignore buttons (move to swipe
  actions, as in the list).

**New screen** (requirement in §4.7)
- Month view: `UICalendarView`, one colour-coded dot per activity on each day.
- Tap a day: selects it, the list below shows that day.
- List below, with an Activities / Stats segmented control:
  - Activities: activity cards of the day, same swipe actions as the list.
  - Stats: day totals, then the week and month containing the day, compared with the previous
    period, using the PR 116 summary card design.
- Progress bars only show a real ratio (current vs previous period, or vs goal if goals are added
  later). No placeholder ratios.
- Not carried over: the distance %, duration % and numeric day-tile modes.

**Built (#124, iPhone, behind the switch)** in `UI/Calendar/`:
- `DayMarkersBuilder`: up to 3 dots per day (sport colours, `+` when more), one month plus a week
  of padding each side; skips day (health) activities.
- `CalendarStatsBuilder` / `CalendarSource.periodBuckets`: day, week and month cards through
  the same `GCHistoryAggregatedStats` path as the stats tab. The date buckets have no day unit,
  so the day card aggregates a week bucket built from that day's activities only. The day is
  never compared; week and month compare with the previous period, and a tap on any card cycles
  percent / difference / value for all of them (saved in `CONFIG_CALENDAR_COMPARISON`).
- The Activities / Stats choice is saved (`CONFIG_CALENDAR_SEGMENT`). The sport menu only offers
  the types present in the visible month and filters both the dots and the list.
- Week and month cards have "Show the activities", which opens the list filtered to that period
  (`GCModernStatsBridge.listFilter(calendarUnit:date:activityType:)`).
- Re-selecting the tab jumps back to today, like the legacy calendar.

### 5.5 Settings

**Current features (parity checklist)**
- Accounts: services (Garmin, Strava, ConnectStats, HealthKit; sources), profiles (+ cache
  management), health and zones, blog.
- Preferences: refresh on start, units, first day of week, period, to-date, filter (data
  cleaning: bad values, min run/swim speed, max cycling power, bad accelerations, lap average
  adjust), moving vs elapsed laps, stride.
- Other: help (version/build), bug report flow, include data switch.
- Advanced: language (field names), inline graphs, inline gradient, lap overlay, fast map, continue
  on error, derived, extended display, show download, map provider, font style.
- Debug (when enabled): log viewer, debug actions.
- Reduced row set when not the full ConnectStats version (`[GCAppGlobal connectStatsVersion]`).

**New screen**
- SwiftUI `Form` from a `SettingsModel` listing sections and rows declaratively, so the full and
  reduced versions are two lists instead of index-remap code.
- Remove: skin, font style, extended display (presentation only).
- Keep the analysis settings (period, to-date, filter, moving vs elapsed laps, stride, derived,
  inline graphs, lap overlay). Re-check inline gradient, fast map and map provider against the
  new map code: keep each one only if it still has an effect.
- Dead rows today (NEWAPI, RELOAD, not in the remap): delete.
- Sub-screens (services, profiles, bug report, logs, health zones) are wrapped first and rewritten
  later. They are low traffic and the services screens touch auth flows (`service-integrations.md`).

**Built (#124, iPhone, behind the switch)** in `UI/Settings/`. Brice chose (2026-12-04) to
rewrite every sub-screen in SwiftUI rather than wrap them:
- Reads and writes go through `GCModernSettingsBridge` and `GCModernServicesBridge` (Obj-C), which
  have the legacy screens' config keys, defaults and side effects (unit system, calendar,
  field cache, notification registration).
- **Simplified since (#196)**: most of the checklist above is gone on purpose, with fixed
  behaviour in its place. What is left, and why: `ui-modern-foundation.md`, "Calendar and settings".
- Dropped rows: skin, font style, extended display, show download, map provider (the modern map
  is Apple only) and inline gradient (the modern graphs always use it).
- Debug mode: tapping the version footer 5 times toggles it, so App Store users can reach the log
  and debug actions when support asks. Turning the modern UI off from its own switch clears the
  modern list filter as the legacy switch does.
- Services: one Form with all services expanded (the legacy screen collapsed each behind its
  name). Sign in and sign out call the unchanged `GCConnectStatsRequest` / `GCStravaRequestBase`
  methods; the Strava OAuth page is presented from the current tab's navigation controller as
  before. The Garmin direct login form only shows while the kill switch is off.
- Profiles (switch, rename, new, delete with a second confirmation), health zones (preferred
  source, manual zone editor that checks increasing floors), log, debug actions and cache
  cleanup are SwiftUI. The bug report form stays the legacy web page.
- Fixed in passing: the legacy profiles screen deleted all activities before the user confirmed.

---

## 6. Migration plan

Each phase ends with the app shippable and tests green.

| Phase | Content | Exit criteria |
|---|---|---|
| 0. Prep | This doc approved. Light palette designed (§4.1). PR 116 screenshots saved under `designs/ui-modernization/` as the visual spec. Fix pre-existing issues P1 and P2 (§8). | Decisions recorded in §9 |
| 1. Foundation | `Theme` + asset colours, `MetricFormatter`, `ModelObserver`, `ModernUI` switch, `PeriodSummary` + `ActivityRowModel` builders with tests. No visible change. | Builders covered by unit tests incl. imperial units, fr locale, week boundaries with `firstDayOfWeek` |
| 2. List | Modern list tab, iPhone. Search, quick filter, swipe actions, preview, refresh, error alerts. | Parity checklist §5.1 ticked. Scroll test with 10k activities hits 120 fps on a recent device |
| 3. Detail | Modern detail + lap, swim lap, track graph screens. `ActivityMapProvider` with the Apple implementation. | Checklist §5.2 ticked |
| 4. Stats | Dashboard + analyses cards + config sheet. | Checklist §5.3 ticked. `testStatsConfig` still passes |
| 5. Calendar, Settings, iPad | Calendar on `UICalendarView`, settings form, three-column iPad split. | Checklists §5.4 and §5.5 ticked. iPad has stats and calendar |
| 6. Cut-over | After phases 3 to 5 are all done (decided 2026-12-03). The first release makes the modern UI the default with a way back to the legacy UI; a later release removes the switch and the legacy code (§7). | Legacy files deleted, `ui-architecture.md` rewritten |

The switch is one for the whole app. Phase 6 started (2026-12-10): the modern UI is the default
for everyone (`CONFIG_LEGACY_UI`, an opt-out), and the switch in Settings > Advanced, shown to
everyone in both settings screens, is the way back to the legacy UI for this first release.

---

## 7. What gets deleted in phase 6

- `GCViewConfigSkin.{h,m}` and most of `GCViewConfig` (keep only what non-UI code still calls,
  moved behind `ThemeBridge`). `testSkins` is removed with it.
- `GCCellGrid+Templates.{h,m,swift}` and all `GCCellGrid` usage in app code.
- `GCCellActivity.swift` + xib, `GCCellFieldValueView`, `GCCellFieldValueColumnView`,
  `GCCellRoundedPatternView`.
- Legacy view controllers replaced in phases 2 to 5, including `GCStatsMultiFieldViewController`,
  `GCStatsOneFieldViewController`, `GCCalendarDataSource` and the Kal dependency.
- Legacy map controllers and, unless a Google provider exists by then, the GoogleMaps package.
- Unused stubs found during inventory: `GCActivityListOptionViewController.swift`,
  `GCHistoryFieldSelectionViewController.swift`.

Expect a large net reduction in Obj-C MRC UI code, which is the main maintenance win.

---

## 8. Pre-existing issues found during the inventory

Not caused by this plan, but worth fixing early because the new shell relies on them:

| # | Issue | Where |
|---|---|---|
| P1 | **Fixed (2026-12).** Scene delegate did not implement `windowScene(_:performActionFor:)` or `scene(_:continue:)`, so quick actions and Spotlight never reached the AppDelegate handlers. It now forwards both (to `handleShortcutItem:` and `handleUserActivity:`; the app delegate versions iOS no longer calls are gone), and handles the item or activity that cold-launched the app (from the connection options) in `sceneDidBecomeActive`, after the summary is loaded. | `GCAppSceneDelegate.swift`, `GCAppDelegate.m:267-347` |
| P2 | `ios13Skin` and `ios14Skin` set `skinName = kGCSkinNameDark`. | `GCViewConfigSkin.m:531, :718` |
| P3 | Quick action "calendar" has an empty handler. | `GCAppDelegate.m:332-347` |
| P4 | Search syntax comments promise `and`/`or`, `this`/`last`, `morning`/`evening`, which are not implemented. | `GCActivitySearch.m` |
| P5 | Settings rows NEWAPI and RELOAD have cell code but are unreachable. | `GCSettingsViewController.m:417, :428` |
| P6 | `exportImage` is implemented but never called. | `GCActivityDetailViewController.m:912`, `GCMapViewController.m:568` |

---

## 9. Decisions

| # | Question | Decision (2026-11) |
|---|---|---|
| D1 | Appearance | **Light and dark**, following the system. Named asset colours with both variants, light palette designed in phase 0 (§4.1). |
| D2 | Priority vs services | **UI first.** Service modernization (removing the Garmin direct code) is a separate track in `swift-modernization.md`, not a prerequisite. Garmin SSO is no longer used; the live services are the ConnectStats server (our own) and Strava. OAuth 2.0 code has shipped in the app and the server and a few users are on it; the remaining step, before Garmin retires OAuth 1.0 on 31 Dec 2026, is turning the switch on for everyone, with no code to write. No service rewrite is part of this plan: request classes move to Swift when they next need a real fix. |
| D3 | Maps | **Apple Maps only** at first, behind `ActivityMapProvider` so Google can be added as one new type (§4.6). |
| D4 | Calendar | **`UICalendarView`** month view with colour-coded dots, list below for the selected day (activities or stats). Fallback: custom SwiftUI grid styled like it. No third-party library (§4.7). |
| D5 | Features to drop | **Nothing in stats, slicing or analysis.** Only presentation options and dead code, listed per screen in §5. |
| D6 | App icon and launch screen from PR 116 | **Deferred.** Decide after looking at the design running: first on the PR 116 build in the simulator, then again once phase 2 (list) is live. |

## 10. Testing

- **Builders** (view models): XCTest in `ConnectStatsTests`, using the sample databases already
  used by the test suite. Cases: metric and imperial, en and fr, week start Monday/Sunday, empty
  history, history older than the period, single activity, missing fields.
- **Snapshot tests** for components and screens with fixed view models (no database), each in
  **light and dark**, small and large Dynamic Type, in `ConnectStatsTests` (the existing snapshot setup lives in `connectstatstestapp`;
  reuse its approach or a Swift snapshot library, see `swift-modernization.md` on dependencies).
- **Performance**: an XCTest measuring list view model build and stats builders on a 10k-activity
  database. Budget: list rebuild < 50 ms off main, stats dashboard build < 100 ms off main, no
  main-thread work above 8 ms on change.
- Tests run signed (see `CLAUDE.md`). Adding a test job to CI is recommended as part of phase 1,
  since CI currently runs none.

---

## 11. Harvest from PR 116

Keep as reference or reuse after rework:
- Palette values and the sport colour mapping (into asset colours).
- SF Symbol mapping per activity type and tab/nav icons (`GCViewIcons.m` changes,
  `GCActivityListHeaderView.sportSymbolName`).
- Card layouts and metrics of: activity card, list header, hero detail header, metric/lap/weather
  cells, calendar summary card, stats dashboard (as screenshots and dimensions).

Do not carry over: name-based skin checks, hard-coded palettes, aggregation in views, manual km
formatting, French literals, demo-date fallbacks, placeholder progress ratios, and the unrelated
global changes (`boldFontName` key, `nil` bar button item, `setupViewController` timing).
