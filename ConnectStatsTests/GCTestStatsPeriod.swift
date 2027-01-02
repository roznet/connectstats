//  MIT License
//
//  Created on 02/01/2027 for ConnectStats
//
//  Copyright (c) 2027 Brice Rosenzweig
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

import XCTest
@testable import ConnectStats
import RZUtils

/// The numbers of the stats (issue #238, part 2): a week, a month or a year read again from its
/// `StatsPeriod` is the one that was on screen, with the activities it was made of.
@MainActor
final class GCTestStatsPeriod: XCTestCase {

    private var helper: GCTestsHelper?
    private var organizer: GCActivitiesOrganizer!
    private var db: FMDatabase!
    /// Read each time: `setUp` changes it.
    private var calendar: Calendar { GCAppGlobal.calculationCalendar() }

    override func setUp() async throws {
        try await super.setUp()
        let helper = GCTestsHelper()
        helper.setUp()
        self.helper = helper
        RZFileOrganizer.removeEditableFile("test_stats_period.db")
        db = FMDatabase(path: RZFileOrganizer.writeableFilePath("test_stats_period.db"))
        db.open()
        GCActivitiesOrganizer.ensureDbStructure(db)
        organizer = GCActivitiesOrganizer(testModeWithDb: db)
    }

    override func tearDown() async throws {
        organizer = nil
        db.close()
        db = nil
        helper?.tearDown()
        helper = nil
        try await super.tearDown()
    }

    // MARK: - Invented activities

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 10))!
    }

    @discardableResult
    private func add(_ id: String, _ date: Date, type: GCActivityType = GCActivityType.running(), km: Double = 10, hr: Double? = 150,
                     mps: Double = 3) -> GCActivity {
        let act = GCActivity()
        act.activityId = id
        act.activityName = id
        act.location = ""
        act.date = date
        act.changeActivityType(type)
        var values: [GCField: GCActivitySummaryValue] = [:]
        func set(_ flag: gcFieldFlag, _ unit: GCUnit, _ value: Double) {
            let field = GCField(for: flag, andActivityType: act.activityType)!
            values[field] = GCActivitySummaryValue(for: field, value: GCNumberWithUnit(unit: unit, andValue: value))
        }
        set(.sumDistance, GCUnit.meter(), km * 1000)
        set(.sumDuration, GCUnit.second(), km * 1000 / mps)
        set(.weightedMeanSpeed, GCUnit.mps(), mps)
        if let hr { set(.weightedMeanHeartRate, GCUnit.bpm(), hr) }
        act.updateSummaryData(values)
        organizer.registerTemporaryActivity(act, forActivityId: id)
        return act
    }

    private func slicing(_ period: StatsControls.Period = .month, type: String = GC_TYPE_RUNNING, primary: Bool = true,
                         _ periodType: StatsControls.PeriodType = .calendar, reference: Date? = nil, cutOff: Date? = nil) -> StatsPeriod.Slicing {
        var controls = StatsControls()
        controls.typeKey = type
        controls.matchPrimaryType = primary
        controls.period = period
        controls.periodType = periodType
        return StatsPeriod.Slicing(controls: controls, referenceDate: reference, cutOff: cutOff)
    }

    private func month(_ year: Int, _ month: Int) -> StatsPeriod {
        slicing().starting(calendar.date(from: DateComponents(year: year, month: month, day: 1))!)
    }

    private func card(_ period: StatsPeriod, _ metric: StatsMetric) throws -> (input: NumberCardInput, history: NumberHistoryInput) {
        let ref = try XCTUnwrap(period.number(metric))
        let input = try XCTUnwrap(NumberCardSource.input(ref, organizer: organizer, health: nil))
        let request = try XCTUnwrap(NumberCardSource.HistoryRequest(ref, unit: input.value.unit, organizer: organizer, health: nil))
        return (input, NumberCardSource.history(request))
    }

    private func builder(_ locale: String = "en_GB") -> NumberCardBuilder {
        NumberCardBuilder(system: .metric, locale: Locale(identifier: locale), calendar: calendar)
    }

    // MARK: - The card of a period

    func testTheMonthsUpToThisOne() throws {
        for month in 1...12 { add("m\(month)", date(2025, month, 5), km: Double(month)) }
        add("later", date(2026, 3, 5))
        let (input, history) = try card(month(2025, 11), .distance)
        XCTAssertEqual(input.value.convert(to: GCUnit(forKey: "kilometer")!).value, 11, accuracy: 1e-9)
        XCTAssertEqual(history.points.count, 11, "from the first activity, and none after the month")
        XCTAssertEqual(history.points.filter(\.isCurrent).map(\.date), [month(2025, 11).start])
        XCTAssertEqual(try card(month(2026, 3), .distance).history.points.count, 12)
        let model = try XCTUnwrap(builder().model(input, history: history, now: date(2026, 3, 6)))
        XCTAssertEqual(model.place, "Nov 2025")
        XCTAssertEqual(model.history?.title, "Running: 11 months up to this one")
        XCTAssertEqual(model.history?.firstDate, "Jan 2025")
        XCTAssertEqual(model.ways, [.activities, .overTime])
        XCTAssertEqual(builder().model(input, history: nil, now: date(2025, 11, 20))?.place, "This month", "it isn't over")
    }

    /// Nothing done is a real 0 km, but no heart rate. A month with runs and no heart rate is a gap too.
    func testAnEmptyMonthIsZeroForATotalAndAGapForAnAverage() throws {
        add("jan", date(2025, 1, 5), hr: 140)
        add("mar", date(2025, 3, 5), hr: nil)
        add("apr", date(2025, 4, 5), hr: 150)
        let distance = try card(month(2025, 4), .distance).history
        XCTAssertEqual(distance.points.map { $0.value?.value == 0 }, [false, true, false, false])
        XCTAssertNil(distance.points[1].period, "nothing to open there")
        XCTAssertEqual(distance.points[2].period, month(2025, 3))
        let hr = try card(month(2025, 4), .heartRate).history
        XCTAssertEqual(hr.points.map { $0.value?.value }, [140, nil, nil, 150])
        XCTAssertNil(NumberCardSource.input(try XCTUnwrap(month(2025, 3).number(.heartRate)), organizer: organizer, health: nil), "no value, no card")
        XCTAssertNil(NumberCardSource.input(try XCTUnwrap(month(2025, 2).number(.distance)), organizer: organizer, health: nil))
    }

    /// The pace of a month is its distance over its time, never the mean of the paces.
    func testThePaceOfAMonth() throws {
        add("fast", date(2025, 1, 5), km: 5, mps: 1000 / 240.0)   // 4:00, 20 min
        add("slow", date(2025, 1, 9), km: 15, mps: 1000 / 360.0)  // 6:00, 90 min
        add("feb", date(2025, 2, 9))
        let input = try card(month(2025, 1), .speed).input
        XCTAssertEqual(builder().model(input, history: nil)?.value.text, "05:30 min/km")
        XCTAssertEqual(input.related.map(\.label), ["Fastest activity", "Slowest activity"])
        XCTAssertEqual(builder().model(input, history: nil)?.related.map(\.value.text), ["04:00 min/km", "06:00 min/km"])
        XCTAssertTrue(input.related.allSatisfy { $0.ref == nil })
    }

    func testTheScreenOfThePeriodDoesNotOfferItAgain() throws {
        add("a", date(2025, 1, 5))
        let ref = try XCTUnwrap(month(2025, 1).number(.distance))
        let other = NumberCardStore(organizer: organizer, health: nil)
        other.open(ref)
        XCTAssertEqual(other.model?.ways, [.activities])
        let listed = NumberCardStore(organizer: organizer, health: nil, listedPeriod: month(2025, 1))
        listed.open(ref)
        XCTAssertEqual(listed.model?.ways, [])
    }

    // MARK: - Its activities

    func testTheActivitiesThatCount() throws {
        let trail = try XCTUnwrap(GCActivityType(forKey: "trail_running"))
        add("before", date(2025, 1, 31))
        add("run", date(2025, 2, 1))
        add("trail", date(2025, 2, 10), type: trail)
        add("ride", date(2025, 2, 11), type: GCActivityType.cycling())
        add("ignored", date(2025, 2, 12)).skipAlways = true
        add("last", date(2025, 2, 28))
        add("after", date(2025, 3, 1))
        let start = month(2025, 2).start
        func ids(_ slicing: StatsPeriod.Slicing) -> [String] {
            StatsSource.activities(of: slicing.starting(start), in: organizer.activities, calendar: calendar).map { $0.activityId }.sorted()
        }
        XCTAssertEqual(ids(slicing()), ["last", "run", "trail"])
        XCTAssertEqual(ids(slicing(type: "trail_running", primary: false)), ["trail"])
        XCTAssertEqual(ids(slicing(type: GC_TYPE_ALL)), ["last", "ride", "run", "trail"])
        XCTAssertEqual(ids(slicing(.month, .toDate, cutOff: date(2025, 5, 10))), ["run", "trail"], "up to the 10th at the same time")
    }

    func testThePeriodsScreen() throws {
        add("easy", date(2025, 2, 3), km: 8, hr: 130)
        add("no strap", date(2025, 2, 5), km: 12, hr: nil)
        let period = month(2025, 2)
        func model(_ key: String?) -> StatsPeriodModel {
            StatsPeriodBuilder(system: .metric, locale: Locale(identifier: "en_GB"), calendar: calendar)
                .model(StatsSource.period(period, fieldKey: key, activities: organizer.activities, calendar: calendar))
        }
        let usual = model(nil)
        XCTAssertEqual(usual.title, "Feb 2025")
        XCTAssertEqual(usual.subtitle, "Running · 2 activities")
        XCTAssertEqual(usual.values.first?.value, "20.0 km")
        XCTAssertEqual(usual.rows.map(\.title), ["no strap", "easy"], "newest first")
        XCTAssertEqual(usual.rows.map(\.value), ["12.00 km", "8.00 km"])
        add("no distance", date(2025, 2, 6), km: 0)
        XCTAssertEqual(model("SumDistance").rows.first?.value, "—", "as a strength session")
        organizer.activities.first { $0.activityId == "no distance" }?.skipAlways = true
        XCTAssertEqual(model("WeightedMeanHeartRate").rows.map(\.value), ["—", "130 bpm"], "missing, not 0")
    }

    // MARK: - The same numbers as the screens

    /// On the showcase fixture, every period of several sports, weeks to years, calendar, rolling and to
    /// date: the period read again has the values of its row, its activities are as many as the row says,
    /// and its card's history is made of the other rows.
    func testEveryPeriodReadsAsItsRow() throws {
        try GCTestShowcaseFixture.skipWithoutSourceTree()
        let folder = URL(fileURLWithPath: RZFileOrganizer.writeableFilePath("stats_period_fixture"))
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try UITestFixture.install(from: GCTestShowcaseFixture.fixture, into: folder, now: Date(), calendar: Calendar.current)
        let db = try XCTUnwrap(FMDatabase(path: folder.appendingPathComponent("activities.db").path))
        XCTAssertTrue(db.open())
        defer { db.close() }
        organizer = GCActivitiesOrganizer(testModeWithDb: db)
        let activities: [GCActivity] = organizer.activities
        let newest: Date = try XCTUnwrap(activities.first).date
        var periods = 0
        var numbers = 0
        var slowestInput = 0.0
        var slowestHistory = 0.0
        for type in [GC_TYPE_RUNNING, GC_TYPE_CYCLING, GC_TYPE_SWIMMING, GC_TYPE_ALL] {
            for period in [StatsControls.Period.week, .month, .year] {
                for kind in StatsControls.PeriodType.allCases {
                    let slicing = self.slicing(period, type: type, kind, reference: newest.addingTimeInterval(60), cutOff: newest)
                    let request = StatsSource.Request(controls: slicing.controls, activities: activities, now: newest, calendar: calendar,
                                                      referenceDate: slicing.referenceDate, cutOff: slicing.cutOff)
                    // The first rolling period can have a day more, when months of different lengths follow each other
                    let rows = StatsSource.buckets(request, period: period).dropLast(kind == .rolling ? 1 : 0)
                    let byStart = Dictionary(uniqueKeysWithValues: rows.map { ($0.start, $0) })
                    for (index, row) in rows.enumerated() {
                        let one = slicing.starting(row.start)
                        let name = "\(type) \(period) \(kind) \(row.start)"
                        XCTAssertEqual(StatsSource.activities(of: one, in: activities, calendar: calendar).count, row.count, name)
                        periods += 1
                        let again = StatsSource.bucket(of: one, in: activities, calendar: calendar)
                        for metric in StatsMetric.allCases {
                            XCTAssertEqual(again?.main(metric)?.value, row.main(metric)?.value, "\(name) \(metric)")
                        }
                        // The histories of a few: each reads every period
                        guard index < 2, row.count > 0 else { continue }
                        for metric in [StatsMetric.distance, .speed, .heartRate] {
                            guard let ref = one.number(metric) else { continue }
                            let started = Date()
                            guard let input = NumberCardSource.input(ref, organizer: organizer, health: nil) else { continue }
                            slowestInput = max(slowestInput, Date().timeIntervalSince(started))
                            let request = try XCTUnwrap(NumberCardSource.HistoryRequest(ref, unit: input.value.unit, organizer: organizer, health: nil))
                            let middle = Date()
                            let history = NumberCardSource.history(request)
                            slowestHistory = max(slowestHistory, Date().timeIntervalSince(middle))
                            XCTAssertEqual(history.points.last?.date, row.start, name)
                            XCTAssertEqual(history.points.last?.value?.value, input.value.value, name)
                            for point in history.points where point.period != nil {
                                guard let other = byStart[point.date] else { continue }
                                let expected = other.main(metric).flatMap { $0.value > 0 || metric.isTotal ? $0.convert(to: input.value.unit).value : nil }
                                XCTAssertEqual(point.value?.value, expected, "\(name) \(metric) \(point.date)")
                                numbers += 1
                            }
                        }
                    }
                }
            }
        }
        print("periods: \(periods) read again, \(numbers) points, slowest number \(slowestInput * 1000) ms, history \(slowestHistory * 1000) ms")
        XCTAssertGreaterThan(periods, 1_000)
        XCTAssertGreaterThan(numbers, 200)
    }

    // MARK: - The dashboard

    func testTilesBarsAndTrendLeadToTheirPeriod() async throws {
        let now = Date()
        for (index, back) in [0, 1, 1, 3].enumerated() {
            let day = try XCTUnwrap(calendar.date(byAdding: .month, value: -back, to: now))
            // Two at the same time would be duplicates
            add("run\(index)", day.addingTimeInterval(-60 - 7_200 * Double(index)))
        }
        var controls = StatsControls()
        controls.typeKey = GC_TYPE_RUNNING
        controls.period = .month
        let store = StatsStore(organizer: organizer, config: controls.config(from: nil))
        store.rebuild()
        await settle()
        let model = try XCTUnwrap(store.dashboard)
        XCTAssertEqual(model.columns.count, 3, "no button over an empty month")
        for column in model.columns {
            let period = try XCTUnwrap(store.period(starting: column.start))
            XCTAssertFalse(StatsSource.activities(of: period, in: organizer.activities, calendar: calendar).isEmpty)
        }
        let tile = try XCTUnwrap(model.tiles.first)
        let number = try XCTUnwrap(store.tileNumber(tile))
        let input = try XCTUnwrap(NumberCardSource.input(number, organizer: organizer, health: nil))
        XCTAssertEqual(MetricFormatter.current().format(input.value)?.text, tile.value.text, "the card has the tile's number")
        let trend = try XCTUnwrap(store.trendStats())
        XCTAssertEqual(trend.field.fieldFlag, .sumDistance)
        XCTAssertEqual(trend.controls.graph, .cumulative)
        XCTAssertEqual(trend.controls.period, .month)
    }

    // MARK: - A field over time

    /// Each dot of the scatter is its own activity, and a rolling period can be opened.
    func testTheDotsAndThePeriodsOfAField() async throws {
        for day in 1...20 { add("run\(day)", date(2025, 1, day), km: Double(day), hr: 120 + Double(day)) }
        let field = try XCTUnwrap(GCField(for: .weightedMeanHeartRate, andActivityType: GC_TYPE_RUNNING))
        var controls = slicing(.month, .rolling).controls
        controls.lookback = .all
        let store = OneFieldStore(field: field, controls: controls, organizer: organizer)
        store.start()
        for _ in 0..<3 { await settle() }
        store.update { $0.xFieldKey = "SumDistance" }
        await settle()
        let model = try XCTUnwrap(store.model)
        let points = try XCTUnwrap(model.scatter?.points)
        XCTAssertEqual(points.map(\.id), (1...20).map { "run\($0)" }, "oldest first")
        for (index, point) in points.enumerated() {
            XCTAssertEqual(point.y, 121 + Double(index), accuracy: 1e-6)
            XCTAssertEqual(point.x, Double(index + 1), accuracy: 1e-6)
        }
        var found = 0
        for row in model.periods {
            let period = try XCTUnwrap(store.period(row))
            XCTAssertFalse(period.slicing.useFilter)
            found += StatsSource.activities(of: period, in: organizer.activities, calendar: calendar).count
        }
        XCTAssertEqual(found, 20, "every activity is in one of the periods")
    }

    private func settle() async {
        await withCheckedContinuation { done in
            GCAppGlobal.worker().async { Task { @MainActor in done.resume() } }
        }
        await Task.yield()
    }
}
