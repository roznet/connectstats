//  MIT License
//
//  Created on 10/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import XCTest
@testable import ConnectStats
import RZUtils
import RZChartSpec
import SwiftUI

/// The full analysis screens (#123 part 2 step 2): their builders on invented curves, and
/// their reads of `test_activities_stats.db` through the legacy engine against the cards
/// (same options, same numbers) and against each other (months add up to the year).
final class GCTestModernStatsAnalysisScreens: XCTestCase {

    var calendar: Calendar { GCAppGlobal.calculationCalendar() }
    let en = Locale(identifier: "en_GB")

    /// Fresh field cache, settings and time zone per test (see `GCTestModernStats`).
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

    func line(_ points: [(Double, Double)], start: Date? = nil, label: String? = nil,
              secondary: Bool = false) -> StatsAnalysisLine {
        StatsAnalysisLine(x: points.map(\.0), y: points.map(\.1), start: start, label: label, secondary: secondary)
    }

    func builder(_ system: gcUnitSystem = .metric) -> StatsAnalysisScreenBuilder {
        StatsAnalysisScreenBuilder(system: system, locale: en, calendar: calendar)
    }

    // MARK: - Options

    func testLagPeriodsAreTheLegacyOnes() {
        XCTAssertEqual(StatsLagPeriod.none.legacy, gcLagPeriod.none)
        XCTAssertEqual(StatsLagPeriod.twoWeeks.legacy, gcLagPeriod.twoWeeks)
        XCTAssertEqual(StatsLagPeriod.sixMonths.legacy, gcLagPeriod.sixMonths)
        XCTAssertEqual(StatsLagPeriod.year.legacy, gcLagPeriod.year)
        XCTAssertEqual(StatsLagPeriod.allCases.count, 8)
    }

    /// The screen opens on the legacy derived history (`GCStatsDerivedHistory analysisWith:`).
    func testDerivedHistoryDefaultsAreTheLegacyOnes() {
        let legacy = GCModernDerivedHistoryOptions()
        let config = StatsDerivedHistoryScreenConfig()
        XCTAssertEqual(config.method.smoothing.long, legacy.longTermSmoothing)
        XCTAssertEqual(config.method.smoothing.short, legacy.shortTermSmoothing)
        XCTAssertEqual(config.longTerm.legacy, legacy.longTermPeriod)
        XCTAssertEqual(config.shortTerm.legacy, legacy.shortTermPeriod)
        XCTAssertEqual(config.lookback.legacy, legacy.lookbackPeriod)
        XCTAssertEqual(config.drop, legacy.drop)
        XCTAssertNil(legacy.shortTermX)
        // gcDerivedHistSmoothing: max 0, moving average 1, as GCStatsDerivedHistory setMethod:.
        XCTAssertEqual(StatsDerivedHistoryScreenConfig.Method.max.smoothing.long, 0)
        XCTAssertEqual(StatsDerivedHistoryScreenConfig.Method.max.smoothing.short, 0)
        XCTAssertEqual(StatsDerivedHistoryScreenConfig.Method.trend.smoothing.long, 1)
        XCTAssertEqual(StatsDerivedHistoryScreenConfig.Method.trend.smoothing.short, 1)
    }

    // MARK: - Empty states

    func testEmptyScreensShowTheLegacyText() {
        let b = builder()
        let models = [
            b.cumulative(nil, config: StatsCumulativeScreenConfig(), now: date(2026, 12, 4)),
            b.performance(StatsPerformanceScreenInput()),
            b.bestRolling(StatsBestRollingScreenInput(), config: StatsBestRollingScreenConfig()),
            b.derivedHistory(StatsDerivedHistoryScreenInput()),
        ]
        XCTAssertEqual(models.map(\.kind), StatsAnalysisKind.allCases)
        for model in models {
            XCTAssertNil(model.spec)
            XCTAssertEqual(model.empty, "Not enough points")
            XCTAssertTrue(model.points.isEmpty)
        }
        XCTAssertEqual(models[2].title, "Best efforts")
    }

    // MARK: - Best rolling

    func bestRollingInput(unit: GCUnit, xUnit: GCUnit, isPower: Bool, xScale: Double = 1,
                          curves: [StatsBestRollingPeriod: StatsAnalysisLine]) -> StatsBestRollingScreenInput {
        let field = StatsAnalysisFieldChoice(key: isPower ? "WeightedMeanPower" : "WeightedMeanSpeed",
                                             name: isPower ? "Power" : "Pace")
        let month = date(2026, 11, 1, hour: 0)
        return StatsBestRollingScreenInput(fields: [field], months: [month],
                                           curves: StatsBestRollingInput(field: field, isPower: isPower, xUnit: xUnit,
                                                                         unit: unit, month: month, curves: curves,
                                                                         xScale: xScale))
    }

    /// Pace in miles: the values at the race distances are the curve's own points (x in
    /// miles, looked up in meters), a pace of 0 or a point too far is missing, never 0.
    func testBestRollingPointsArePaceInMilesAtRaceDistances() throws {
        let pace = try XCTUnwrap(GCUnit(forKey: "minpermile"))
        let mile = try XCTUnwrap(GCUnit(forKey: "mile"))
        let perMeter = 1 / 1_609.344
        let input = bestRollingInput(unit: pace, xUnit: mile, isPower: false, xScale: perMeter, curves: [
            // 1 km at 7:00/mi, 5 km at 7:30/mi, 10 km pace 0 (a stop, not a value).
            .month: line([(1_000 * perMeter, 7), (5_000 * perMeter, 7.5), (10_000 * perMeter, 0)]),
            // 5 km 40 m away: within 1.5% of 5 km (75 m).
            .year: line([(5_040 * perMeter, 7.25), (21_097.5 * perMeter, 8)]),
            // 5 km 200 m away: too far, not interpolated.
            .allTime: line([(5_200 * perMeter, 6.5)]),
        ])
        var config = StatsBestRollingScreenConfig()
        config.shown = [.month, .year, .allTime]
        let model = builder(.imperial).bestRolling(input, config: config)
        XCTAssertNotNil(model.spec)
        XCTAssertEqual(model.points.map(\.label), ["1 km", "5 km", "Half marathon"],
                       "only distances some curve reaches; 10 km has a pace of 0 only")
        let fiveK = try XCTUnwrap(model.points.first { $0.label == "5 km" })
        XCTAssertEqual(fiveK.x, 5_000, "looked up in meters, as the derived curves store x")
        XCTAssertEqual(fiveK.cells.map(\.period), [.month, .year, .allTime], "display order")
        XCTAssertEqual(fiveK.cells[0].text, "07:30 min/mi", "the legacy pace format")
        XCTAssertEqual(fiveK.cells[1].text, "07:15 min/mi")
        XCTAssertNil(fiveK.cells[2].text, "200 m away is not the 5 km value")
        XCTAssertTrue(fiveK.cells[1].dimmed, "the year is the grey curve behind, as on the chart")
        XCTAssertEqual(model.spec?.x.scale, .linear)
        XCTAssertGreaterThan(model.rulerTolerance, 0)
        XCTAssertLessThan(model.rulerTolerance, 1, "a fraction of the miles shown")
    }

    func testBestRollingCurvesShownAndAllTime() throws {
        let watt = try XCTUnwrap(GCUnit(forKey: "watt"))
        let curve = line([(5, 600), (60, 400), (300, 300), (1_200, 250)])
        let input = bestRollingInput(unit: watt, xUnit: GCUnit.second(), isPower: true, curves: [
            .month: curve, .previousMonth: curve, .year: curve, .previousYear: curve, .allTime: curve,
        ])
        var config = StatsBestRollingScreenConfig()
        let card = try XCTUnwrap(builder().bestRolling(input, config: config).spec)
        XCTAssertEqual(card.series.count, 4, "the card's four curves by default")
        XCTAssertEqual(card.x.scale, .log, "power on a log x, as the legacy default")

        config.shown = [.month, .allTime]
        config.logX = false
        let model = builder().bestRolling(input, config: config)
        XCTAssertEqual(model.legend.map(\.name), ["Nov 2026", "All time"])
        XCTAssertEqual(model.spec?.x.scale, .linear)
        XCTAssertEqual(model.points.map(\.label), ["5 s", "1 min", "5 min", "20 min"])
        XCTAssertEqual(model.points.first?.cells.first?.text, "600 W")
        XCTAssertEqual(model.months.map(\.label), ["Nov 2026"])
        XCTAssertTrue(model.isPower)
    }

    // MARK: - Cumulative

    func testCumulativeByWeekWithAllLines() throws {
        let km = GCUnit.kilometer()
        var lines: [StatsAnalysisLine] = []
        // Ten weeks, newest first, each starting on its Monday.
        for i in 0..<10 {
            let start = calendar.dateInterval(of: .weekOfYear, for: date(2026, 12, 4))!.start
            let week = calendar.date(byAdding: .weekOfYear, value: -i, to: start)!
            lines.append(line([(0.0, 5.0), (86_400.0 * 3, 20 + Double(i))], start: week))
        }
        let input = StatsCumulativeInput(metric: .distance, unit: km, component: .weekOfYear, lines: lines)
        var config = StatsCumulativeScreenConfig()
        config.lines = 0
        let model = builder().cumulative(input, config: config, now: date(2026, 12, 4))
        let spec = try XCTUnwrap(model.spec)
        XCTAssertEqual(spec.series.count, 10, "all periods, so no best older one")
        XCTAssertEqual(spec.x.format, .date(unit: .day))
        XCTAssertEqual(spec.series.last?.role, .highlight, "the current week on top")
        XCTAssertEqual(model.legend.first?.name, "\(builderCards.bucketLabel(lines[0].start!, .weekOfYear)) (last)")
        XCTAssertEqual(model.rulerTolerance, 43_200)

        config.lines = 3
        let three = try XCTUnwrap(builder().cumulative(input, config: config, now: date(2026, 12, 4)).spec)
        XCTAssertEqual(three.series.count, 4, "the last three and the best older one")
    }

    var builderCards: StatsAnalysesBuilder { StatsAnalysesBuilder(locale: en, calendar: calendar) }

    // MARK: - Derived history

    func testDerivedHistoryKeepsTheXChoices() throws {
        let watt = try XCTUnwrap(GCUnit(forKey: "watt"))
        let history = StatsDerivedHistoryInput(title: "2 Weeks Max Power", unit: watt, lines: [
            line([(1, 300), (2, 310)], label: "CP 01:00"),
            line([(1, 290), (2, 300)], label: "CP 01:00", secondary: true),
        ])
        let xs = [StatsXChoice(value: 60, label: "01:00"), StatsXChoice(value: 1_800, label: "30:00")]
        let model = builder().derivedHistory(StatsDerivedHistoryScreenInput(fields: [], fieldKey: "WeightedMeanPower",
                                                                            history: history, xs: xs, points: xs))
        XCTAssertEqual(model.title, "2 Weeks Max Power")
        XCTAssertEqual(model.legend.map(\.name), ["CP 01:00"])
        XCTAssertEqual(model.shortX?.value, 60)
        XCTAssertEqual(model.longX?.value, 1_800)
        XCTAssertEqual(model.rulerTolerance, 3.5 * 86_400)
    }

    // MARK: - Store

    @MainActor
    func testStaleScreenBuildIsDropped() {
        RZFileOrganizer.removeEditableFile("test_modern_stats_screens.db")
        let db = FMDatabase(path: RZFileOrganizer.writeableFilePath("test_modern_stats_screens.db"))
        db.open()
        defer { db.close() }
        GCActivitiesOrganizer.ensureDbStructure(db)
        let controls = StatsControls()
        let store = StatsAnalysisStore(kind: .performance, controls: controls, config: controls.config(from: nil),
                                       organizer: GCActivitiesOrganizer(testModeWithDb: db))
        store.rebuildModel()
        let stale = store.generation
        store.rebuildModel()
        let model = StatsAnalysisScreenModel(kind: .performance, title: "stale", spec: nil, legend: [], empty: "")
        store.publish(model, generation: stale)
        XCTAssertNotEqual(store.model?.title, "stale")
    }

    /// The screens lay out and render with a model (a smoke test of the SwiftUI bodies,
    /// not a snapshot: nothing is compared).
    @MainActor
    func testScreensLayOut() throws {
        RZFileOrganizer.removeEditableFile("test_modern_stats_screens_layout.db")
        let db = FMDatabase(path: RZFileOrganizer.writeableFilePath("test_modern_stats_screens_layout.db"))
        db.open()
        defer { db.close() }
        GCActivitiesOrganizer.ensureDbStructure(db)
        let organizer = GCActivitiesOrganizer(testModeWithDb: db)
        let watt = try XCTUnwrap(GCUnit(forKey: "watt"))
        let curve = line([(5, 600), (60, 400), (300, 300), (1_200, 250)])
        let best = builder().bestRolling(bestRollingInput(unit: watt, xUnit: GCUnit.second(), isPower: true,
                                                          curves: [.month: curve, .year: curve]),
                                         config: StatsBestRollingScreenConfig())
        XCTAssertFalse(best.points.isEmpty)
        let performance = builder().performance(StatsPerformanceScreenInput(
            performance: StatsPerformanceInput(fitness: line([(1e9, 15), (1e9 + 86_400, 20)], label: "Fitness"),
                                               fatigue: line([(1e9, 10), (1e9 + 86_400, 30)], label: "Fatigue"),
                                               highestFatigue: 40),
            description: "Performance Distance"))
        for model in [best, performance] {
            let controls = StatsControls()
            let store = StatsAnalysisStore(kind: model.kind, controls: controls, config: controls.config(from: nil),
                                           organizer: organizer)
            store.publish(model, generation: store.generation)
            let host = UIHostingController(rootView: NavigationStack { StatsAnalysisScreen(store: store) })
            let window = try UIWindow.forTest(size: CGSize(width: 390, height: 844))
            window.rootViewController = host
            window.isHidden = false
            host.view.frame = window.bounds
            host.view.layoutIfNeeded()
            let image = UIGraphicsImageRenderer(size: window.bounds.size).image { context in
                host.view.layer.render(in: context.cgContext)
            }
            XCTAssertEqual(image.size.width, 390, "\(model.kind) renders")
            XCTAssertEqual(store.model?.title, model.title, "the build started on appear has not replaced it yet")
            window.isHidden = true
            window.rootViewController = nil
        }
    }

    // MARK: - Legacy reads of test_activities_stats.db

    func organizer() throws -> GCActivitiesOrganizer {
        guard let db = GCTestsSamples.sampleActivityDatabase("test_activities_stats.db") else {
            throw XCTSkip("test_activities_stats.db not available")
        }
        return GCActivitiesOrganizer(testModeWithDb: db)
    }

    func screenRequest(_ kind: StatsAnalysisKind, typeKey: String, organizer: GCActivitiesOrganizer) -> StatsAnalysisScreensSource.Request {
        var controls = StatsControls()
        controls.typeKey = typeKey
        return StatsAnalysisScreensSource.Request(kind: kind, controls: controls, config: controls.config(from: nil),
                                                  organizer: organizer, now: organizer.lastActivity()!.date, calendar: calendar)
    }

    /// With the card's options, a screen reads the card's numbers.
    func testScreensWithTheCardOptionsReadTheCards() throws {
        let organizer = try organizer()
        for typeKey in [GC_TYPE_RUNNING, GC_TYPE_CYCLING] {
            let request = screenRequest(.cumulative, typeKey: typeKey, organizer: organizer)
            let cardRequest = StatsAnalysesSource.Request(controls: request.controls, config: request.config,
                                                          organizer: organizer, now: request.now, calendar: calendar,
                                                          cumulative: .distance, bestRollingKey: nil, readDerived: false)
            let card = try XCTUnwrap(StatsAnalysesSource.cumulative(cardRequest, typeKey: typeKey))
            let screen = try XCTUnwrap(StatsAnalysisScreensSource.cumulative(request, typeKey: typeKey))
            XCTAssertEqual(screen.component, card.component)
            XCTAssertEqual(screen.lines.map(\.start), card.lines.map(\.start))
            XCTAssertEqual(screen.lines.map(\.y), card.lines.map(\.y))

            let cardPerformance = try XCTUnwrap(StatsAnalysesSource.performance(cardRequest, typeKey: typeKey))
            let screenPerformance = StatsAnalysisScreensSource.performance(screenRequest(.performance, typeKey: typeKey,
                                                                                         organizer: organizer),
                                                                           typeKey: typeKey)
            let performance = try XCTUnwrap(screenPerformance.performance)
            XCTAssertEqual(performance.fitness.y, cardPerformance.fitness.y)
            XCTAssertEqual(performance.fatigue.y, cardPerformance.fatigue.y)
            XCTAssertEqual(performance.fitness.x, cardPerformance.fitness.x)
        }
    }

    /// Per month, the months of a year end, added up, where the year ends: the same
    /// activities accumulated two ways (an independent check of the calendar unit).
    func testCumulativeMonthsAddUpToTheYear() throws {
        let organizer = try organizer()
        var request = screenRequest(.cumulative, typeKey: GC_TYPE_RUNNING, organizer: organizer)
        request.cumulative.unit = .year
        let years = try XCTUnwrap(StatsAnalysisScreensSource.cumulative(request, typeKey: GC_TYPE_RUNNING))
        request.cumulative.unit = .month
        let months = try XCTUnwrap(StatsAnalysisScreensSource.cumulative(request, typeKey: GC_TYPE_RUNNING))
        XCTAssertEqual(years.component, .year)
        XCTAssertEqual(months.component, .month)
        let year = try XCTUnwrap(years.lines.first { line in
            line.start.map { calendar.component(.year, from: $0) } == 2012 })
        let total = months.lines
            .filter { line in line.start.map { calendar.component(.year, from: $0) } == 2012 }
            .compactMap { $0.y.last }
            .reduce(0, +)
        XCTAssertEqual(total, try XCTUnwrap(year.y.last), accuracy: 1e-6)
        XCTAssertEqual(year.y.last ?? 0, 1_394.7830, accuracy: 1e-3, "the golden 2012 running distance")
        XCTAssertGreaterThan(months.lines.count, years.lines.count)
    }

    func testPerformanceOptions() throws {
        let organizer = try organizer()
        var request = screenRequest(.performance, typeKey: GC_TYPE_RUNNING, organizer: organizer)
        let card = try XCTUnwrap(StatsAnalysisScreensSource.performance(request, typeKey: GC_TYPE_RUNNING).performance)
        XCTAssertEqual(StatsAnalysisScreensSource.performance(request, typeKey: GC_TYPE_RUNNING).description,
                       "Performance Distance x Avg HR")

        request.performance.scaling = nil
        let distance = StatsAnalysisScreensSource.performance(request, typeKey: GC_TYPE_RUNNING)
        XCTAssertEqual(distance.description, "Performance Distance")
        XCTAssertNotEqual(distance.performance?.fitness.y, card.fitness.y)

        request.performance.scaling = .heartRate
        request.performance.lookback = .none
        let all = try XCTUnwrap(StatsAnalysisScreensSource.performance(request, typeKey: GC_TYPE_RUNNING).performance)
        XCTAssertGreaterThan(all.fitness.x.count, card.fitness.x.count, "all the history is longer than six months")
        // The averages start at the first activity whatever is shown: every day has the same
        // values, and the same scale, with every lookback.
        for lookback in StatsPerformanceScreenConfig.lookbacks {
            request.performance.lookback = lookback
            let one = try XCTUnwrap(StatsAnalysisScreensSource.performance(request, typeKey: GC_TYPE_RUNNING).performance)
            let count = one.fitness.x.count
            XCTAssertGreaterThan(count, 80)
            XCTAssertEqual(one.fitness.x, Array(all.fitness.x.suffix(count)), "\(lookback)")
            XCTAssertEqual(one.fitness.y, Array(all.fitness.y.suffix(count)), "\(lookback)")
            XCTAssertEqual(one.fatigue.y, Array(all.fatigue.y.suffix(count)), "\(lookback)")
            XCTAssertEqual(one.highestFatigue, all.highestFatigue, "\(lookback)")
        }
    }

    // MARK: - Performance daily loads (calendar days)

    /// Daily sums by calendar day of the stats calendar: two activities of a day add up,
    /// 23:30 and 00:30 are two days, a day without activity is a no-value point (a load of
    /// 0), and the points are a day apart across a daylight saving change.
    func testPerformanceDailySumsAreCalendarDays() throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/London"))
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            // March 2026: clocks go forward on Sunday the 29th.
            london.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
        }
        let serie = try XCTUnwrap(GCStatsDataSerie())
        for (date, value) in [(at(27, 8), 5.0), (at(27, 23, 30), 10.0), (at(28, 0, 30), 7.0), (at(30, 18), 3.0)] {
            serie.addDataPoint(with: date, andValue: value)
        }
        let sums = try XCTUnwrap(GCHistoryPerformanceAnalysis.dailySums(of: serie, calendar: london))
        XCTAssertEqual(Int(sums.count()), 4, "27, 28, 29 (no activity) and 30 March")
        let points = (0..<Int(sums.count())).compactMap { sums[UInt($0)] }
        XCTAssertEqual(points.map(\.y_data), [15, 7, 0, 3])
        XCTAssertEqual(points.map(\.hasValue), [true, true, false, true], "the rest day is no value, worth 0")
        // Every point at the start of its own calendar day, also after the clock change
        // (the 29th lasts 23 h).
        XCTAssertEqual(points.map { $0.date() }, [27, 28, 29, 30].map { london.startOfDay(for: at($0, 12)) })
        let gaps = zip(points.dropFirst(), points).map { $0.x_data - $1.x_data }
        XCTAssertEqual(gaps, [86_400, 86_400, 82_800])
        XCTAssertNil(GCHistoryPerformanceAnalysis.dailySums(of: try XCTUnwrap(GCStatsDataSerie()), calendar: london))
    }

    /// A week's moving average holds the day and the 7 before it across the October clock
    /// change (a 25 h day): a load on the 20th still counts on the 27th, not on the 28th.
    func testPerformanceMovingAverageAcrossDaylightSaving() throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/London"))
        func at(_ day: Int) -> Date {
            // October 2026: clocks go back on Sunday the 25th.
            london.date(from: DateComponents(year: 2026, month: 10, day: day, hour: 9))!
        }
        let serie = try XCTUnwrap(GCStatsDataSerie())
        serie.addDataPoint(with: at(13), andValue: 1)
        serie.addDataPoint(with: at(20), andValue: 8)
        serie.addDataPoint(with: at(30), andValue: 1)
        let sums = try XCTUnwrap(GCHistoryPerformanceAnalysis.dailySums(of: serie, calendar: london))
        let average = try XCTUnwrap(GCHistoryPerformanceAnalysis.dailyMovingAverage(of: sums, days: 7))
        func value(_ day: Int) -> Double? {
            let x = london.startOfDay(for: at(day)).timeIntervalSinceReferenceDate
            return (0..<Int(average.count())).compactMap { average[UInt($0)] }.first { $0.x_data == x }?.y_data
        }
        XCTAssertEqual(try XCTUnwrap(value(27)), 1, accuracy: 1e-9, "8 over the 8 days 20 to 27")
        XCTAssertEqual(try XCTUnwrap(value(28)), 0, accuracy: 1e-9, "the 20th is out of the window")
        XCTAssertEqual(try XCTUnwrap(value(21)), 8.0 / 8, accuracy: 1e-9, "14 to 21, before the change")
    }
}
