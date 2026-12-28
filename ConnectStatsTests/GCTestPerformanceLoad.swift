//  MIT License
//
//  Created on 28/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import XCTest
import RZUtils
@testable import ConnectStats

/// Fitness and Fatigue (issue #209): exponential averages of the daily load from the first
/// activity to today. Expected values are worked out by hand; every activity is invented.
final class GCTestPerformanceLoad: XCTestCase {

    let en = Locale(identifier: "en_GB")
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

    let london: Calendar = {
        var rv = Calendar(identifier: .gregorian)
        rv.timeZone = TimeZone(identifier: "Europe/London")!
        return rv
    }()

    func at(_ month: Int, _ day: Int, _ hour: Int = 9, _ minute: Int = 0, year: Int = 2026) -> Date {
        london.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    // MARK: - The averages

    func testExponentialAverageByHand() {
        // +7/7, then a rest day: 1 x 6/7, then + (14 - 6/7) / 7
        let fatigue = PerformanceLoad.exponentialAverage([7, 0, 14], days: 7)
        XCTAssertEqual(fatigue[0], 1, accuracy: 1e-12)
        XCTAssertEqual(fatigue[1], 6.0 / 7, accuracy: 1e-12)
        XCTAssertEqual(fatigue[2], 134.0 / 49, accuracy: 1e-12)
        let fitness = PerformanceLoad.exponentialAverage([42, 0], days: 42)
        XCTAssertEqual(fitness[0], 1, accuracy: 1e-12)
        XCTAssertEqual(fitness[1], 41.0 / 42, accuracy: 1e-12)
        // The same load every day: the average gets there
        XCTAssertEqual(PerformanceLoad.exponentialAverage(Array(repeating: 10, count: 1_000), days: 42).last!, 10, accuracy: 1e-6)
    }

    func testDaysAreCalendarDaysAcrossDaylightSaving() throws {
        // March 2026: clocks go forward on Sunday the 29th
        let load = try XCTUnwrap(PerformanceLoad(activities: [(at(3, 30, 18), 3), (at(3, 27, 8), 5), (at(3, 27, 23, 30), 10),
                                                              (at(3, 28, 0, 30), 7)],
                                                 now: at(3, 31), calendar: london))
        XCTAssertEqual(load.loads, [15, 7, 0, 3, 0], "two activities of a day add up, the 29th and today are rest")
        XCTAssertEqual(load.days, [at(3, 27, 0), at(3, 28, 0), at(3, 29, 0), at(3, 30, 0), at(3, 31, 0)])
        // October: clocks go back on Sunday the 25th
        let autumn = try XCTUnwrap(PerformanceLoad(activities: [(at(10, 24, 23, 30), 1), (at(10, 26, 0, 10), 2)],
                                                   now: at(10, 27), calendar: london))
        XCTAssertEqual(autumn.loads, [1, 0, 2, 0])
    }

    func testSingleActivityAndNone() throws {
        let load = try XCTUnwrap(PerformanceLoad(activities: [(at(6, 1), 42)], now: at(6, 3, 7), calendar: london))
        XCTAssertEqual(load.loads, [42, 0, 0])
        let input = load.input(longTerm: 42, shortTerm: 7, from: nil, calendar: london)
        XCTAssertEqual(input.fitness.y[2], 41.0 * 41 / 42 / 42, accuracy: 1e-12)
        XCTAssertEqual(input.fatigue.y[2], 216.0 / 49, accuracy: 1e-12)
        XCTAssertEqual(input.highestFatigue, 6, accuracy: 1e-12)
        XCTAssertNil(PerformanceLoad(activities: [], now: at(6, 3), calendar: london))
        XCTAssertNil(PerformanceLoad(activities: [(at(6, 5), 42)], now: at(6, 3), calendar: london), "only after today")
        // The first activity today is one day: a line needs two
        let today = try XCTUnwrap(PerformanceLoad(activities: [(at(6, 3, 6), 42)], now: at(6, 3, 7), calendar: london))
        XCTAssertNil(StatsAnalysesBuilder(locale: en, calendar: london)
            .performanceSpec(today.input(longTerm: 42, shortTerm: 7, from: nil, calendar: london)))
    }

    /// The lines run to today: after the last activity both go down, Fatigue faster.
    func testBreakAfterTheLastActivity() throws {
        let activities = (0..<100).map { (date: london.date(byAdding: .day, value: $0, to: at(1, 1))!, load: 10.0) }
        let last = activities.last!.date
        let now = london.date(byAdding: .day, value: 21, to: last)!
        let input = try XCTUnwrap(PerformanceLoad(activities: activities, now: now, calendar: london))
            .input(longTerm: 42, shortTerm: 7, from: nil, calendar: london)
        XCTAssertEqual(input.fitness.x.last, london.startOfDay(for: now).timeIntervalSince1970)
        XCTAssertEqual(input.fitness.y.count, 121)
        XCTAssertEqual(input.fitness.y[120] / input.fitness.y[99], pow(41.0 / 42, 21), accuracy: 1e-9)
        XCTAssertEqual(input.fatigue.y[120] / input.fatigue.y[99], pow(6.0 / 7, 21), accuracy: 1e-9)
        XCTAssertLessThan(input.fatigue.y[120], input.fitness.y[120])
    }

    func testBuildingUpNote() throws {
        let builder = StatsAnalysesBuilder(locale: en, calendar: london)
        func note(_ now: Date, longTerm: Int = 42) throws -> String? {
            builder.buildingUpNote(try XCTUnwrap(PerformanceLoad(activities: [(at(6, 1), 5)], now: now, calendar: london))
                .input(longTerm: longTerm, shortTerm: 7, from: nil, calendar: london))
        }
        XCTAssertEqual(try note(at(6, 12)), "Fitness is still building up: 12 of 42 days of history.")
        XCTAssertNotNil(try note(at(7, 11)), "41 days")
        XCTAssertNil(try note(at(7, 12)), "42 days")
        XCTAssertNotNil(try note(at(7, 12), longTerm: 90))
    }

    // MARK: - From the activities

    func organizer(_ activities: [GCActivity], _ name: String = #function) -> GCActivitiesOrganizer {
        let file = "test_performance_load.db"
        RZFileOrganizer.removeEditableFile(file)
        let db = FMDatabase(path: RZFileOrganizer.writeableFilePath(file))
        db.open()
        GCActivitiesOrganizer.ensureDbStructure(db)
        let organizer = GCActivitiesOrganizer(testModeWithDb: db)
        organizer.activities = activities
        return organizer
    }

    func activity(_ id: String, _ date: Date, km: Double?, hr: Double?, type: GCActivityType = .running()) -> GCActivity {
        let act = GCActivity()
        act.activityId = id
        act.date = date
        act.changeActivityType(type)
        act.setSummaryField(.sumDuration, inStoreUnitValue: 3_600)
        if let km { act.setSummaryField(.sumDistance, inStoreUnitValue: km * 1_000) }
        if let hr { act.setSummaryField(.weightedMeanHeartRate, inStoreUnitValue: hr) }
        return act
    }

    func read(_ organizer: GCActivitiesOrganizer, now: Date, lookback: StatsLagPeriod = .none,
              type: String = GC_TYPE_RUNNING) throws -> PerformanceSource.Result {
        try XCTUnwrap(PerformanceSource.read(summable: XCTUnwrap(GCField(for: .sumDistance, andActivityType: type)),
                                             scaling: GCField(for: .weightedMeanHeartRate, andActivityType: type),
                                             lookback: lookback, organizer: organizer, now: now, calendar: london))
    }

    /// An activity without heart rate counts as rest and is said to; only a sport that never
    /// had any uses distance alone.
    func testActivitiesWithoutHeartRateOrDistance() throws {
        let now = at(6, 4, 20)
        let some = organizer([activity("4", at(6, 4), km: nil, hr: 120), activity("5", at(6, 4, 15), km: nil, hr: nil),
                              activity("3", at(6, 3), km: 10, hr: nil),
                              activity("b", at(6, 2), km: 50, hr: 100, type: .cycling()),
                              activity("1", at(6, 1), km: 10, hr: 140)])
        let mixed = try read(some, now: now)
        XCTAssertEqual(mixed.input.fatigue.y[0], 1_400.0 / 7, accuracy: 1e-6)
        XCTAssertEqual(mixed.input.fatigue.y[3], 1_400.0 / 7 * pow(6.0 / 7, 3), accuracy: 1e-6, "nothing added, no cycling")
        XCTAssertEqual(mixed.input.withoutLoad, 3, "no distance, no heart rate, neither")
        XCTAssertEqual(mixed.description, "Performance Distance x Avg HR")
        let screen = StatsAnalysisScreenBuilder(system: .metric, locale: en, calendar: london)
            .performance(StatsPerformanceScreenInput(performance: mixed.input, description: mixed.description))
        XCTAssertEqual(screen.notes, ["Fitness is still building up: 4 of 42 days of history.",
                                      "Activities missing a value for the load, counted as rest: 3."])

        let never = organizer([activity("3", at(6, 3), km: nil, hr: nil), activity("2", at(6, 2), km: 5, hr: nil), activity("1", at(6, 1), km: 7, hr: nil)])
        let distance = try read(never, now: now)
        XCTAssertEqual(distance.input.fatigue.y[0], 1, accuracy: 1e-9)
        XCTAssertEqual(distance.input.withoutLoad, 1, "no distance, with distance alone")
        XCTAssertEqual(distance.description, "Performance Distance")
    }

    /// The card, the screen and the one-field chart of distance are the same lines, and the
    /// highest Fatigue is that of the history, not of the days shown.
    func testTheThreeScreensAgree() throws {
        guard let db = GCTestsSamples.sampleActivityDatabase("test_activities_stats.db") else {
            throw XCTSkip("test_activities_stats.db not available")
        }
        let organizer = try XCTUnwrap(GCActivitiesOrganizer(testModeWithDb: db))
        let now = organizer.lastActivity()!.date
        for type in [GC_TYPE_RUNNING, GC_TYPE_CYCLING] {
            let field = try XCTUnwrap(GCField(for: .sumDistance, andActivityType: type))
            let one = try XCTUnwrap(PerformanceSource.read(field: field, organizer: organizer, now: now, calendar: london))
            let card = try read(organizer, now: now, lookback: .sixMonths, type: type)
            XCTAssertEqual(one.input.fitness.y, card.input.fitness.y)
            XCTAssertEqual(one.input.fatigue.y, card.input.fatigue.y)
            let all = try read(organizer, now: now, type: type)
            XCTAssertEqual(card.input.highestFatigue, all.input.fatigue.y.max())
            // What a percentile would give instead (the choice of the scale)
            let sorted = all.input.fatigue.y.sorted()
            for p in [0.9, 0.95, 0.99] {
                print("SCALE \(type) n=\(sorted.count) p\(p)=\(sorted[Int(p * Double(sorted.count - 1))] / sorted.last!)")
            }
        }
    }

    func testTimeOverALongHistory() throws {
        let organizer = organizer(GCTestModernUIPerformance.activities)
        let now = Date(timeIntervalSince1970: 1_796_040_000)
        let start = CFAbsoluteTimeGetCurrent()
        let result = try read(organizer, now: now, lookback: .sixMonths)
        let time = CFAbsoluteTimeGetCurrent() - start
        print("TIME performance load over 10k activities: \(time)")
        XCTAssertGreaterThan(result.input.historyDays, 3_600)
        XCTAssertLessThan(time, 2, "10k activities, 2.5k of the sport, ten years of days")
    }
}
