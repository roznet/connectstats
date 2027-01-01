# Stats and Graphs Modernization

> Review of the statistics, time-series and graph engine (RZUtils and its use in ConnectStats),
> and a proposal for what replaces it: a typed, unit-aware column core in Swift, Swift Charts
> for rendering, and one definition of each statistic shared by the app, the server and MCP.

**Status:** direction agreed by the owner on 2026-12-02 (§9: S1 to S10 decided). Nothing is built yet.
**Related:** `ui-modernization.md` (§5.2 track graph screens, §5.3 stats), `data-model.md`,
`swift-modernization.md`, `designs/health-mcp.md` in the **connectstats_server** repository
("Stats over time"),
RZUtils `designs/rzdata.md`, `designs/rzutils-objc.md`, `designs/rzutils-universal.md`.
**Reviewed at:** RZUtils 1.0.31 (`e2c6633`), RZUtils-touch 1.0.8, connectstats `33852d5`.

---

## 1. Summary

1. **The value of the current engine is not its storage or its drawing code. It is the rules.**
   Fifteen years of "pace is not averaged like speed", "zero power means not recorded", "a stop
   is a gap, not a zero", lap adjustments, to-date cut-offs. The storage (one Objective-C object
   per point) and the renderer (Core Graphics by hand) are replaceable. The rules are not
   written down anywhere except in code spread over about 12,000 lines.
2. **RZData's `DataFrame` is a reasonable start but is not the target as it stands.** It is not
   used by ConnectStats at all today (zero references). All columns share one value type, units
   live outside the frame, missing values poison the statistics, and it does not build on Linux.
3. **Do not aim for "pandas in Swift".** Aim for a small typed column core where every column
   carries its unit and its aggregation rule, and missing is explicit. That is where ConnectStats
   has always been ahead of generic tools, and it is what makes wrong numbers hard to produce.
4. **Units: keep the ideas of `GCUnit`, not Foundation `Measurement`, at the core.** Compute in
   one canonical unit per quantity, convert only for display. Move "how to aggregate" from the
   unit to the field. Use Foundation at the edge only.
5. **Graphs: Swift Charts, behind our own small chart description.** It covers most of the legacy
   features on iOS 18. Three features need a spike before committing (§6.3). Do not port
   `GCSimpleGraphView`.
6. **Stats ownership: the device computes, and the definitions are shared.** The server cannot be
   the owner because it only ever sees part of the data. Sharing happens through one Swift
   package that also builds on Linux (the `fitjson` model) and through golden fixtures.
7. **Do not let this block the UI track.** The graph screens of #122 and the stats screens of
   #123 should be built now on a seam fed by the legacy engine. The engine is swapped behind
   that seam later, analysis by analysis, each one checked against the legacy output.

---

## 2. What exists today

### 2.1 RZUtils, Objective-C (the engine in use)

| Part | Files | Role |
|---|---|---|
| `stats/GCStatsDataSerie` | 2,100 lines | Ordered list of `GCStatsDataPoint` objects (x, y as doubles). All the algorithms. |
| `stats/GCStatsDataSerieWithUnit` | 426 | A serie plus a y unit and an x unit. Conversion in place or as a copy. |
| `stats/GCStatsSerieOfSerieWithUnits` | 152 | A dated list of series on a common x grid (best-rolling history). |
| `stats/GCStatsFunctions` | 325 | Linear regression, interpolation, scaled, quantile and indicator functions (used for gradients). |
| `stats/GCStatsDataSerieFilter`, `GCStatsDateBuckets` | 270 | Outlier and acceleration filter, calendar bucketing. |
| `units/GCUnit` and subclasses | about 1,800 | Linear, inverse linear (pace), log scale, date, time of day, calendar, elapsed, performance range. Format, unit system, axis ticks. |
| `units/GCNumberWithUnit` | 304 | A double with a unit. Weighted add, max, min, non-zero min, compare with tolerance. |

Storage: an `NSMutableArray` of heap objects, one per point. A missing value is a subclass
(`GCStatsDataPointNoValue`). x is always a double (seconds since a reference, a date as a time
interval, or metres). One serie holds one y. Two series are aligned by interpolation
(`GCStatsInterpFunction`) or by trimming to a common range.

### 2.2 RZData, Swift (the newer column work)

`DataFrame<I, T, F>`: a sorted index `[I]` and a dictionary of columns `[F: [T]]`. It has
slicing, merge, `extract` (group between index boundaries, the base of `extractValueStats`),
`ValueStats` and `CategoricalStats` accumulators, quantiles, linear and cubic-spline
interpolation, regression, cumulative sum, and vDSP for sums and moments. About 2,700 lines and
993 lines of tests. Written for FlightLog1000.

What limits it as the ConnectStats engine:

- **One value type for every column.** A track has doubles, a lap index, a stroke type, a
  coordinate. With `T` fixed, those need separate frames kept in step by hand.
- **Units are outside.** They are passed as a side dictionary `[F: Dimension]` to some calls and
  stored on the result (`ValueStats.unit`). The frame itself does not know that a column is a
  pace. Nothing stops `mean(for:)` on a pace column.
- **Missing values.** `ValueStats.update(double:)` lets one `NaN` turn sum and average into `NaN`
  for the rest of the group, and `valueStats` (vDSP) has no handling at all. `dropna` exists
  but is opt-in. "Missing is not zero" needs to be the default behaviour, not a call to remember.
- **Not portable.** `DataFrame.swift` imports CoreLocation and `Statistics.swift` needs
  Accelerate. Neither exists on Linux, where the server would run it.
- **Storage.** A dictionary of arrays with a per-row dictionary API (`Row = [F: T]`). `extract`
  walks every column dictionary for every row. Fine for flight logs, wasteful for 10,000
  activities by 60 fields.
- **Bridges are thin and fragile.** `Unit.gcUnit` maps by symbol, and symbols collide: `""` is
  both `UnitPercent.percentPerOne` and `UnitDimensionLess.scalar` (so a scalar maps to
  `percentdecimal`, which scales by 100), and `"%"` is both percent and climb gradient.

None of this is a criticism of the direction. Columns are right. The point is that the frame
needs to know more about what is in it.

### 2.3 Graphs

`GCSimpleGraphView` (893 lines, Core Graphics, iOS and macOS) draws from two protocols: a data
source (series, units, ranges, gradient serie or function) and a display config (type, colours,
fill, line width). `GCSimpleGraphGeometry` computes axes and ticks from `GCUnit` (base 60 for
time and pace). RZUtils-touch adds pinch and pan, a tap ruler, legends and a gradient legend.
`GCSimpleGraphCachedDataSource+Templates.m` in ConnectStats (998 lines) was where every graph of
the app was assembled (deleted with the classic UI in #197, as was `GCTrackStats` from the app).

### 2.4 How ConnectStats uses it

References in `ConnectStats/src`: `GCNumberWithUnit` 446 in 73 files, `GCUnit` 378 in 80,
`GCStatsDataSerie` 255 in 37, `GCStatsDataSerieWithUnit` 167 in 32,
`GCSimpleGraphCachedDataSource` 110 in 21. `DataFrame`: 0. Counted with
`grep -r <name> ConnectStats/src | wc -l` (and `grep -rl` for files) at the commit above, so the
first three include longer names that contain them. Line counts are `wc -l` on the RZUtils
sources at the pinned revision.

The model stores a track as `NSArray<GCTrackPoint*>` (an object per point, a few fixed doubles
plus dictionaries of `GCNumberWithUnit` for extra and calculated fields), loaded lazily from a
separate SQLite file. Series are built from it on demand by `GCActivity+Series`.

---

## 3. What has to be preserved

Decision D5 of the UI plan stands: nothing in statistics, slicing or analysis is dropped. This is
the inventory the new engine must reproduce. It doubles as the test list.

### 3.1 Per activity (track)

| Feature | Today | Notes that matter |
|---|---|---|
| Field over time or over distance | `trackSerieForField:timeAxis:` | Elapsed from the first point even if the field starts later. |
| Stops and gaps | `NoValue` points on stop events and on gaps longer than a threshold | The line breaks. It is never drawn through zero. |
| Lap adjustment | `trackSerieLapAdjustment:` | Offsets per lap for fields that reset. |
| Standard filter | `GCStatsDataSerieFilter` | Min, max, acceleration above a speed threshold. Per field. |
| Smoothing | `movingAverage:` (samples), auto window for noisy fields from the sampling rate | See §3.4, item 1. |
| Field vs field scatter | `xySerieWithUnitForX:andY:` after `reduceToCommonRange` | Coloured by time, or by lap highlight. |
| Line coloured by a third field | quantile function (16 buckets) on the third field | "Gradient" line. |
| Histogram | `histogramWith:30` | Power drops zeros first. |
| Time in zone | `bucketWith:` zone boundaries, for the activity or one lap over the total | Horizontal bars option. |
| Bucket by distance or time | `summedBy:` when the field can sum, else `filledForUnit:` | The can-sum test is on the field. |
| Cumulative | `cumulative` | |
| Compare two activities | `cumulativeDifferenceWith:` on progress series | Time ahead or distance ahead. |
| Best rolling (critical curve) | **Replaced (#186)**: exact, from the `BestEfforts` library of FitFileParser, see [best-efforts](best-efforts.md) | Never across a pause. Pace is time by distance. No monotonic correction. Log x for power. |
| Standardized best rolling | its points on a standard x grid | Needed to compare across activities. |
| Calculated tracks | altitude-derived and speed-derived fields, normalized power | Cached per activity, computed on a worker. |
| Calculated laps | rolling best lap for a distance or time, ski laps, accumulated, by zone, by index serie | |
| Swim | stroke type as a step colour, per length | Categorical data in a double today. |
| Lap highlight | 0/1 indicator serie as gradient | |

### 3.2 Across activities (history)

| Feature | Today | Notes that matter |
|---|---|---|
| Aggregation by week, month, year | `GCHistoryAggregatedStats` and `...DataHolder` | Sum, avg, count, max, min, std, duration-weighted avg, per field. |
| To-date (MTD, YTD) | `cutOff` within each calendar unit | Same day-of-period cut in every bucket. |
| Reference date and custom week start | `GCStatsDateBuckets`, `refOrNil` | Rolling periods anchored on a date. |
| Speed in an aggregate | rebuilt from total distance over total duration | Not averaged. |
| Zero is missing | `isZeroValid` on the field | Elevation, distance, duration accept zero. Others do not. |
| Field summary (all, week, month, year) | `GCHistoryFieldSummaryStats` | Weighted by time, distance or count depending on the unit. |
| Activity type selection and filter | `GCActivityTypeSelection`, `useFilter`, ignore mode | Slicing by type, by search filter, with ignored activities. |
| One field over history | `GCHistoryFieldDataSerie` | Optional x field (scatter), from date, health look-back sum or average. |
| History graph choices | cumulative by period, bar, distribution, line | Cumulative overlays each period on the same x. |
| Scatter with regression | `regression`, coloured by date | |
| Histogram of a field over history | `histogramWith:` | |
| Moving average over history | by samples and by time unit | |
| Performance analysis | long-term vs short-term moving sums of a summable field scaled by another | Bezier lines. |
| Derived: best rolling by month, year, all | `GCDerivedOrganizer`, max across activities | Stored in files, indexed in SQLite, with a processed-version per activity. |
| Derived history | `GCStatsSerieOfSerieWithUnits`: value of the curve at chosen x over time | Absolute or drop mode, max or moving-average smoothing. |
| Best matching activity | which activity set each point of a best curve | |
| Health measures | weight and others as dated series, zones | |

### 3.3 Graph features

Line, step, bar, scatter, bezier. Area fill, plain or gradient. Line or fill colour per point
from a gradient serie or function. Two y axes. x axis vertical (horizontal bars). Reversed axis
for "lower is better". Log x. Background series (compare activity, full-range behind a
highlight). Highlight of the current point. Axis ticks that respect the unit (base 60, dates,
pace as mm:ss). Legends, gradient legend. Pinch zoom, pan, tap ruler with interpolated value,
nearest point on scatter. Empty state. Maximized mode without labels (inline cells).

### 3.4 Rules that are currently implicit

These are the ones to write down as tests before anything is rewritten.

1. **Averaging an inverse unit.** The aggregation code is careful (it works in the reference
   unit, m/s, and rebuilds speed from distance and duration). But the track path converts to the
   display unit first and smooths after: `timeSerieForField:` returns pace for running, and
   `GCTrackStats` then applies `movingAverage:` to the pace values. That is an arithmetic mean of
   pace over samples. On a short window the error is small, but it is exactly the thing the
   project instructions warn about, and the current types do not prevent it.
2. **Which weight.** `GCUnit.sumWeightBy` is inferred from the unit: convertible to m/s gives time
   (or distance if it is a pace), bpm, steps per minute and rpm give time, **everything else
   gives count**. Power in watts therefore averages by count across activities. That may be
   intended, but it follows from the unit, not from a decision about power.
3. **Zero means missing** depends on the field name ending in `Elevation` or two field flags.
4. **Inverse units with an offset.** `GCUnitInverseLinear` and `UnitConverterInverseLinear` both
   invert `m/x + o` as `m/y - o`. The inverse is `m/(y - o)`. Harmless while every offset is 0.
5. **Cached results and versions.** `GCDerivedOrganizer` has a version per processed activity
   (currently 4: [best-efforts](best-efforts.md)). Calculated tracks and summary values have no such stamp.

---

## 4. Data model

### 4.1 The shapes ConnectStats needs

There are four, and they are specific:

1. **Track table**: one activity. 1,000 to 50,000 rows, 10 to 30 columns. Irregular sampling
   (smart recording gives 1 to 11 s gaps). Two possible x axes (elapsed time, distance). Laps
   and stops are segment boundaries. Columns are doubles, plus a few categorical ones (lap index,
   stroke, event) and position.
2. **Summary table**: one row per activity, about 10,000 rows, 60 or more sparse columns
   (few activities have power). Grouped by calendar unit and activity type, filtered, to-date.
3. **Curve matrix**: one best-rolling curve per activity on a standard grid, so "best of the
   month" is a column-wise max over rows, and "value at 5 min over time" is one column.
4. **Daily table**: health measures by day (and later the server's Garmin health data).

A general data-frame library has to serve every shape. This one only has to serve these four well.

### 4.2 Options

| Option | For | Against | Verdict |
|---|---|---|---|
| Keep `GCStatsDataSerie` | Works, tested by time | Obj-C, MRC, object per point, one y per serie, rules implicit | Replace, gradually |
| RZData `DataFrame` as is | Exists, tested, shared with FlightLog1000 | §2.2: one `T`, units outside, NaN, not Linux | Evolve, do not adopt unchanged |
| Apple TabularData | Apple framework, typed optional columns, CSV and JSON, group and join | Apple platforms only (no server). Columns of optionals, no vectorized numerics, no rolling or resampling, no units. Closed source | Not as the core. Possible for import and export |
| Arrow layout (apache/arrow-swift or own) | Standard, zero-copy across languages, validity bitmaps | Third-party and immature in Swift. Solves cross-process transfer of large data, which is not our problem at these sizes | No. Borrow the idea of a validity mask |
| Foundation `Measurement` per value | Apple, typed dimensions | A class reference per value, no pace, no aggregation rule. Fine for one number, wrong for a column | Edge only (§5) |
| Accelerate / vDSP | Fast | Apple only. At our sizes (50k doubles) plain Swift loops take well under a millisecond | Optional fast path behind `#if canImport(Accelerate)` |
| **Own typed column core in Swift** | Fits the four shapes, carries units and rules, portable, value types, `Sendable` | We write and maintain it (a few thousand lines, much of it ported from tested code) | **Recommended** |

### 4.3 Proposed core

Pure Swift, no Obj-C, no CoreLocation, no required Accelerate. Value types, `Sendable`, `Codable`.

```swift
/// What a column measures. Carries everything a statistic needs to be right.
struct FieldSpec: Hashable, Sendable, Codable {
    let key: String                // "WeightedMeanSpeed", a FIT developer field name, ...
    let unit: UnitKey              // canonical storage unit, e.g. .mps
    let aggregation: Aggregation   // .sum, .mean(weight: .time), .max, .last, .none
    let zeroIsMissing: Bool
}

/// Contiguous doubles. Missing is NaN inside, Optional at the API, null in JSON.
struct NumericColumn: Sendable { var spec: FieldSpec; var values: ContiguousArray<Double> }

/// Small-integer codes with a dictionary: lap index, stroke, event, sport.
struct CategoryColumn<Code: FixedWidthInteger & Sendable>: Sendable { ... }

/// Rows share one index. A track is indexed by elapsed seconds and also has a distance column.
struct Table<Index: Comparable & Sendable>: Sendable {
    var index: ContiguousArray<Index>
    var numeric: [String: NumericColumn]
    var categories: [String: CategoryColumn<Int32>]
    var segments: [Range<Int>]     // laps, or the stretches between stops
}
```

Design rules:

- **A column always has a unit and an aggregation rule.** There is no `mean()` on a raw array in
  the public API. `column.aggregate(weights:)` reads the rule. Asking for a plain arithmetic mean
  is possible but has to be spelled out.
- **Compute in the canonical unit, convert on the way out.** Speed is m/s through every
  smoothing, resampling and aggregation. Pace exists only as a display conversion of a result.
  This removes rule 1 of §3.4 by construction.
- **Missing is explicit.** Every kernel skips missing values and reports how many it used. A
  group with no valid value yields missing, not zero. Stops and gaps are segments, so a line
  breaks without sentinel points.
- **Time-based windows, not sample-based.** Smoothing and rolling take a duration or a distance.
  With smart recording, "10 samples" means anything between 10 s and 2 min.
- **Results are small structs.** `SummaryStats` (count, sum, weighted sum, weight, min, max, sum of
  squares, unit) merges associatively, so week buckets combine into months and the app and server
  can combine partial results.
- **Compile-time help where the field is known.** Typed accessors such as `track.speed` return a
  column tagged with its dimension, so code that mixes a speed with a heart rate does not
  compile. Fields chosen by the user at run time (and FIT developer fields) stay checked at run
  time through `FieldSpec`. Both paths end in the same kernels.

Kernels to port, mostly from `GCStatsDataSerie.m` and RZData, each with its legacy test:
resample and fill on a regular grid, rolling mean, sum and best by time or distance, cumulative,
difference and derivative, histogram and zone buckets, quantiles, regression, interpolation and
alignment of two columns, calendar bucketing with reference date and to-date cut-off, group by
category, running max and min, min-max and LTTB downsampling for display.

### 4.4 Where it lives

The owner's other apps use RZUtils, so the core belongs in the `rzutils` package, not in ConnectStats.

- New targets `RZUnits` and `RZColumns` (names open), or new types inside `RZData`, next to
  `DataFrame`. `DataFrame` keeps working for FlightLog1000. Later `DataFrame<I, Double, F>` can
  become a thin view over the new table, or stay as it is.
- Linux job in the package CI from day one. It is the only way to keep the core portable.
- Bridges in `RZUtilsSwift` (which may depend on Obj-C): `GCUnit` to `UnitKey` **by key, not by
  symbol**, `GCStatsDataSerieWithUnit` to and from `NumericColumn`. The bridges are what allow a
  gradual migration and they are deleted at the end.
- Field definitions specific to fitness (`FieldSpec` for heart rate, power, ...) stay in
  ConnectStats, or in a small shared package if the server tool needs them. Flying gets its own.

---

## 5. Units

Units are the reason the engine can be trusted, so they are designed first, not bolted on.

### 5.1 What `GCUnit` does that must survive

Conversion (linear, inverse, offset, log). Compatibility and common unit. Metric and imperial
with a global setting, including pairs that are not a simple scale (m and ft for elevation but
km and mi for distance, min/km and min/mi, 100 m and 100 yd for swim). Formatting with digits
per unit, compound output (h:mm:ss, mm:ss for pace, ft and in), abbreviation of large numbers.
Axis tick spacing by base (60 for time and pace). "Better is min". Stride style. Date, time of
day and calendar units for axes. String keys that are stored in users' databases (`uom`
columns) and used by the server.

### 5.2 Why not Foundation `Measurement` as the core

- No pace. `UnitSpeed` has no inverse units, and the custom `UnitConverterInverseLinear` is
  internal to RZUtilsSwift.
- No notion of aggregation, of "better is min", of elevation as different from length, of axis
  base, of compound formatting. `MeasurementFormatter` cannot print 4:35 /km and tends to pick
  its own unit for the locale unless told not to.
- `Unit` and `Dimension` are `NSObject` subclasses. Custom ones need `@unchecked Sendable`, and
  equality by symbol is what produced the collisions in §2.2.
- On Linux the types exist but formatting support is partial.
- A column of `Measurement` would be a column of class references.

Foundation stays useful at the edge: a `UnitKey` can vend a `Dimension` for
`Measurement.formatted(...)`, for HealthKit and for system components.

### 5.3 Proposed split

`GCUnit` mixes three things. Separate them:

| Concern | Type | Content |
|---|---|---|
| Physics | `UnitKey` (struct, `Sendable`, `Codable` as the existing string key) + `Quantity` (speed, length, elevation, heart rate, ...) + `Converter` (linear, inverse, log) | Conversion, compatibility, canonical unit per quantity. Keys stay identical to today's (`minperkm`, `mps`, `meter`) so databases and the server need no migration. |
| Semantics | `FieldSpec.aggregation`, `zeroIsMissing`, `betterIsMin` | On the **field**, because power and heart rate are both "per time" but distance and steps are sums, whatever their unit. Power is weighted by time, like heart rate (decided, S9). That changes today's count weighting across activities, so it is an intended difference (§8). Rule 2 of §3.4 becomes a table that can be read and reviewed. |
| Presentation | `UnitFormat` + `UnitSystem` preference + `AxisTicks` | Digits, compound format, metric or imperial choice per quantity, tick base. Used by `MetricFormatter` and by the chart layer. No global mutable state: the unit system is a value passed in (today `GCUnit.setGlobalSystem` is process-wide, which makes off-main computation and tests fragile). |

Arithmetic rules, enforced by the types:

- Add, subtract, min, max, compare: same quantity only, converted to canonical first.
- Mean of an intensive quantity: weighted, in canonical unit. For speed weighted by time this
  equals total distance over total time, which is the existing aggregate rule.
- Products and ratios across quantities (distance / time, power x time, speed x gradient) are
  named functions that return a typed result, as `DimentionsAndUnits.swift` already does for
  a few. Not a general dimensional-analysis system: that is more machinery than the apps need.
- Conversion of a whole column is one pass that returns a new column tagged with the new unit.
  A converted column is display data: its spec says so, and kernels refuse to aggregate it
  unless the conversion is linear.

### 5.4 Tests

Port `RZUtilsTestsUnits.m` (13 tests) to the new types. Add round-trip tests of every key against
`GCUnit` while both exist. Add property tests: convert there and back, merge of `SummaryStats` is
associative, and the two pace identities: the time-weighted mean of speed equals total distance
over total time, and the distance-weighted mean of pace equals total time over total distance, which is the pace of
that time-weighted mean speed. The
arithmetic mean of pace equals neither, and a test asserts that it differs.

---

## 6. Graphs

### 6.1 Swift Charts against the feature list

Deployment target is iOS 26 (S8, §9), raised as the first change of the step 0 seam (#122 PR 2),
before the spike. The table below only needs iOS 18: the iOS 17 interaction APIs and the iOS 18
vectorized plots
(`LinePlot`, `AreaPlot`, `PointPlot`, `BarPlot`, `RectanglePlot`, `RulePlot`) are available.

| Legacy feature | Swift Charts | Risk |
|---|---|---|
| Line, step, bezier | `LineMark` with `.interpolationMethod(.linear / .stepEnd / .monotone / .catmullRom)` | None |
| Bar, histogram | `BarMark`, `RectangleMark` with x start and end | None |
| Scatter | `PointMark`, colour by a value with a continuous scale | None |
| Area fill | `AreaMark` | None |
| Reversed axis, log x | `.chartYScale(domain:..., reversed:)`, `.chartXScale(type: .log)` | None |
| Unit-aware ticks, mm:ss labels | `AxisMarks(values:)` with our tick values and our formatter | Low. We supply the ticks from the unit layer |
| Background or compare series | Second series with a muted style | None |
| Lap or zone bands | `RectangleMark` or `RuleMark` behind | None |
| Gaps (stops) | One series per segment | Low |
| Tap ruler with value | `chartXSelection`, a `RuleMark` and an annotation | Low |
| Pan | `chartScrollableAxes`, `chartXVisibleDomain`, `chartScrollPosition` | Low |
| **Pinch zoom** | No built-in pinch. A `MagnifyGesture` that changes the visible domain | Medium: gesture conflicts with scroll and selection |
| **Line coloured by a third field** | Not a mark property. For a line over a monotonic x, a horizontal `LinearGradient` with stops computed from the data gives the same picture. Otherwise one short series per colour bucket | Medium: correctness at zoom, cost of many stops |
| **Two y axes** | No native second scale. Normalize the second series to the first scale and draw a trailing `AxisMarks` with the real labels | Medium: works, needs our own scale maths |
| **10,000+ points while panning** | Downsample to about two points per pixel for the visible domain (min-max or LTTB), vectorized plots | Medium: must be measured on a phone |
| Horizontal bars (x axis vertical) | Swap x and y in the marks | None |
| Gradient legend, series legend | `chartForegroundStyleScale`, `chartLegend`, or our own view | Low |
| Accessibility, audio graphs, dark mode, Dynamic Type, macOS, widgets | Built in | Gain over legacy |

### 6.2 Recommendation

Use Swift Charts, and put a small description of our own between the analyses and the framework:

```swift
struct ChartSpec: Sendable, Equatable {
    var title: String
    var x: AxisSpec                 // unit, ticks, reversed, log, visible domain
    var y: [AxisSpec]               // one or two
    var series: [SeriesSpec]        // points, mark, colour or colour-by, fill, role (main, compare, background, highlight)
    var bands: [BandSpec]           // laps, zones
}
```

`ChartSpec` and `ChartView` live in the rzutils package, not in ConnectStats (owner, 2026-12-02):
FlightLogStats draws with `GCSimpleGraphView` too and gets the same layer. The builders that turn
a ConnectStats analysis into a spec stay in ConnectStats.
`ChartSpec` is a plain `Codable` value in a pure-Swift target that builds on Linux. `ChartView`
needs Swift Charts, so it sits in an Apple-only target.

`ChartSpec` is the modern form of `GCSimpleGraphCachedDataSource`: a value that says what to
draw. One `ChartView` renders any spec with Swift Charts. This gives three things. Each of the
graphs of `+Templates.m` becomes a function that returns a spec and can be unit tested without
pixels. The renderer can be replaced for one chart type if Swift Charts cannot do it. And the
spec is `Codable`, so the same analysis can be returned by MCP as data.

Not recommended: porting `GCSimpleGraphView` to Swift (cost without gain), or a third-party
chart library (the owner's preference, and no library covers the gradient and unit-tick needs
without the same custom work).

### 6.3 Spike before committing

One to two days, on a phone, with a real 3 h ride at 1 s recording (about 11,000 points):

1. Line coloured by a third field, panned and zoomed.
2. Pan, zoom and tap ruler together on one chart. The legacy pinch and pan never worked well
   and is **not** to be reproduced (owner, 2026-12-02). The goal is what feels natural with Swift
   Charts: horizontal scroll, zoom on the x axis only (visible span), y fitted to what is
   visible, and a ruler on touch. Free two-axis pinch is dropped.
3. Two y axes (heart rate and pace reversed) with correct tick labels.

Pass means 60 fps while panning and no gesture conflicts. If one fails, that chart type gets a
SwiftUI `Canvas` renderer behind the same `ChartSpec`, and everything else stays on Swift Charts.
The spike result decides the design of the track graph screen in #122, so it should come first.

**Result (2026-12-02):** tried by the owner on a phone: the gradient works well, two axes and
the zoom work. Frame rate while panning was not reported. Swift Charts is kept, no `Canvas`
fallback. What the spike settled:
- The line coloured by a second field is a horizontal `LinearGradient` per segment, at most about
  150 stops, rather than one short series per colour.
- Only the visible window plus one screen each side is drawn, thinned to the min and max of each
  pixel bucket, recorded points only.
- Clipping the plot also clips the x labels of a scrollable chart, so values outside the fitted
  domain are drawn at its edge.
- Pace clips its slowest 2% when fitting y (confirmed by the owner, 2026-12-03).

`ChartView` (rzutils 2.0.0) was then seen on a simulator with real activities, through a spike
screen that is not merged: gradient, two axes, x zoom, pan, ruler, double tap reset, and a gap at
a recorded stop event. Found on the way:
- Double tap has to be a simultaneous gesture, the chart's selection wins over `onTapGesture`.
- A stop recorded as speed 0 (no stop event) is dropped by the legacy standard filter and leaves no
  gap marker, so the line is drawn across it. Decided (owner, 2026-12-03): the speed and pace line
  breaks there. Not for power or cadence, where zeros are frequent.

---

## 7. App, server and MCP

### 7.1 Who owns the statistics

The open question on #123 and on issue #4 of the connectstats_server repository. Recommendation: **the device computes the
statistics the app shows. The server computes its own for MCP. Both use the same definitions.**

Why the server cannot be the single owner:

- **It does not have all the data.** Strava and HealthKit data reach the app without passing
  through the ConnectStats server. HealthKit data must not leave the device without a privacy
  manifest change and consent.
- **Offline.** A training log that cannot total the week without a connection is a regression.
- **Old app versions stay in use for years** and compute locally. Server-owned stats would give
  two answers to the same user on two devices for a long time anyway.
- **Latency and cost.** Slicing is interactive (type, filter, to-date, field). A round trip per
  tap is worse than 10,000 rows in memory.

Why the app cannot be the single owner: MCP runs when the phone is asleep.

So there will be two places that compute. The risk is drift, and the answer is to share the
definition rather than the process:

1. **One Swift package for anything non-trivial**, built for iOS, macOS and Linux. Per-activity
   derived metrics (best-rolling curve, time in zone, normalized power, climb rate, calculated
   laps) run in the app directly, and on the server as a command-line tool at import, writing
   `activity_metrics`. This is the decision already taken for `fitjson`, extended by one tool.
2. **Simple aggregates stay where the data is.** Monthly totals in SQL or Python on the server
   are fine. They are checked against shared fixtures.
3. **Golden fixtures** (invented or anonymised activities, per the project rule): input columns
   and expected outputs as JSON, stored once, run by the Swift tests and by the server tests.
   A difference fails CI on whichever side changed.

The cost to be honest about: the Swift core must stay Linux-clean for as long as the server uses
it, and a rule change has to be released on both sides. That is still cheaper than two
implementations written from two readings of the same idea.

### 7.2 Serialization

`health-mcp.md` already fixes the wire shape for tracks: column by column, one array per field,
`null` where missing, real timestamps kept. The core adopts exactly that as its `Codable` form,
and adds the unit key and the field key per column:

```json
{ "index": {"key": "elapsed", "unit": "second", "values": [0, 1, 3, 4]},
  "columns": [ {"key": "heart_rate", "unit": "bpm", "values": [121, 122, null, 125]} ] }
```

One schema for `fitjson` output, the app's derived cache, MCP tool answers and test fixtures.
No binary format is needed at these sizes. If the derived cache needs speed later, the same
columns can be stored as raw `Double` blobs in SQLite.

### 7.3 Cache versions

Every cached result (calculated track, derived curve, stored summary) carries the version of the
algorithm that produced it, as `GCDerivedOrganizer` already does per activity. A version bump
triggers a background recompute. Calculated tracks and stored summary values have no stamp
today, so the first analysis ported for each of them brings one: a migration that adds the
version (per `database-schema.md`, never assuming a fresh database) and treats every existing
entry as version 0, which is recomputed. Until that migration ships, no intended difference
ships either. This is what makes it safe to fix rule 1 of §3.4 for existing
users, and it applies to `activity_metrics` on the server in the same way.

---

## 8. Migration path

The engine is large and trusted, so no big-bang rewrite. Each step ships on its own.

| Step | Content | Depends on | Blocks UI track? |
|---|---|---|---|
| 0. Seam | `UnitKey`, `FieldSpec`, `NumericColumn` as plain value types (S5). `ChartSpec` + `ChartView`. Builders for the track graph, lap and stats charts that read the **legacy** `GCTrackStats` and `GCHistory*` classes and return specs. Swift Charts spike (§6.3). | Nothing | No. This **is** #122 PR 2 and #123 |
| 1. Golden tests | For each row of §3.1 and §3.2, record the legacy output on the sample databases as JSON fixtures. Write down the implicit rules of §3.4 as tests. | Nothing | No |
| 2. Units and columns | `RZUnits`, `RZColumns` in rzutils with Linux CI. Bridges by key. Unit tests ported. | Decisions S1, S2, S6 | No |
| 3. Track analyses | Build the track table from `GCTrackPoint` once per activity. Port the analyses of §3.1 one at a time behind the builders of step 0. Each must match its fixture or be a listed intended change. | 1, 2 | No |
| 4. History analyses | Summary table from the organizer (it is already in memory). Port §3.2. Performance target of the UI plan: dashboard under 100 ms off main on 10,000 activities. | 1, 2 | No |
| 5. Derived store | Curve matrix, versioned cache, background recompute. | 3 | No |
| 6. Server | Column JSON in `fitjson`, a metrics tool for `activity_metrics`, shared fixtures in server CI. | 2, 3, FitFileParser on Linux | No |
| 7. Storage and cleanup | Load tracks straight into columns (skip `GCTrackPoint` objects). Remove `GCStatsDataSerie` use and the simple-graph code from ConnectStats. RZUtils keeps the Obj-C classes until the other apps have moved. | 3, 4, 5 | No |

Steps 0 and 1 are worth doing even if the rest is postponed. Step 7 is where the memory and
speed gains arrive, and it is the only step that touches persistence. It needs no database
migration if columns are built from the existing track tables at load.

Intended differences from legacy (each behind a cache version bump; power weighting is decided
in S9, the others are to be confirmed when they are ported): smoothing
done on speed and shown as pace, time-based smoothing windows, explicit aggregation per field
(in particular power weighted by time instead of by count). Each one ships together with the
version stamp of §7.3 for the cache it affects, in step 3 for calculated tracks and step 4 for
summary values.

Already shipped, in the legacy engine (issue #123 first PR): **power across activities is
weighted by time** (S9). `GCHistoryAggregatedDataHolder` computes `gcAggregatedWvg` over the
activities that have the field only (the old running average weighted by every activity's
duration, so a ride without a power meter pulled the week's power down) and prefers it for
power; `GCHistoryFieldSummaryDataHolder` and `SummaryStatistics` weight power by time
(`GCField.sumWeightBy`). Summary values are computed when shown, not stored, so no cache
version is needed; users will see different weekly and monthly power averages. The
same `wvg` now covers only the activities that have the field for every field, so the
legacy stats cell's extra weighted row for HR, cadence and the like also changes: before, an
activity without HR still added its duration to the weight. Intended, not a regression.

Already shipped, in the legacy engine (issue #123 part 2 step 2): **performance daily loads
are calendar days.** `GCHistoryPerformanceAnalysis` summed by 24 h from the first activity
read, so the days started at that activity's time of day and moved with the lookback.
`dailySumsOf:calendar:` sums by day of the stats calendar, one point at the start of each
calendar day (a rest day is a load of 0 as before). Days are 23 to 25 h long around a
daylight saving change, so `dailyMovingAverageOf:days:` keeps half a day of slack on the
window (each day and the n before it, as the 24 h grid did), the lookback starts at the
start of its day and the long term's shift is in calendar days. Computed when
shown (summary card, screens, legacy summary, thumbnails), never stored: no cache version.
On `test_activities_stats.db` the running and cycling curves end on the same values; the
all-sports curve, where activities near midnight changed day, ends 3% lower (fitness) and
11% higher (fatigue).

Already shipped (issue #209): **the modern UI's Fitness and Fatigue are exponential averages**
(42 and 7 days) from the first activity to today, on the scale of the user's own history. In
Swift (`PerformanceLoad`), the first of these analyses out of the legacy engine, whose simple
averages remain for the classic UI only. The definition, for the server and MCP later, is in
`ui-modern-foundation.md`, "Fitness and Fatigue".

Already shipped as a display-only difference (no cache affected, issue #122 second PR): the
modern track graph smooths speed and pace in m/s and converts to pace afterwards, and a
missing row restarts the window instead of counting as 0 (`ui-modern-foundation.md`).

---

## 9. Decisions

The owner accepted all seven recommendations on 2026-12-02, S4 in particular. Four
additions from the same discussion, which have no row in the table below:

- **S5 refined: the renderer comes first, shaped by the target.** The seam of step 0 is written
  in the target's vocabulary from the start, so it does not have to be redone. The small value
  types `UnitKey`, `FieldSpec` and `NumericColumn` (storage and metadata only, no kernels) are
  defined first, and the chart builders return series made of them, filled from the legacy
  engine through the bridges. They are created directly in the new rzutils targets
  of S6, not as copies in ConnectStats, so there is one definition from the start. Step 2 of §8
  then adds conversions, formatting and kernels to the same targets. The analysis kernels still
  come later, one at a time (§8).
- **S8: deployment target.** No compatibility with older iOS is needed: older devices keep the
  current version. Raise the minimum to **iOS 26** when the track graph work starts. iOS 27 runs
  on the same devices as iOS 26 (iPhone 11 and later), but the WWDC 2026 write-ups checked list no
  Swift Charts change in iOS 27, so there is no charting reason to require it yet. Revisit if the
  spike of §6.3 hits a limit that iOS 27 removes. To check first: CI must build with the
  matching Xcode, and an app built with the iOS 27 SDK needs a scene delegate to launch.

- **S9, decided: power is weighted by time.** Averaging power across activities by count is a
  mistake (owner, 2026-12-02). The new engine weights it by time, like heart rate (§5.3). It
  changes numbers users already see, so it ships with the version stamp of §7.3 for stored
  summary values and is listed as an intended difference (§8).

- **S10, decided: `ChartSpec` and `ChartView` live in rzutils** (§6.2), with the column and unit
  types. The plan for that library is `designs/columns-and-units.md` in the rzutils repository
  (its issue 1).

The table below is the record of what was asked and recommended.

| # | Question | Recommendation | Main alternative |
|---|---|---|---|
| S1 | Target of the data layer | Purpose-built typed columns with unit and aggregation per column (§4.3) | General pandas-like frame (more API, weaker guarantees) |
| S2 | Units | Own `UnitKey` / `FieldSpec` / `UnitFormat` split, existing keys kept, Foundation at the edge (§5.3) | Foundation `Measurement` everywhere (loses pace, aggregation, formatting control) |
| S3 | Renderer | Swift Charts behind `ChartSpec`, spike first, `Canvas` fallback per chart type (§6) | Rewrite the custom renderer in Swift |
| S4 | Stats ownership | Device computes for the app, server for MCP, one shared Swift core and fixtures (§7.1) | Server owns (breaks offline, HealthKit, Strava data) |
| S5 | Order | UI screens now on the legacy engine through the seam. Engine swapped after (§8) | Engine first (stalls #122 and #123 for months) |
| S6 | Home of the code | New pure-Swift targets in rzutils with Linux CI, `DataFrame` untouched for now (§4.4) | Change `DataFrame` in place (breaks FlightLog1000) or keep it inside ConnectStats (no reuse) |
| S7 | Legacy behaviours that turn out to be wrong | Fix them, list them, bump the cache version | Reproduce bit for bit |

## 10. Risks

- **Scope.** This is the largest change in the modernization. The seam (step 0) keeps it
  optional at every later step.
- **Silent numeric changes.** Mitigated by step 1 before any port, and by the "listed intended
  change" rule.
- **Linux portability as an ongoing cost**, worth it only if S4 is accepted.
- **Swift Charts limits** found late. Mitigated by the spike and the `Canvas` fallback.
- **Two engines for a while.** The bridges exist so that a screen can mix old and new series. They
  must be deleted at step 7, not kept.
