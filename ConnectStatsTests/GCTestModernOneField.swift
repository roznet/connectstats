//  MIT License
//
//  Created on 10/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import XCTest
import SwiftUI
@testable import ConnectStats
import RZUtils
import RZChartSpec
import RZColumns
import RZUnits

/// The modern one-field screen (#123 part 2): the legacy screen's numbers recorded as a
/// golden file before it was deleted (#197), the modern source checked
/// against it, and the builder on invented inputs (series, units incl. pace and imperial,
/// empty states, comparison).
final class GCTestModernOneField: XCTestCase {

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

    // MARK: - Golden: legacy screen vs modern source

    struct Case {
        let typeKey: String
        let flag: gcFieldFlag
        let period: StatsControls.Period
        let lookback: StatsControls.Lookback
        let graph: StatsControls.Graph
        let rolling: Bool

        var name: String {
            "\(typeKey) \(GCTestModernOneField.flagNames[flag] ?? "?") \(period.rawValue) \(lookback.rawValue) \(graph.rawValue)\(rolling ? " rolling" : "")"
        }
    }

    static let types = [GC_TYPE_RUNNING, GC_TYPE_CYCLING]
    static let flags: [gcFieldFlag] = [.sumDistance, .weightedMeanSpeed, .weightedMeanHeartRate]
    static let flagNames: [gcFieldFlag: String] = [.sumDistance: "distance", .weightedMeanSpeed: "speed",
                                                   .weightedMeanHeartRate: "heartrate"]

    static var historyCases: [Case] {
        var rv: [Case] = []
        for type in types {
            for flag in flags {
                for period in [StatsControls.Period.week, .month, .year] {
                    for lookback in StatsControls.lookbacks(for: period).filter({ $0 == .all || $0 == .sixMonths }) {
                        for graph in StatsControls.Graph.allCases {
                            rv.append(Case(typeKey: type, flag: flag, period: period, lookback: lookback,
                                           graph: graph, rolling: false))
                        }
                    }
                }
                for graph in StatsControls.Graph.allCases {
                    rv.append(Case(typeKey: type, flag: flag, period: .month, lookback: .all, graph: graph, rolling: true))
                }
            }
        }
        return rv
    }

    /// A rolling reference date that does not move with the day the test runs.
    lazy var rollingReference = date(2012, 7, 15)

    func legacyConfig(_ c: Case) -> (StatsControls, GCStatsMultiFieldConfig) {
        var controls = StatsControls()
        controls.typeKey = c.typeKey
        controls.view = .calendar
        controls.period = c.period
        controls.lookback = c.lookback
        controls.graph = c.graph
        controls.periodType = c.rolling ? .rolling : .calendar
        let config = controls.config(from: nil)
        if c.rolling {
            config.calendarConfig.referenceDate = rollingReference
        }
        return (controls, config)
    }

    func allFields(_ typeKey: String, organizer: GCActivitiesOrganizer) -> [GCField] {
        var controls = StatsControls()
        controls.typeKey = typeKey
        controls.view = .fields
        controls.period = .all
        let request = StatsSource.Request(controls: controls, activities: organizer.activities, now: Date(),
                                          calendar: calendar, referenceDate: nil, cutOff: nil)
        return StatsSource.fields(request).allFields
    }

    func request(_ c: Case, organizer: GCActivitiesOrganizer, second: OneFieldSecondGraph = .history) -> OneFieldSource.Request? {
        guard let field = GCField(for: c.flag, andActivityType: c.typeKey) else { return nil }
        let fields = allFields(c.typeKey, organizer: organizer)
        let x = GCModernOneFieldBridge.defaultXField(for: field, allFields: fields)
        let (controls, legacy) = legacyConfig(c)
        var config = OneFieldConfig(fields: controls, fieldKey: field.key, xFieldKey: x?.key)
        config.controls = controls
        config.secondGraph = second
        return OneFieldSource.Request(config: config, legacy: legacy, field: field, xField: x, allFields: fields,
                                      organizer: organizer, cutOff: nil, histogramBuckets: 24,
                                      now: organizer.lastActivity()!.date, calendar: GCAppGlobal.calculationCalendar())
    }

    func serie(_ x: [Double], _ y: [Double]) -> GCStatsDataSerie {
        let rv = GCStatsDataSerie()!
        for (a, b) in zip(x, y) {
            rv.addDataPointWith(x: a, andY: b)
        }
        return rv
    }

    /// The format of a golden line: count, first and last point, sum of the values.
    static func summary(_ serie: GCStatsDataSerie, dated: Bool) -> String {
        let iso = ISO8601DateFormatter()
        func text(_ x: Double) -> String {
            dated ? iso.string(from: Date(timeIntervalSinceReferenceDate: x)) : String(format: "%.4f", x)
        }
        var points: [(x: Double, y: Double)] = []
        for index in 0..<serie.count() {
            if let point = serie[index], point.hasValue, point.y_data.isFinite {
                points.append((point.x_data, point.y_data))
            }
        }
        guard let first = points.first, let last = points.last else { return "n=0" }
        return "n=\(points.count) first=\(text(first.x)),\(String(format: "%.4f", first.y))"
            + " last=\(text(last.x)),\(String(format: "%.4f", last.y))"
            + " sum=\(String(format: "%.4f", points.reduce(0) { $0 + $1.y }))"
    }

    /// The golden lines from the modern source, which the screen draws.
    func modernLines(_ organizer: GCActivitiesOrganizer) -> [String] {
        let offset = StatsAnalysesSource.referenceOffset
        let iso = ISO8601DateFormatter()
        var lines: [String] = []
        for c in GCTestModernOneField.historyCases {
            guard let request = request(c, organizer: organizer) else { continue }
            let history = GCModernOneFieldBridge.history(field: request.field, config: request.legacy, organizer: organizer)
            var summaries = Set<String>()
            if let input = OneFieldSource.historyGraph(request, history: history) {
                var lineSet = input.lines
                if c.graph == .cumulative {
                    // The lines the legacy graph draws: the newest six, and the best older
                    // one when it ends above them (else the legacy draws the newest twice).
                    let shown = Array(lineSet.prefix(OneFieldBuilder.cumulativeLines))
                    let shownBest = shown.compactMap { $0.y.last }.max() ?? -.infinity
                    let best = lineSet.dropFirst(shown.count).max { ($0.y.last ?? -.infinity) < ($1.y.last ?? -.infinity) }
                        .flatMap { ($0.y.last ?? -.infinity) > shownBest ? $0 : nil }
                    lineSet = shown + (best.map { [$0] } ?? [])
                }
                for line in lineSet {
                    let x = c.graph == .bars ? line.x.map { $0 - offset } : line.x
                    summaries.insert(Self.summary(serie(x, line.y), dated: c.graph == .bars))
                }
            }
            for one in summaries.sorted() {
                lines.append("history \(c.name): \(one)")
            }
            if c.graph == .bars && !c.rolling {
                if let x = request.xField, let scatter = OneFieldSource.scatter(request, history: history) {
                    lines.append("scatter \(c.name) \(x.key ?? "-"): \(Self.summary(serie(scatter.x, scatter.y), dated: false))")
                    if let regression = scatter.regression {
                        lines.append("scatter \(c.name) \(x.key ?? "-"): \(Self.summary(serie(regression.x, regression.y), dated: false))")
                    }
                    lines.append("scatter \(c.name) \(x.key ?? "-"): sumX=\(String(format: "%.4f", scatter.x.reduce(0, +))) \(scatter.xUnit.key) \(scatter.unit.key)")
                }
                if c.lookback == .all {
                    lines.append("periods-count \(c.name)")
                    for period in OneFieldSource.periods(request) {
                        var parts = [iso.string(from: period.start)]
                        for (stat, value) in period.values {
                            parts.append("\(stat.rawValue)=\(String(format: "%.4f", value.value)) \(value.unit.key)")
                        }
                        lines.append("period \(c.name): \(parts.joined(separator: " "))")
                    }
                }
            }
            if c.period == .week && c.lookback == .all && c.graph == .bars && !c.rolling {
                if let histogram = OneFieldSource.histogram(history, buckets: request.histogramBuckets) {
                    lines.append("histogram \(c.name): \(Self.summary(serie(histogram.x, histogram.y), dated: false))")
                }
            }
        }
        return lines
    }

    var goldenURL: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("golden", isDirectory: true)
            .appendingPathComponent("stats_one_field.txt")
    }

    /// The modern source gives the legacy screen's numbers, except performance: exponential
    /// averages there (issue #209, `GCTestPerformanceLoad`), simple ones in the classic UI.
    /// The file was recorded from the classic screen, deleted since (#197): it can't be recorded again.
    func testGoldenOneFieldModern() throws {
        guard let db = GCTestsSamples.sampleActivityDatabase("test_activities_stats.db") else {
            throw XCTSkip("test_activities_stats.db not available")
        }
        compare(modernLines(GCActivitiesOrganizer(testModeWithDb: db)), without: "performance ")
    }

    func compare(_ lines: [String], without prefix: String? = nil) {
        guard let golden = try? String(contentsOf: goldenURL, encoding: .utf8) else {
            XCTFail("no golden file")
            return
        }
        let expected = golden.split(separator: "\n").map(String.init)
            .filter { line in prefix.map { !line.hasPrefix($0) } ?? true }
        XCTAssertEqual(lines.count, expected.count)
        var failures = 0
        for (line, want) in zip(lines, expected) where line != want {
            failures += 1
            if failures <= 20 {
                XCTFail("got  \(line)\nwant \(want)")
            }
        }
        XCTAssertEqual(failures, 0)
    }

    // MARK: - Builder

    func line(_ points: [(Double, Double)], start: Date? = nil, secondary: Bool = false) -> StatsAnalysisLine {
        StatsAnalysisLine(x: points.map(\.0), y: points.map(\.1), start: start, label: nil, secondary: secondary)
    }

    func config(period: StatsControls.Period = .month, graph: StatsControls.Graph = .bars,
                second: OneFieldSecondGraph = .history) -> OneFieldConfig {
        var controls = StatsControls()
        controls.typeKey = GC_TYPE_RUNNING
        controls.period = period
        controls.graph = graph
        var rv = OneFieldConfig(fields: controls, fieldKey: "WeightedMeanSpeed", xFieldKey: "WeightedMeanHeartRate")
        rv.secondGraph = second
        return rv
    }

    func testConfigFromFieldsIsTheLegacyOneFieldConfig() {
        var controls = StatsControls()
        controls.view = .fields
        controls.period = .all
        controls.comparison = .none
        let config = OneFieldConfig(fields: controls, fieldKey: "SumDistance", xFieldKey: nil)
        XCTAssertEqual(config.controls.view, .calendar)
        XCTAssertEqual(config.controls.period, .year, "all time has no periods: years")
        XCTAssertEqual(config.controls.lookback, .all)
        XCTAssertEqual(config.controls.comparison, .percent, "as the legacy screen")
        XCTAssertEqual(config.secondGraph, .history)
        let legacy = config.controls.config(from: nil)
        XCTAssertEqual(legacy.viewChoice, .calendar)
        XCTAssertEqual(legacy.calendarConfig.calendarUnit, .year)
    }

    func testEmptyInputShowsTheLegacyEmptyText() {
        let input = OneFieldInput(fieldName: "Pace", typeName: "Running", count: 0)
        for second in OneFieldSecondGraph.allCases {
            let model = OneFieldBuilder(system: .metric, locale: en, calendar: calendar)
                .model(input, config: config(second: second), now: date(2026, 12, 10))
            XCTAssertNil(model.scatter)
            XCTAssertNil(model.second)
            XCTAssertEqual(model.empty, "Not enough points")
            XCTAssertTrue(model.periods.isEmpty)
            XCTAssertEqual(model.subtitle, "Running · 0 activities")
        }
    }

    /// A pace scatter: y reversed (faster higher), x never reversed, a pace of 0 is not a
    /// point, and the regression is the legacy one as given (not recomputed on speed).
    func testScatterOfPaceKeepsTheLegacyRegression() throws {
        let pace = try XCTUnwrap(GCUnit(forKey: "minperkm"))
        let bpm = try XCTUnwrap(GCUnit(forKey: "bpm"))
        let input = OneFieldScatterInput(xKey: "WeightedMeanHeartRate", xName: "Heart Rate", xUnit: bpm, unit: pace,
                                         x: [150, 140, 160, 155], y: [5.0, 5.5, 0, 4.8],
                                         regression: (x: [140, 150, 155], y: [5.6, 5.1, 4.85]))
        let chart = try XCTUnwrap(OneFieldBuilder(system: .metric, locale: en, calendar: calendar)
            .scatterChart(input, name: "Pace"))
        let points = try XCTUnwrap(chart.spec.series.first { $0.id == "points" })
        XCTAssertEqual(points.x.count, 3, "a pace of 0 is missing")
        XCTAssertEqual(points.x[0], 140, "sorted by x")
        XCTAssertEqual(points.mark, .point)
        let regression = try XCTUnwrap(chart.spec.series.first { $0.id == "regression" })
        XCTAssertEqual(regression.y[2] ?? 0, 4.85, accuracy: 1e-9, "the legacy line, as given")
        XCTAssertEqual(chart.spec.y.first?.reversed, true)
        XCTAssertEqual(chart.spec.y.first?.format, .duration(secondsPerUnit: 60))
        XCTAssertEqual(chart.spec.x.reversed, false)
        XCTAssertEqual(chart.legend.map(\.name), ["Pace", "Trend line"])
    }

    func testScatterInImperialUnits() throws {
        let pace = try XCTUnwrap(GCUnit(forKey: "minpermile"))
        let mile = try XCTUnwrap(GCUnit(forKey: "mile"))
        let input = OneFieldScatterInput(xKey: "SumDistance", xName: "Distance", xUnit: mile, unit: pace,
                                         x: [3.1, 6.2], y: [8.5, 9.0], regression: nil)
        let chart = try XCTUnwrap(OneFieldBuilder(system: .imperial, locale: en, calendar: calendar)
            .scatterChart(input, name: "Pace"))
        XCTAssertEqual(chart.spec.x.unitLabel, mile.abbr)
        XCTAssertEqual(chart.spec.y.first?.unitLabel, pace.abbr)
        XCTAssertEqual(chart.spec.series.count, 1, "no regression under two points")
    }

    /// Sums are bars from 0 in the middle of their period; an average is a line broken
    /// where a period has no activity.
    func testHistoryBarsAndAverages() throws {
        let km = GCUnit.kilometer()
        let jan = date(2026, 1, 1, hour: 0).timeIntervalSince1970
        let feb = date(2026, 2, 1, hour: 0).timeIntervalSince1970
        let apr = date(2026, 4, 1, hour: 0).timeIntervalSince1970
        let builder = OneFieldBuilder(system: .metric, locale: en, calendar: calendar)
        let sums = OneFieldHistoryInput(graph: .bars, period: .month, unit: km, canSum: true,
                                        lines: [line([(jan, 100), (feb, 120), (apr, 80)])])
        let bars = try XCTUnwrap(builder.barsChart(sums))
        XCTAssertEqual(bars.spec.series.first?.mark, .bar)
        XCTAssertEqual(bars.spec.y.first?.includesZero, true)
        XCTAssertEqual(bars.spec.series.first?.y.count, 3, "no invented 0 for March")

        let pace = try XCTUnwrap(GCUnit(forKey: "minperkm"))
        let averages = OneFieldHistoryInput(graph: .bars, period: .month, unit: pace, canSum: false,
                                            lines: [line([(jan, 5.1), (feb, 5.0), (apr, 4.9)])])
        let chart = try XCTUnwrap(builder.barsChart(averages))
        let main = try XCTUnwrap(chart.spec.series.first { $0.id == "main" })
        XCTAssertEqual(main.mark, .line)
        XCTAssertEqual(main.y.count, 4, "March is missing, not 0")
        XCTAssertNil(main.y[2])
        XCTAssertEqual(chart.spec.y.first?.reversed, true, "a faster pace is higher")
        XCTAssertEqual(chart.spec.y.first?.includesZero, false)
    }

    func testHistoryToDateDrawsTheFullPeriodsBehind() throws {
        let km = GCUnit.kilometer()
        let jan = date(2026, 1, 1, hour: 0).timeIntervalSince1970
        let input = OneFieldHistoryInput(graph: .bars, period: .month, unit: km, canSum: true,
                                         lines: [line([(jan, 60)]), line([(jan, 100)], secondary: true)])
        let chart = try XCTUnwrap(OneFieldBuilder(system: .metric, locale: en, calendar: calendar).barsChart(input))
        XCTAssertEqual(chart.spec.series.map(\.id), ["full", "main"], "the full period first, behind")
        XCTAssertEqual(chart.spec.series.first?.role, .background)
    }

    /// Weeks laid over the current one: the newest six, the best older one, legends with
    /// the week.
    func testCumulativeWeeks() throws {
        let km = GCUnit.kilometer()
        var lines: [StatsAnalysisLine] = []
        for i in 0..<8 {
            let start = calendar.date(byAdding: .weekOfYear, value: -i, to: date(2026, 11, 30, hour: 0))!
            let total = i == 7 ? 200.0 : 20.0 + Double(i)
            lines.append(line([(0.0, 5.0), (86_400.0 * 3, total)], start: start))
        }
        let input = OneFieldHistoryInput(graph: .cumulative, period: .week, unit: km, canSum: true, lines: lines)
        let chart = try XCTUnwrap(OneFieldBuilder(system: .metric, locale: en, calendar: calendar)
            .cumulativeChart(input, now: date(2026, 12, 2)))
        XCTAssertEqual(chart.spec.series.count, 7, "six weeks and the best older one")
        XCTAssertEqual(chart.legend.first?.name, "30 Nov 2026 (last)")
        XCTAssertEqual(chart.legend.last?.name, "12 Oct 2026 (best)")
        XCTAssertEqual(chart.spec.x.format, .date(unit: .day))
        let start = calendar.dateInterval(of: .weekOfYear, for: date(2026, 12, 2))!.start.timeIntervalSince1970
        XCTAssertEqual(chart.spec.series.last?.x[0], start, "every week starts on this week's start")
    }

    /// For a pace the best older period is the fastest (lowest), never the slowest.
    func testCumulativeBestOfAPaceIsTheFastest() throws {
        let pace = try XCTUnwrap(GCUnit(forKey: "minperkm"))
        var lines: [StatsAnalysisLine] = []
        for i in 0..<9 {
            let start = calendar.date(byAdding: .month, value: -i, to: date(2026, 12, 1, hour: 0))!
            // Shown months end at 5:00 to 5:05; older: one slow (7:00), one fast (4:30).
            let last: Double = i == 7 ? 7.0 : (i == 8 ? 4.5 : 5.0 + Double(i) / 100)
            lines.append(line([(0.0, 5.5), (86_400.0 * 10, last)], start: start))
        }
        let builder = OneFieldBuilder(system: .metric, locale: en, calendar: calendar)
        let input = OneFieldHistoryInput(graph: .cumulative, period: .month, unit: pace, canSum: false, lines: lines)
        let chart = try XCTUnwrap(builder.cumulativeChart(input, now: date(2026, 12, 10)))
        XCTAssertEqual(chart.legend.last?.name, "Apr 2026 (best)", "the fastest older month")
        let best = try XCTUnwrap(chart.spec.series.first { $0.id == "best" })
        XCTAssertEqual(best.y[best.y.count - 1] ?? 0, 4.5, accuracy: 1e-9)
        XCTAssertEqual(chart.spec.y.first?.reversed, true)

        // No older month faster than the shown ones: no best line, even with a slow one.
        lines[8] = line([(0.0, 5.5), (86_400.0 * 10, 6.0)], start: lines[8].start)
        let none = try XCTUnwrap(builder.cumulativeChart(
            OneFieldHistoryInput(graph: .cumulative, period: .month, unit: pace, canSum: false, lines: lines),
            now: date(2026, 12, 10)))
        XCTAssertNil(none.spec.series.first { $0.id == "best" })
        XCTAssertEqual(none.spec.series.count, 6)
    }

    func testHistogramBarsAreAsWideAsABucket() throws {
        let pace = try XCTUnwrap(GCUnit(forKey: "minperkm"))
        let input = OneFieldHistogramInput(unit: pace, x: [4.0, 4.5, 5.0, 5.5], y: [1, 3, 0, 2])
        let chart = try XCTUnwrap(OneFieldBuilder(system: .metric, locale: en, calendar: calendar)
            .histogramChart(input, name: "Pace"))
        XCTAssertEqual(chart.spec.series.first?.barWidth ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertEqual(chart.spec.series.first?.x[0] ?? 0, 4.25, accuracy: 1e-9, "centred on a bucket starting at 4")
        XCTAssertEqual(chart.spec.x.reversed, false, "slow to fast, left to right, as legacy")
        XCTAssertEqual(chart.spec.x.format, .duration(secondsPerUnit: 60))
        XCTAssertNil(OneFieldBuilder(system: .metric, locale: en, calendar: calendar)
            .histogramChart(OneFieldHistogramInput(unit: pace, x: [4, 5], y: [0, 0]), name: "Pace"))
    }

    /// Each statistic against the same one of the period before; a faster pace is better.
    func testPeriodRowsCompareWithThePeriodBefore() throws {
        let pace = try XCTUnwrap(GCUnit(forKey: "minperkm"))
        let count = GCUnit.dimensionless()
        let periods = [
            OneFieldPeriodInput(start: date(2026, 11, 1, hour: 0), values: [
                (.avg, GCNumberWithUnit(unit: pace, andValue: 5.0)), (.cnt, GCNumberWithUnit(unit: count, andValue: 4)),
            ]),
            OneFieldPeriodInput(start: date(2026, 10, 1, hour: 0), values: [
                (.avg, GCNumberWithUnit(unit: pace, andValue: 5.5)), (.cnt, GCNumberWithUnit(unit: count, andValue: 2)),
            ]),
        ]
        let rows = OneFieldBuilder(system: .metric, locale: en, calendar: calendar)
            .rows(periods, period: .month, comparison: .percent)
        XCTAssertEqual(rows.map(\.title), ["Nov 2026", "Oct 2026"])
        let avg = try XCTUnwrap(rows[0].values.first { $0.metric == "avg" })
        XCTAssertEqual(avg.caption, "Average")
        XCTAssertEqual(avg.comparisonIsBetter, true, "faster")
        XCTAssertEqual(avg.comparison, "-9%")
        XCTAssertEqual(rows[0].values.first { $0.metric == "cnt" }?.comparison, "+100%")
        XCTAssertNil(rows[1].values.first?.comparison, "nothing before the oldest")
    }

    func testPeriodRowsInImperialUnits() throws {
        let meter = GCUnit.meter()
        let periods = [OneFieldPeriodInput(start: date(2026, 11, 1, hour: 0),
                                           values: [(.sum, GCNumberWithUnit(unit: meter, andValue: 16_093.44))])]
        let rows = OneFieldBuilder(system: .imperial, locale: en, calendar: calendar)
            .rows(periods, period: .month, comparison: .percent)
        let text = try XCTUnwrap(rows.first?.values.first?.value)
        XCTAssertTrue(text.contains("10"), text)
        XCTAssertTrue(text.contains(GCUnit.mile().abbr), text)
    }

    @MainActor
    func testStalePublishIsDropped() throws {
        RZFileOrganizer.removeEditableFile("test_modern_one_field.db")
        let db = FMDatabase(path: RZFileOrganizer.writeableFilePath("test_modern_one_field.db"))
        db.open()
        defer { db.close() }
        GCActivitiesOrganizer.ensureDbStructure(db)
        let field = try XCTUnwrap(GCField(for: .sumDistance, andActivityType: GC_TYPE_RUNNING))
        let store = OneFieldStore(field: field, allFields: [field], controls: StatsControls(), base: nil,
                                  organizer: GCActivitiesOrganizer(testModeWithDb: db))
        store.rebuild()
        let stale = store.generation
        store.rebuild()
        let model = OneFieldModel(title: "stale", subtitle: "", scatterTitle: "", scatter: nil, secondTitle: "",
                                  second: nil, empty: "", periods: [], xChoices: [])
        store.publish(model, generation: stale)
        XCTAssertNotEqual(store.model?.title, "stale")
    }

    /// The model comes a moment after the choice that asked for it. History to distribution, a
    /// chart that took its scroll from the dates still shown, then got values, stopped the app (#252).
    @MainActor
    func testTheChartsFollowTheirDataNotTheChoice() throws {
        RZFileOrganizer.removeEditableFile("test_modern_onefield.db")
        let db = FMDatabase(path: RZFileOrganizer.writeableFilePath("test_modern_onefield.db"))
        db.open()
        defer { db.close() }
        GCActivitiesOrganizer.ensureDbStructure(db)
        let field = try XCTUnwrap(GCField(for: .sumDistance, andActivityType: GC_TYPE_RUNNING))
        let store = OneFieldStore(field: field, allFields: [field], controls: StatsControls(), base: nil,
                                  organizer: GCActivitiesOrganizer(testModeWithDb: db))

        func chart(from first: Double, step: Double) throws -> OneFieldChart {
            let x = (0..<10).map { Optional(first + Double($0) * step) }
            let unit = UnitKey(rawValue: "dimensionless")
            let axis = AxisSpec(label: "", unit: unit, unitLabel: "")
            let bars = SeriesSpec(id: "bars", name: "bars", mark: .bar, x: NumericColumn(spec: FieldSpec(key: "x", unit: unit), values: x),
                                  y: NumericColumn(spec: FieldSpec(key: "y", unit: unit), values: x.indices.map { Optional(Double($0 + 1)) }),
                                  barWidth: step)
            return OneFieldChart(spec: ChartSpec(title: "", x: axis, y: [axis], series: [bars]), legend: [], note: nil)
        }
        let history = try chart(from: date(2026, 1, 1).timeIntervalSince1970, step: 7 * 86_400)
        let distribution = try chart(from: 0, step: 5)
        func model(_ second: OneFieldChart) -> OneFieldModel {
            OneFieldModel(title: "", subtitle: "", scatterTitle: "", scatter: nil, secondTitle: "",
                          second: second, empty: "", periods: [], xChoices: [])
        }

        let host = UIHostingController(rootView: OneFieldScreen(store: store))
        let window = try UIWindow.forTest(size: CGSize(width: 390, height: 844))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        func draw() {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            CATransaction.flush()
        }
        store.publish(model(history), generation: store.generation)
        draw()
        for (graph, second) in [(OneFieldSecondGraph.histogram, distribution), (.history, history)] {
            store.update { $0.secondGraph = graph }
            draw()
            store.publish(model(second), generation: store.generation)
            draw()
        }
        XCTAssertEqual(store.config.secondGraph, .history, "still running")
    }
}
