//  MIT License
//
//  Created on 03/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import XCTest
@testable import ConnectStats
import RZUtils
import RZChartSpec

/// The modern stats screen (#123): the power weighting fix in the legacy engine, the
/// controls, the builders, the analysis cards, and golden aggregates and analyses of
/// `test_activities_stats.db`.
/// Activities are invented, except for the golden test.
final class GCTestModernStats: XCTestCase {

    var calendar: Calendar { GCAppGlobal.calculationCalendar() }
    let en = Locale(identifier: "en_GB")

    /// Fresh field cache, settings and time zone per test, as `GCTestCase` gives the Obj-C
    /// tests: fields registered by earlier tests in the global cache otherwise change the
    /// units (and so the values) the legacy engine aggregates, and the golden file with them.
    private var helper: GCTestsHelper?

    override func setUp() {
        super.setUp()
        let helper = GCTestsHelper()
        helper.setUp()
        self.helper = helper
    }

    override func tearDown() {
        helper?.tearDown()
        helper = nil
        super.tearDown()
    }

    func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// An invented activity with a real summaryData (see `GCTestModernListParity`).
    func activity(_ id: String, _ type: GCActivityType, _ date: Date, duration: Double,
                  distance: Double? = nil, power: Double? = nil, elevation: Double? = nil) -> GCActivity {
        let act = GCActivity()
        act.activityId = id
        act.activityName = id
        act.date = date
        act.changeActivityType(type)
        var values: [GCField: GCActivitySummaryValue] = [:]
        func set(_ flag: gcFieldFlag, _ unit: GCUnit, _ value: Double) {
            let field = GCField(for: flag, andActivityType: act.activityType)!
            values[field] = GCActivitySummaryValue(for: field, value: GCNumberWithUnit(unit: unit, andValue: value))
        }
        set(.sumDuration, GCUnit.second(), duration)
        if let distance {
            set(.sumDistance, GCUnit.meter(), distance)
            set(.weightedMeanSpeed, GCUnit.mps(), distance / duration)
        }
        if let power {
            set(.power, GCUnit(forKey: "watt")!, power)
        }
        if let elevation {
            set(.altitudeMeters, GCUnit.meter(), elevation)
        }
        act.updateSummaryData(values)
        return act
    }

    /// One week of rides: 1 h at 200 W, 30 min at 100 W, 30 min with no power meter.
    func powerWeek() -> [GCActivity] {
        let cycling = GCActivityType.cycling()
        return [
            activity("p1", cycling, date(2026, 11, 3), duration: 3_600, distance: 30_000, power: 200),
            activity("p2", cycling, date(2026, 11, 4), duration: 1_800, distance: 15_000, power: 100),
            activity("p3", cycling, date(2026, 11, 5), duration: 1_800, distance: 15_000),
        ]
    }

    // MARK: - Power weighted by time (intended change, stats-graphs-modernization.md §8)

    func testAggregatedPowerIsWeightedByTimeOfActivitiesWithPower() throws {
        let stats = GCHistoryAggregatedStats(forActivityType: GC_TYPE_CYCLING)
        stats.activities = powerWeek()
        stats.aggregate(.weekOfYear, referenceDate: nil, ignoreMode: .activityFocus)
        let holder = try XCTUnwrap(stats.data(for: date(2026, 11, 4)))
        let field = try XCTUnwrap(GCField(for: .power, andActivityType: GC_TYPE_CYCLING))
        let watt = try XCTUnwrap(GCUnit(forKey: "watt"))

        // (3600 x 200 + 1800 x 100) / 5400; the ride without power is not a 0.
        let preferred = try XCTUnwrap(holder.preferredNumber(withUnit: field)).convert(to: watt).value
        XCTAssertEqual(preferred, 166.667, accuracy: 0.01)
        XCTAssertEqual(holder.preferredAggregatedType(for: field), .wvg)
        let wvg = try XCTUnwrap(holder.number(withUnit: field, statType: .wvg)).convert(to: watt).value
        XCTAssertEqual(wvg, 166.667, accuracy: 0.01)
        // The plain average is still by count, and only over the rides with power.
        let avg = try XCTUnwrap(holder.number(withUnit: field, statType: .avg)).convert(to: watt).value
        XCTAssertEqual(avg, 150, accuracy: 0.01)
        XCTAssertEqual(holder.number(withUnit: field, statType: .cnt)?.value ?? 0, 2, accuracy: 0.01)
    }

    func testFieldSummaryPowerIsWeightedByTime() throws {
        let stats = GCHistoryFieldSummaryStats(activities: powerWeek(), activityTypeSelection: nil,
                                               referenceDate: nil, ignoreMode: .activityFocus)
        let field = try XCTUnwrap(GCField(for: .power, andActivityType: GC_TYPE_CYCLING))
        let watt = try XCTUnwrap(GCUnit(forKey: "watt"))
        let holder: GCHistoryFieldSummaryDataHolder? = stats.data(for: field)
        let average = try XCTUnwrap(holder?.weightedAverage(withUnit: .all)).convert(to: watt).value
        XCTAssertEqual(average, 166.667, accuracy: 0.01)
        XCTAssertEqual(field.sumWeightBy, .time)
    }

    func testHeartRateKeepsItsWeighting() throws {
        // Only power changes: other averages keep the unit's weighting.
        let field = try XCTUnwrap(GCField(for: .weightedMeanHeartRate, andActivityType: GC_TYPE_CYCLING))
        XCTAssertEqual(field.sumWeightBy, field.unit().sumWeightBy)
    }

    // MARK: - Controls

    func testControlsRoundTripThroughLegacyConfig() {
        var controls = StatsControls()
        controls.typeKey = GC_TYPE_CYCLING
        controls.matchPrimaryType = false
        controls.view = .calendar
        controls.period = .month
        controls.lookback = .sixMonths
        controls.periodType = .toDate
        controls.comparison = .percent
        controls.graph = .cumulative
        controls.useFilter = true
        let config = controls.config(from: nil)
        XCTAssertEqual(config.viewChoice, .calendar)
        XCTAssertEqual(config.calendarConfig.calendarUnit, .month)
        XCTAssertEqual(StatsControls(config: config), controls)

        controls.view = .fields
        controls.period = .all
        controls.periodType = .rolling
        XCTAssertEqual(StatsControls(config: controls.config(from: config)), controls)
    }

    func testControlsNormalize() {
        var controls = StatsControls()
        controls.view = .dashboard
        controls.period = .all
        controls.lookback = .threeMonths
        let normal = controls.normalized()
        XCTAssertEqual(normal.period, .year, "no all bucket outside Fields")
        XCTAssertEqual(normal.lookback, .all, "years only look back over all")

        var fields = StatsControls()
        fields.view = .fields
        fields.periodType = .toDate
        XCTAssertEqual(fields.normalized().periodType, .calendar)

        var month = StatsControls()
        month.period = .month
        month.lookback = .threeMonths
        XCTAssertEqual(month.normalized().lookback, .all)
    }

    // MARK: - Dashboard builder

    func testFilledAddsEmptyBucketsThroughCurrent() {
        let week = DateComponents(day: 7)
        let first = calendar.dateInterval(of: .weekOfYear, for: date(2026, 10, 7))!.start
        let third = calendar.date(byAdding: week, to: calendar.date(byAdding: week, to: first)!)!
        let current = calendar.date(byAdding: .weekOfYear, value: 4, to: first)!
        let buckets = [StatsBucket(start: third, count: 1), StatsBucket(start: first, count: 2)]
        let filled = StatsDashboardBuilder.filled(buckets, component: .weekOfYear, from: nil, through: current,
                                                  calendar: calendar)
        XCTAssertEqual(filled.count, 5)
        XCTAssertEqual(filled.map(\.count), [2, 0, 1, 0, 0])
        XCTAssertEqual(filled.first?.start, first)
        XCTAssertEqual(filled.last?.start, current)

        // A lookback that starts mid-week keeps the week that holds it.
        let from = calendar.date(byAdding: .day, value: 10, to: first)!
        let cut = StatsDashboardBuilder.filled(buckets, component: .weekOfYear, from: from, through: current,
                                               calendar: calendar)
        XCTAssertEqual(cut.first?.start, calendar.date(byAdding: .weekOfYear, value: 1, to: first))
    }

    func testPercentChangeIgnoresMissingPrevious() {
        let km = GCUnit.kilometer()
        let now = GCNumberWithUnit(unit: km, andValue: 30)
        XCTAssertNil(StatsDashboardBuilder.percentChange(now, nil))
        XCTAssertNil(StatsDashboardBuilder.percentChange(now, GCNumberWithUnit(unit: km, andValue: 0)))
        XCTAssertEqual(StatsDashboardBuilder.percentChange(now, GCNumberWithUnit(unit: GCUnit.meter(), andValue: 20_000)) ?? 0,
                       50, accuracy: 1e-9)
        XCTAssertEqual(StatsDashboardBuilder.signedPercent(50, locale: en), "+50%")
        XCTAssertEqual(StatsDashboardBuilder.signedPercent(-0.3, locale: en), "0%")
        XCTAssertEqual(StatsDashboardBuilder.signedPercent(-12, locale: en), "-12%")
    }

    func testDashboardModel() throws {
        let now = date(2026, 12, 2)
        let run = GCActivityType.running()
        let activities = [
            activity("r1", run, date(2026, 12, 1), duration: 3_000, distance: 10_000, elevation: 50),
            activity("r2", run, date(2026, 11, 24), duration: 1_500, distance: 5_000),
            activity("r3", run, date(2026, 11, 2), duration: 6_000, distance: 20_000, elevation: 200),
        ]
        var controls = StatsControls()
        controls.typeKey = GC_TYPE_RUNNING
        let request = StatsSource.Request(controls: controls, activities: activities, now: now, calendar: calendar,
                                          referenceDate: nil, cutOff: nil)
        let input = StatsSource.dashboard(request)
        XCTAssertEqual(input.current.count, 1)
        XCTAssertEqual(input.previous.count, 1, "last week to the same day: Tuesday's run, not later ones")

        let model = StatsDashboardBuilder(system: .metric, locale: en, calendar: calendar).model(input)
        XCTAssertEqual(model.title, "This week")
        XCTAssertEqual(model.tiles.map(\.id), ["distance", "duration", "elevation"])
        XCTAssertEqual(model.tiles.first?.delta, "+100% vs last week")
        XCTAssertNil(model.tiles.last?.delta, "no elevation last week: no delta")
        XCTAssertEqual(model.barsMetric, .distance)
        let bars = try XCTUnwrap(model.bars)
        XCTAssertEqual(bars.series.first?.mark, .bar)
        XCTAssertEqual(bars.series.last?.id, "peak")
        XCTAssertFalse(model.isEmpty)
        XCTAssertTrue(model.records.contains { $0.title == "Longest distance" && $0.activityId == "r3" })
    }

    // MARK: - Calendar builder

    func testCalendarComparison() {
        let builder = StatsCalendarBuilder(system: .metric, locale: en, calendar: calendar)
        let formatter = MetricFormatter(system: .metric, locale: en)
        let km = GCUnit.kilometer()
        let value = GCNumberWithUnit(unit: km, andValue: 30)
        let before = GCNumberWithUnit(unit: km, andValue: 20)
        XCTAssertNil(builder.compare(value, before, .none, formatter: formatter).0)
        let percent = builder.compare(value, before, .percent, formatter: formatter)
        XCTAssertEqual(percent.0, "+50%")
        XCTAssertEqual(percent.1, true)
        let diff = builder.compare(value, before, .difference, formatter: formatter)
        XCTAssertEqual(diff.0?.hasPrefix("+"), true)
        XCTAssertNil(builder.compare(value, nil, .percent, formatter: formatter).0)

        // A lower pace is better.
        let pace = GCUnit(forKey: "minperkm")!
        let faster = builder.compare(GCNumberWithUnit(unit: pace, andValue: 5), GCNumberWithUnit(unit: pace, andValue: 5.5),
                                     .difference, formatter: formatter)
        XCTAssertEqual(faster.1, true)
        XCTAssertEqual(faster.0?.hasPrefix("-"), true)
    }

    // MARK: - Store

    @MainActor
    func testStalePublishIsDropped() {
        RZFileOrganizer.removeEditableFile("test_modern_stats.db")
        let db = FMDatabase(path: RZFileOrganizer.writeableFilePath("test_modern_stats.db"))
        db.open()
        defer { db.close() }
        GCActivitiesOrganizer.ensureDbStructure(db)
        let store = StatsStore(organizer: GCActivitiesOrganizer(testModeWithDb: db))
        store.rebuild()
        let stale = store.generation
        store.rebuild()
        var built = StatsStore.Built()
        built.typeChoices = [StatsTypeChoice(key: "stale", name: "stale")]
        store.publish(built, generation: stale)
        XCTAssertTrue(store.typeChoices.allSatisfy { $0.key != "stale" })
    }

    /// The period chosen comes back at the next launch (a new store), and only the period.
    @MainActor
    func testPeriodIsRemembered() throws {
        let suite = "GCTestModernStats.period"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        RZFileOrganizer.removeEditableFile("test_modern_stats.db")
        let db = FMDatabase(path: RZFileOrganizer.writeableFilePath("test_modern_stats.db"))
        db.open()
        defer { db.close() }
        GCActivitiesOrganizer.ensureDbStructure(db)
        let organizer = GCActivitiesOrganizer(testModeWithDb: db)
        func launch(_ config: GCStatsMultiFieldConfig? = nil) -> StatsStore {
            StatsStore(organizer: organizer, config: config, defaults: defaults)
        }

        var store = launch()
        XCTAssertEqual(store.controls.period, .week, "nothing remembered yet")
        store.update { $0.comparison = .percent }
        XCTAssertNil(StatsControls.storedPeriod(in: defaults), "another control is not a chosen period")

        store.update { $0.period = .year }
        store = launch()
        XCTAssertEqual(store.controls.period, .year)
        XCTAssertEqual(store.controls.lookback, .all, "years only look back over all")
        XCTAssertEqual(store.config.calendarConfig.calendarUnit, .year, "the legacy config follows")
        XCTAssertEqual(store.controls.comparison, .none, "only the period is remembered")

        // "All" exists only in Fields, and the screen opens on the dashboard.
        store.update { $0.view = .fields }
        store.update { $0.period = .all }
        XCTAssertEqual(StatsControls.storedPeriod(in: defaults), .all)
        store = launch()
        XCTAssertEqual(store.controls.view, .dashboard)
        XCTAssertEqual(store.controls.period, .year)

        var given = StatsControls()
        given.period = .month
        XCTAssertEqual(launch(given.config(from: nil)).controls.period, .month, "a given config wins")

        defaults.set("decade", forKey: "net.ro-z.connectstats.modern.statsPeriod")
        XCTAssertEqual(launch().controls.period, .week, "a value this version does not know")
    }

    // MARK: - Golden aggregates

    /// What the dashboard reads per bucket, for running, cycling and all sports, recorded
    /// once from the legacy engine on `test_activities_stats.db`. Records when the file is
    /// missing or `GOLDEN_RECORD=1`; a change in the numbers then fails until it is
    /// recorded again on purpose.
    func testGoldenDashboardAggregates() throws {
        guard let db = GCTestsSamples.sampleActivityDatabase("test_activities_stats.db") else {
            throw XCTSkip("test_activities_stats.db not available")
        }
        let organizer = GCActivitiesOrganizer(testModeWithDb: db)
        var lines: [String] = []
        for typeKey in [GC_TYPE_RUNNING, GC_TYPE_CYCLING, GC_TYPE_ALL] {
            for period in [StatsControls.Period.week, .month, .year] {
                var controls = StatsControls()
                controls.typeKey = typeKey
                controls.period = period
                let request = StatsSource.Request(controls: controls, activities: organizer.activities, now: Date(),
                                                  calendar: calendar, referenceDate: nil, cutOff: nil)
                for bucket in StatsSource.buckets(request, period: period).sorted(by: { $0.start < $1.start }) {
                    var parts = ["\(typeKey)", period.rawValue, ISO8601DateFormatter().string(from: bucket.start),
                                 "n=\(bucket.count)"]
                    for metric in StatsMetric.allCases {
                        guard let number = bucket.main(metric) else { continue }
                        let unit = number.unit.key
                        parts.append("\(metric.rawValue)=\(String(format: "%.4f", number.value)) \(unit)")
                    }
                    lines.append(parts.joined(separator: " "))
                }
            }
        }
        let text = lines.joined(separator: "\n") + "\n"
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("golden", isDirectory: true)
            .appendingPathComponent("stats_dashboard_aggregates.txt")
        let record = ProcessInfo.processInfo.environment["GOLDEN_RECORD"] == "1"
        if record || !FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            throw XCTSkip("Recorded \(lines.count) buckets to \(url.path)")
        }
        let golden = try String(contentsOf: url, encoding: .utf8)
        let expected = golden.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, expected.count)
        for (line, want) in zip(lines, expected) where line != want {
            XCTFail("got  \(line)\nwant \(want)")
        }
    }

    // MARK: - Analysis cards

    func line(_ points: [(Double, Double)], start: Date? = nil, label: String? = nil,
              secondary: Bool = false) -> StatsAnalysisLine {
        StatsAnalysisLine(x: points.map(\.0), y: points.map(\.1), start: start, label: label, secondary: secondary)
    }

    func testAnalysesWithNothingShowTheLegacyEmptyText() {
        let model = StatsAnalysesBuilder(locale: en, calendar: calendar)
            .model(StatsAnalysesInput(), now: date(2026, 12, 4), bestRollingKey: nil)
        XCTAssertEqual(model.cards.map(\.kind), StatsAnalysisKind.allCases, "the legacy order")
        XCTAssertTrue(model.cards.allSatisfy { $0.spec == nil && $0.empty == "Not enough points" })
        XCTAssertNil(model.bestRollingKey)
    }

    /// Eight years: the newest six on the current year, and the best older one behind
    /// when it ends above them all, as the legacy graph.
    func testCumulativeLaysYearsOverTheCurrentOne() throws {
        let km = GCUnit.kilometer()
        var lines: [StatsAnalysisLine] = []
        for (i, year) in (2019...2026).reversed().enumerated() {
            // 2019 ends highest, 2026 (the newest) is the shortest so far.
            let total = year == 2019 ? 5_000.0 : 1_000.0 + Double(i) * 10
            lines.append(line([(0, 10), (86_400.0 * 100, total)], start: date(year, 1, 1, hour: 0)))
        }
        let input = StatsCumulativeInput(metric: .distance, unit: km, component: .year, lines: lines)
        let builder = StatsAnalysesBuilder(locale: en, calendar: calendar)
        let built = try XCTUnwrap(builder.cumulativeSpec(input, now: date(2026, 12, 4)))
        XCTAssertEqual(built.spec.series.count, 7, "six years and the best older one")
        XCTAssertEqual(built.legend.first?.name, "2026 (last)")
        XCTAssertEqual(built.legend.last?.name, "2019 (best)")
        XCTAssertTrue(built.legend.last?.dimmed ?? false)
        XCTAssertEqual(built.spec.series.last?.role, .highlight, "the newest is drawn on top")
        let start = calendar.dateInterval(of: .year, for: date(2026, 12, 4))!.start.timeIntervalSince1970
        XCTAssertEqual(built.spec.series.last?.x[0], start, "every year starts on this year's start")
        XCTAssertEqual(built.spec.y.first?.includesZero, true)
        XCTAssertEqual(built.spec.x.format, .date(unit: .month))

        // The best older year is left out when a shown one ends above it: both older years
        // (2020 at index 6, 2019 at index 7) end below the shown ones (1,000 to 1,050).
        lines[6] = line([(0, 10), (86_400, 600)], start: date(2020, 1, 1, hour: 0))
        lines[7] = line([(0, 10), (86_400, 500)], start: date(2019, 1, 1, hour: 0))
        let without = try XCTUnwrap(builder.cumulativeSpec(StatsCumulativeInput(metric: .distance, unit: km,
                                                                                component: .year, lines: lines),
                                                           now: date(2026, 12, 4)))
        XCTAssertEqual(without.spec.series.count, 6)
    }

    func testPerformanceIsOnTheScaleOfTheHistory() throws {
        let builder = StatsAnalysesBuilder(locale: en, calendar: calendar)
        let input = StatsPerformanceInput(fitness: line([(1, 15), (2, 20)], label: "Fitness"),
                                          fatigue: line([(1, 10), (2, 30)], label: "Fatigue", secondary: true),
                                          highestFatigue: 40)
        let built = try XCTUnwrap(builder.performanceSpec(input))
        let fitness = try XCTUnwrap(built.spec.series.first { $0.id == "fitness" })
        // 100 is the highest Fatigue of all the history, 40, although only 30 is shown.
        XCTAssertEqual(fitness.y[0] ?? -1, 37.5, accuracy: 1e-9)
        XCTAssertEqual(fitness.y[1] ?? -1, 50, accuracy: 1e-9)
        XCTAssertEqual(built.spec.y.first?.includesZero, true)
        XCTAssertEqual(built.legend.map(\.name), ["Fitness", "Fatigue"])
        let none = StatsPerformanceInput(fitness: line([(1, 0), (2, 0)]), fatigue: line([(1, 0), (2, 0)]), highestFatigue: 0)
        XCTAssertNil(builder.performanceSpec(none), "no load at all: not enough points")
    }

    func testBestRollingSpeedAsPaceInMiles() throws {
        let pace = try XCTUnwrap(GCUnit(forKey: "minpermile"))
        let mile = try XCTUnwrap(GCUnit(forKey: "mile"))
        let month = date(2026, 12, 1, hour: 0)
        let curves: [StatsBestRollingPeriod: StatsAnalysisLine] = [
            .month: line([(1, 7.5), (3, 8)]),
            .year: line([(1, 7), (3, 7.6), (5, 0)]),
            .previousMonth: line([]),
        ]
        let input = StatsBestRollingInput(field: StatsAnalysisFieldChoice(key: "WeightedMeanSpeed", name: "Pace"),
                                          isPower: false, xUnit: mile, unit: pace, month: month, curves: curves)
        let builder = StatsAnalysesBuilder(locale: en, calendar: calendar)
        let built = try XCTUnwrap(builder.bestRollingSpec(input))
        XCTAssertEqual(built.legend.map(\.name), ["Dec 2026", "2026"], "month first; no empty curve")
        XCTAssertEqual(built.spec.series.last?.role, .highlight, "the month on top")
        XCTAssertEqual(built.spec.series.first?.y.count, 2, "a pace of 0 is not a value")
        XCTAssertEqual(built.spec.x.unitLabel, mile.abbr)
        XCTAssertEqual(built.spec.y.first?.reversed, true, "a faster pace is higher")
        let model = builder.model(StatsAnalysesInput(bestRolling: input), now: month, bestRollingKey: nil)
        XCTAssertEqual(model.card(.bestRolling)?.title, "Best Pace")
        XCTAssertEqual(model.bestRollingKey, "WeightedMeanSpeed")
    }

    func testBestRollingPowerIsOnALogX() throws {
        let watt = try XCTUnwrap(GCUnit(forKey: "watt"))
        let input = StatsBestRollingInput(field: StatsAnalysisFieldChoice(key: "WeightedMeanPower", name: "Power"),
                                          isPower: true, xUnit: GCUnit.second(), unit: watt,
                                          month: date(2026, 12, 1, hour: 0),
                                          curves: [.month: line([(5, 600), (300, 300), (3_600, 220)])])
        let built = try XCTUnwrap(StatsAnalysesBuilder(locale: en, calendar: calendar).bestRollingSpec(input))
        XCTAssertEqual(built.spec.x.scale, .log)
        XCTAssertEqual(built.spec.x.format, .duration(secondsPerUnit: 1))
    }

    func testDerivedHistoryLegendHasTheLongTermsOnly() throws {
        let watt = try XCTUnwrap(GCUnit(forKey: "watt"))
        let input = StatsDerivedHistoryInput(title: "2 Weeks Max Power", unit: watt, lines: [
            line([(1, 300), (2, 310)], label: "CP 01:00"),
            line([(1, 290), (2, 300)], label: "CP 01:00", secondary: true),
            line([(1, 200), (2, 210)], label: "CP 30:00"),
            line([(1, 190), (2, 205)], label: "CP 30:00", secondary: true),
        ])
        let built = try XCTUnwrap(StatsAnalysesBuilder(locale: en, calendar: calendar).derivedHistorySpec(input))
        XCTAssertEqual(built.legend.map(\.name), ["CP 01:00", "CP 30:00"])
        XCTAssertEqual(built.spec.series.count, 4)
        let one = built.spec.series.filter { $0.name == "CP 01:00" }
        XCTAssertEqual(Set(one.map(\.colorIndex)).count, 1, "a point's two lines share a colour")
        XCTAssertEqual(built.spec.series.prefix(2).allSatisfy { $0.role == .main }, true, "short terms behind")
    }

    @MainActor
    func testStaleAnalysesAreDropped() {
        RZFileOrganizer.removeEditableFile("test_modern_stats_analyses.db")
        let db = FMDatabase(path: RZFileOrganizer.writeableFilePath("test_modern_stats_analyses.db"))
        db.open()
        defer { db.close() }
        GCActivitiesOrganizer.ensureDbStructure(db)
        let store = StatsStore(organizer: GCActivitiesOrganizer(testModeWithDb: db))
        store.rebuildAnalyses()
        let stale = store.analysesGeneration
        store.rebuildAnalyses()
        let model = StatsAnalysesModel(cards: [], bestRollingFields: [], bestRollingKey: "stale")
        store.publishAnalyses(model, generation: stale)
        XCTAssertNotEqual(store.analyses?.bestRollingKey, "stale")
    }

    /// The cumulative and performance analyses of `test_activities_stats.db`, read through
    /// the legacy engine, recorded once (same rules as the dashboard golden file). The
    /// best rolling cards need derived curves computed from tracks, which the sample
    /// database does not have: their builders are covered above.
    func testGoldenAnalyses() throws {
        guard let db = GCTestsSamples.sampleActivityDatabase("test_activities_stats.db") else {
            throw XCTSkip("test_activities_stats.db not available")
        }
        let organizer = GCActivitiesOrganizer(testModeWithDb: db)
        let iso = ISO8601DateFormatter()
        func number(_ value: Double?) -> String { value.map { String(format: "%.4f", $0) } ?? "-" }
        var lines: [String] = []
        for typeKey in [GC_TYPE_RUNNING, GC_TYPE_CYCLING, GC_TYPE_ALL] {
            var controls = StatsControls()
            controls.typeKey = typeKey
            for metric in StatsCumulativeChoice.metrics {
                let request = StatsAnalysesSource.Request(controls: controls, config: controls.config(from: nil),
                                                          organizer: organizer, now: Date(), calendar: calendar,
                                                          cumulative: metric, bestRollingKey: nil, readDerived: false)
                guard let cumulative = StatsAnalysesSource.cumulative(request, typeKey: StatsSource.fieldTypeKey(controls)) else {
                    lines.append("\(typeKey) cumulative \(metric.rawValue) none")
                    continue
                }
                for one in cumulative.lines {
                    lines.append(["\(typeKey)", "cumulative", metric.rawValue, "\(cumulative.component)",
                                  one.start.map { iso.string(from: $0) } ?? "-", "n=\(one.x.count)",
                                  "last=\(number(one.y.last)) \(cumulative.unit.key)"].joined(separator: " "))
                }
            }
            let request = StatsAnalysesSource.Request(controls: controls, config: controls.config(from: nil),
                                                      organizer: organizer, now: organizer.lastActivity()!.date,
                                                      calendar: calendar, cumulative: .distance, bestRollingKey: nil, readDerived: false)
            if let performance = StatsAnalysesSource.performance(request, typeKey: StatsSource.fieldTypeKey(controls)) {
                for one in [performance.fitness, performance.fatigue] {
                    lines.append(["\(typeKey)", "performance", one.label ?? "-", "n=\(one.x.count)",
                                  "first=\(number(one.y.first))", "last=\(number(one.y.last))",
                                  "max=\(number(one.y.max()))"].joined(separator: " "))
                }
            } else {
                lines.append("\(typeKey) performance none")
            }
        }
        let text = lines.joined(separator: "\n") + "\n"
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("golden", isDirectory: true)
            .appendingPathComponent("stats_analyses.txt")
        let record = ProcessInfo.processInfo.environment["GOLDEN_RECORD"] == "1"
        if record || !FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            throw XCTSkip("Recorded \(lines.count) lines to \(url.path)")
        }
        let golden = try String(contentsOf: url, encoding: .utf8)
        let expected = golden.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, expected.count)
        for (line, want) in zip(lines, expected) where line != want {
            XCTFail("got  \(line)\nwant \(want)")
        }
    }

    // MARK: - Performance

    /// A dashboard build over 10k activities: the target is under 100 ms on device.
    func testPerformanceDashboardBuild() {
        let activities = GCTestModernUIPerformance.activities
        var controls = StatsControls()
        controls.typeKey = GC_TYPE_RUNNING
        let request = StatsSource.Request(controls: controls, activities: activities, now: Date(timeIntervalSince1970: 1_796_040_000),
                                          calendar: calendar, referenceDate: nil, cutOff: nil)
        measure {
            _ = StatsStore.build(request, system: .metric, locale: en)
        }
    }
}
