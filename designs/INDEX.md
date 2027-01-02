# ConnectStats

> iOS fitness activity tracking app - analyzing data from Garmin, Strava, HealthKit, and ConnectStats Server

## Modules

### architecture
High-level system architecture and component overview. Start here to understand how the app is structured.
→ Full doc: architecture.md

### data-model
Core data structures: GCActivity, fields, laps, track points. How activities and their measurements are represented.
Key exports: `GCActivity`, `GCField`, `GCTrackPoint`, `GCLap`, `GCActivitySummaryValue`
→ Full doc: data-model.md

### service-integrations
Garmin, Strava, HealthKit, and ConnectStats Server sync. Auth flows, request handling, multi-service duplicate merging, and error recovery. Connect Claude, *AI Assistants* in the app (pairing, connections) and what a logout tells the server. Deleting the account, and signing in again after it. Garmin health: how sleep and HRV are synced and kept apart.
Key exports: `GCWebConnect`, `GCGarminReqBase`, `GCConnectStatsRequest`, `ClaudeAccessClient`, `GCClaudeLogout`, `ConnectClaudeStore`, `GarminHealth`, `GarminHealthDay`, `GarminHealthAverage`, `GarminHealthUsual`
→ Full doc: service-integrations.md

### database-schema
SQLite persistence layer and migrations. How activities, tracks, and health data are stored.
Key exports: `GCDerivedOrganizer`, `FMDatabase`, `GarminHealthDatabase`
→ Full doc: database-schema.md

### weather
Where an activity's weather comes from: our server first, then Apple's WeatherKit on the phone. Why Apple's is never saved, what is remembered, and who must be credited.
Key exports: `GCWeather`, `WeatherFallback`, `WeatherCredit`, `AppleWeather`
→ Full doc: weather.md

### ui-architecture
The app shell: the tabs on iPhone and iPad, how quick actions, links, notifications and first run reach a screen, and how a screen gets its data.
Key exports: `GCTabBarController`, `GCActivitiesSplitController`, `GCAppActionDelegate`, `GCAppSceneDelegate`, `GCViewConfig`
→ Full doc: ui-architecture.md

### activity-types
Activity type mapping from Garmin, Strava, and FIT files to internal types. Mapping tables, hierarchy, import flow, and how to add/maintain type mappings.
Key exports: `GCActivityType`, `GCActivityTypes`
→ Full doc: activity-types.md

### swift-modernization
Strategy for Obj-C to Swift migration. Guidelines for incremental modernization of the codebase.
→ Full doc: swift-modernization.md

### ui-modernization
Done (legacy UI deleted in #197), kept for its decisions: plan that rebuilt the UI layer in Swift (SwiftUI, Swift Charts) with a single modern design, screen by screen, on top of the existing model. Target architecture, per-screen feature inventory, phases and open decisions.
Key exports: `Theme`, `ModelObserver`, `PeriodSummary`, `ActivityRowModel`
→ Full doc: ui-modernization.md

### ui-modern-foundation
The Swift UI layer, the only one since #197: theme tokens and light/dark palette, MetricFormatter, ModelObserver, the activity row builder, the modern activity list (search, sport chips, quick filter, actions, refresh, "this week" card, night rows, snapshot tests), the Day screen and the stats of Garmin health, the modern activity detail with the map provider, full map and photos, the track graph, lap and swim lap screen on `ChartSpec`, the card a number opens when tapped, the iPad two-column split (modern list, detail, calendar, stats and settings), the iPhone stats screen (dashboard, control bar, Fields, Calendar), and the iPhone calendar and settings (all sub-screens). Decisions and gotchas.
Key exports: `Theme`, `MetricFormatter`, `ModelObserver`, `ActivityRowBuilder`, `ActivityListStore`, `ListQuery`, `PeriodSummary`, `ActivityDetailBuilder`, `ActivityDetailStore`, `ActivityMapProvider`, `ActivityMapBuilder`, `ActivityPhotoSource`, `PhotoViewer`, `PhotoGrouping`, `HealthItemSource`, `TrackChartSpecBuilder`, `TrackGraphBuilder`, `TrackGraphStore`, `LapDetailBuilder`, `NumberRef`, `NumberWay`, `NumberCardStore`, `NumberNavigator`, `StatsPeriod`, `StatsPeriodScreen`, `ChartPointChooser`, `StrengthSession`, `StrengthBuilder`, `MuscleTable`, `MuscleTally`, `MuscleModel`, `BodyFigure`, `StrengthPeriod`, `MuscleStatsStore`, `StatsControls`, `StatsSource`, `StatsDashboardBuilder`, `StatsStore`, `PerformanceLoad`, `PerformanceSource`, `DayMarkersBuilder`, `CalendarStore`, `SettingsModel`, `ServicesModel`
→ Full doc: ui-modern-foundation.md

### ui-testing
XCUITest journeys and App Store screenshots on an invented dataset (issue #152): the showcase fixture and its generator and leak guard, the Debug-only fixture mode (`CS_UITEST`/`CS_FIXTURE`), accessibility identifiers, the smoke and store journeys, `scripts/ios_screenshots.py`.
Key exports: `UITestFixture` (`GCUITestFixture`), `ShowcaseFixtureGenerator`, `FixtureLeakGuard`, `ConnectStatsUITestCase`
→ Full doc: ui-testing.md

### stats-graphs-modernization
Proposal (not built): review of the statistics, time-series and graph engine in RZUtils and its use here, and what replaces it. Typed unit-aware columns in Swift, Swift Charts behind a `ChartSpec`, statistics defined once for the app, the server and MCP. Feature inventory to preserve, migration steps, decisions recorded (2026-12-02). Power weighted by time shipped in the legacy engine (#123).
→ Full doc: stats-graphs-modernization.md

### Best Efforts
Best power, heart rate and pace curves: exact calculation by the `BestEfforts` library of FitFileParser (the server's definition), what the app gives it, and how the month, year and all-time curves are stored, versioned and caught up (12 months). Read before touching a best rolling value.
Key exports: `GCActivity.bestEffortSeries`, `bestEffortSizes`, `canHaveBestEfforts(for:)`, `GCDerivedOrganizer.processSome`
→ Full doc: best-efforts.md

### training-zones
How HR, power and pace zones are built (source order, automatic HR zones, power zones from FTP; #171), and a proposal, not built: what the training literature uses (max HR, LTHR, FTP, critical power, VT1/VT2), and a plan for dated anchors estimated from history and from the watch's FIT zones, with a phone-first zone editor.
Key exports (existing, to be reworked): `GCHealthZoneCalculator`, `GCHealthOrganizer`, `HealthZonesScreen`, `ZoneEditorScreen`
→ Full doc: training-zones.md

### fitfileexplorer
The macOS app: FIT file viewer, and the download window that gets the user's activities and FIT files from the ConnectStats server. Sign-in, what it stores, what it shares with ConnectStats, testing against a local server.
Key exports: `FITDownloadManager`, `ConnectStatsClient`, `ConnectStatsSummaryInterpreter`, `ServerLoginStore`, `GCConnectStatsServerFields`
→ Full doc: fitfileexplorer.md

### cloud-handoff
How cloud agents and Mac agents pass work to each other on issues and PRs: who does what, the `## Handoff →`, `## Landed` comments and their exact format, approval in chat only, how to see what is live.
→ Full doc: cloud-handoff.md

## Key External Dependencies

| Dependency | Purpose |
|------------|---------|
| [RZUtils](https://github.com/roznet/rzutils) | Units, statistics, graphs, DataFrame |
| [FitFileParser](https://github.com/roznet/FitFileParser) | Garmin FIT file parsing |
| [connectstats_server](https://github.com/roznet/connectstats_server) | Backend for FIT files, weather |

## Getting Started

1. **Understand the architecture**: Start with architecture.md
2. **Data model**: Review data-model.md for GCActivity and related classes
3. **Service sync issues**: See service-integrations.md for auth flows and error handling
4. **UI changes**: Refer to ui-architecture.md for the app shell, ui-modern-foundation.md for the screens
