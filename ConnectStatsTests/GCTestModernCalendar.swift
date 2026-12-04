//  MIT License
//
//  Created on 04/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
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

/// The modern calendar's day stats (issue #124): `CalendarSource` reads the legacy
/// aggregates around a day, `CalendarStatsBuilder` turns them into cards. Invented
/// activities, no database.
class GCTestModernCalendar: XCTestCase {

    var calendar: Calendar { GCAppGlobal.calculationCalendar() }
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

    func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func activity(_ id: String, _ type: GCActivityType, _ date: Date, duration: Double, distance: Double) -> GCActivity {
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
        set(.sumDistance, GCUnit.meter(), distance)
        set(.weightedMeanSpeed, GCUnit.mps(), distance / duration)
        act.updateSummaryData(values)
        return act
    }

    func km(_ bucket: StatsBucket?) -> Double? {
        bucket?.main(.distance)?.convert(to: GCUnit.kilometer()).value
    }

    // MARK: - Source

    func testPeriodBucketsAroundADay() throws {
        let running = GCActivityType.running()
        let day = date(2026, 11, 18)
        let week = try XCTUnwrap(calendar.dateInterval(of: .weekOfYear, for: day))
        let otherDayInWeek = calendar.isDate(week.start, inSameDayAs: day)
            ? calendar.date(byAdding: .day, value: 1, to: day)! : week.start.addingTimeInterval(12 * 3_600)
        let previousWeekDay = calendar.date(byAdding: .day, value: -7, to: day)!
        let previousMonthDay = date(2026, 10, 5)
        let activities = [
            activity("d1", running, day, duration: 3_000, distance: 10_000),
            activity("d2", running, day.addingTimeInterval(3_600), duration: 1_500, distance: 5_000),
            activity("w1", running, otherDayInWeek, duration: 1_800, distance: 6_000),
            activity("pw", running, previousWeekDay, duration: 2_400, distance: 8_000),
            activity("pm", running, previousMonthDay, duration: 6_000, distance: 20_000),
        ]
        let buckets = CalendarSource.periodBuckets(activities: activities, fieldTypeKey: GC_TYPE_RUNNING,
                                                   day: day, calendar: calendar)
        XCTAssertEqual(buckets.day?.count, 2)
        XCTAssertEqual(km(buckets.day) ?? 0, 15, accuracy: 0.001)
        XCTAssertEqual(buckets.week?.count, 3)
        XCTAssertEqual(km(buckets.week) ?? 0, 21, accuracy: 0.001)
        XCTAssertEqual(km(buckets.previousWeek) ?? 0, 8, accuracy: 0.001)
        // 18 Nov - 7 days is still November.
        XCTAssertEqual(buckets.month?.count, 4)
        XCTAssertEqual(km(buckets.previousMonth) ?? 0, 20, accuracy: 0.001)
        XCTAssertEqual(buckets.week?.start, week.start)
    }

    func testEmptyDayHasNoBucket() {
        let buckets = CalendarSource.periodBuckets(activities: [], fieldTypeKey: GC_TYPE_ALL,
                                                   day: date(2026, 11, 18), calendar: calendar)
        XCTAssertNil(buckets.day)
        XCTAssertNil(buckets.week)
        XCTAssertNil(buckets.month)
    }

    // MARK: - Builder

    func bucket(_ start: Date, count: Int, km distance: Double) -> StatsBucket {
        var bucket = StatsBucket(start: start, count: count)
        var values = StatsMetricValues()
        values.main = GCNumberWithUnit(unit: GCUnit.kilometer(), andValue: distance)
        values.count = count
        bucket.values[.distance] = values
        var duration = StatsMetricValues()
        duration.main = GCNumberWithUnit(unit: GCUnit.second(), andValue: 3_600)
        duration.count = count
        bucket.values[.duration] = duration
        return bucket
    }

    func testCardsCompareWeekAndMonthNotDay() throws {
        let day = date(2026, 11, 18)
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: day)!.start
        let monthStart = calendar.dateInterval(of: .month, for: day)!.start
        let buckets = CalendarPeriodBuckets(
            day: bucket(calendar.startOfDay(for: day), count: 1, km: 10),
            week: bucket(weekStart, count: 3, km: 30),
            previousWeek: bucket(calendar.date(byAdding: .day, value: -7, to: weekStart)!, count: 2, km: 20),
            month: bucket(monthStart, count: 8, km: 80),
            previousMonth: nil)
        let rows = CalendarStatsBuilder(system: .metric, locale: en, calendar: calendar)
            .rows(buckets, day: day, comparison: .percent)
        XCTAssertEqual(rows.map(\.kind), [.day, .week, .month])

        let dayDistance = try XCTUnwrap(rows[0].values.first { $0.metric == StatsMetric.distance.rawValue })
        XCTAssertNil(dayDistance.comparison)

        let weekDistance = try XCTUnwrap(rows[1].values.first { $0.metric == StatsMetric.distance.rawValue })
        XCTAssertEqual(weekDistance.comparison, "+50%")
        XCTAssertEqual(weekDistance.comparisonIsBetter, true)
        XCTAssertTrue(rows[1].title.hasPrefix("Week of"))

        // No previous month: no comparison, never a comparison with 0.
        let monthDistance = try XCTUnwrap(rows[2].values.first { $0.metric == StatsMetric.distance.rawValue })
        XCTAssertNil(monthDistance.comparison)
    }

    func testEmptyPeriodIsShownAsEmpty() {
        let rows = CalendarStatsBuilder(system: .metric, locale: en, calendar: calendar)
            .rows(CalendarPeriodBuckets(), day: date(2026, 11, 18), comparison: .percent)
        XCTAssertEqual(rows.count, 3)
        XCTAssertTrue(rows.allSatisfy { $0.isEmpty && $0.values.isEmpty })
        XCTAssertEqual(rows[0].countText, "No activity")
    }

    func testComparisonCycles() {
        XCTAssertEqual(CalendarStatsBuilder.next(after: .percent), .difference)
        XCTAssertEqual(CalendarStatsBuilder.next(after: .difference), .value)
        XCTAssertEqual(CalendarStatsBuilder.next(after: .value), .percent)
        XCTAssertEqual(CalendarStatsBuilder.next(after: .none), .percent)
    }
}
