# Modern UI foundation

> What exists of the new UI layer (`ui-modernization.md` §4) and why it is built the way it
> is. Notes for the next agent; the plan and the screen specs stay in `ui-modernization.md`.

**Status (2026-11, issue #120):** foundation + activity list skeleton, behind the per-tab
switch. Nothing changes for users unless a tester turns the switch on.

## Files

All new code is Swift under `ConnectStats/src/UI/`, in the ConnectStats **and** HealthStats
targets (HealthStats compiles the shared tab bar and settings code that reference it).
Tests are in `ConnectStatsTests/GCTestActivityRowBuilder.swift`, `GCTestModernUI.swift`,
`GCTestModernUIPerformance.swift`.

| File | Role |
|---|---|
| `Theme/Theme.swift` | `Theme` tokens: colours, radii, spacing, fonts, sport colour + SF Symbol per type, contrast table |
| `Theme/MetricFormatter.swift` | The only `GCNumberWithUnit` → text path (`FormattedMetric`) |
| `Bridge/ModelObserver.swift` | `RZChildObject` + notifications → coalesced `AsyncStream<ModelChange>` |
| `Bridge/ModernUI.swift` | `CONFIG_MODERN_UI` per-tab switch (`@objc GCModernUI`) |
| `ViewModels/ActivityRowModel.swift` | Row view model |
| `ViewModels/ActivityRowBuilder.swift` | `ActivityRowInput` (read from `GCActivity`), `ActivityRowBuilder`, `L10n` |
| `List/ActivityListStore.swift` | `@MainActor @Observable` store: observes, rebuilds off main, targeted row updates |
| `List/ModernActivityListViewController.swift` | Collection view list, diffable data source of ids |
| `Components/ActivityCardView.swift` | SwiftUI activity card (PR 116 layout) |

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
  | sport run, bike, swim, hike, fitness, other | `4A5A00`, `2B59D1`, `00727F`, `855F00`, `5B45D6`, `596173` | `E2FA48`, `5B8CFF`, `38D9F5`, `FFD147`, `8B7CFF`, `8E95A9` |
  | chart 1, 2, 3 | `2B59D1`, `00808F`, `C9471A` | `5B8CFF`, `38D9F5`, `FF8A5B` |

- `Theme.contrastPairs` lists every fg/bg pair the UI uses; `testThemeContrast` checks
  each in both appearances (4.5:1 text, 3:1 graphics). **Add a pair when a view starts
  using a new combination**, or the test proves nothing.
- Type pill and icon badge tint is `Opacity.pillTint = 0.10`. PR 116 used 0.14, which put
  dark cobalt (4.45) and violet (4.32) text under 4.5:1.
- Sport mapping copies the PR 116 skin (tennis = running colour, ski down = cycling, ...).
  The detailed type key is tried before the primary key (ski types have primary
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
  `...Reset` → `.activitiesChanged`, `kNotifySettingsChange` → `.settingsChanged`.
  Organizer `notifyForString:` with an activity id → `.activityUpdated(id)`; note the
  organizer also sends the id when an activity is **added**, so the store treats an
  unknown id as a list change.
- Coalescing happens on main over `coalesceInterval` (0.1 s): `.activitiesChanged`
  absorbs row updates, duplicates dropped, last `.webStatus` kept.
- It detaches in `deinit`. The dependency holders do not retain children.
- `ActivityListStore.reload()` takes `organizer.activities` on main (the organizer swaps
  the array on its worker), builds and indexes off main (`build` is `nonisolated static`,
  used by the perf test), and publishes only the latest generation. A row update for a
  known id is rebuilt on main (one row).
- The store rebuilds when the day changed since the last build (`refreshIfDayChanged`,
  called in `viewWillAppear`), so "Today" does not go stale.

## List screen and the switch

- `UICollectionView` list layout, diffable data source of **ids** (not models), cells by
  `UIHostingConfiguration`. A list change uses `applySnapshotUsingReloadData` (no diff on
  main); a content-only change reconfigures visible items.
- Tap → `GCAppGlobal.focusOnActivityId`, i.e. the legacy detail tab.
- Shows `organizer.activities`, **not** the filtered list: there is no search UI yet to
  clear a filter. `focusOnListWithFilter` still filters the legacy list only.
- `GCModernUI` stores a bit mask in `CONFIG_MODERN_UI` (app config, not profile). It only
  has an effect when `isTesterBuild` (simulator, -Onone build, TestFlight sandbox receipt);
  an App Store build ignores a stored value. The switch row is in Settings > Advanced,
  tester builds only, full ConnectStats version only. A stored mask survives an update
  from a tester build to the App Store build (ignored there) and is listed in the
  bug-report settings dump (`GCSettingsBugReport.m`) on purpose, to tell testers apart.
- Refresh, login and `focusOnListWithFilter` still go to the legacy list controller,
  which is off screen when the modern list is on: downloads still land in the organizer
  and the modern list picks them up, but there is no spinner and no filter yet.
- `ActivityListStore.reload()` reads `GCActivity` values (`ActivityRowInput`) off the
  main thread while the organizer may update them: an open question (thread safety vs
  the 8 ms main-thread budget), not fixed yet.
- `GCTabBarController` picks the root in `loadView` and swaps the list tab on
  `kNotifySettingsChange` with a **new** navigation controller, so bar appearances don't
  leak between the two screens (the legacy skin sets `UINavigationBar.appearance()`; the
  modern screen sets its own instance appearance). The legacy list controller is always
  created: `GCAppActionDelegate` callers use it directly.
- iPhone only: the iPad split view is untouched.

## Performance

`GCTestModernUIPerformance`: 10k invented activities, build + index off main must be
< 50 ms, the main-thread snapshot of 10k ids < 8 ms. Budgets apply to optimized builds;
an -Onone test run asserts 10x and prints the time.

## Not here yet

Search, chips, quick filter, swipe/context actions, preview, pull to refresh, error
alerts, "this week" header (issue #121); `PeriodSummary` (listed in phase 1 of the plan,
not in #120's scope); snapshot tests; `ThemeBridge` for legacy graphs.
