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

/// DayMarkersBuilder (issue #124): dots per day for the calendar month view. Invented
/// inputs, no database.
class GCTestDayMarkersBuilder: XCTestCase {

    func calendar(_ tz: String) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: tz)!
        c.firstWeekday = 2
        return c
    }

    func date(_ s: String) -> Date {
        let f = ISO8601DateFormatter()
        return f.date(from: s)!
    }

    func input(_ s: String, _ type: String, _ primary: String? = nil) -> DayMarkerInput {
        DayMarkerInput(date: date(s), typeKey: type, primaryTypeKey: primary ?? type)
    }

    func testOneDotPerActivityInStartOrder() {
        let builder = DayMarkersBuilder(calendar: calendar("UTC"))
        let interval = builder.monthInterval(containing: date("2026-03-15T12:00:00Z"))!
        let inputs = [
            input("2026-03-10T18:00:00Z", GC_TYPE_CYCLING),
            input("2026-03-10T07:00:00Z", GC_TYPE_RUNNING),
            input("2026-03-12T07:00:00Z", GC_TYPE_SWIMMING),
        ]
        let markers = builder.markers(for: inputs, in: interval)
        XCTAssertEqual(markers.count, 2)
        let day10 = markers[DateComponents(year: 2026, month: 3, day: 10)]
        XCTAssertEqual(day10?.dots, [.running, .cycling])
        XCTAssertEqual(day10?.count, 2)
        XCTAssertEqual(day10?.hasOverflow, false)
        XCTAssertEqual(markers[DateComponents(year: 2026, month: 3, day: 12)]?.dots, [.swimming])
        XCTAssertNil(markers[DateComponents(year: 2026, month: 3, day: 11)])
    }

    func testOverflowCapsDots() {
        let builder = DayMarkersBuilder(calendar: calendar("UTC"))
        let interval = builder.monthInterval(containing: date("2026-03-15T12:00:00Z"))!
        let inputs = (0..<5).map { input("2026-03-10T0\($0):00:00Z", GC_TYPE_RUNNING) }
        let day = builder.markers(for: inputs, in: interval)[DateComponents(year: 2026, month: 3, day: 10)]
        XCTAssertEqual(day?.dots.count, DayMarkersBuilder.maxDots)
        XCTAssertEqual(day?.count, 5)
        XCTAssertEqual(day?.hasOverflow, true)
    }

    /// 23:30 UTC on the 10th is the 11th in Paris (UTC+1 in March before the change).
    func testDayFollowsCalendarTimeZone() {
        let inputs = [input("2026-03-10T23:30:00Z", GC_TYPE_RUNNING)]
        let utc = DayMarkersBuilder(calendar: calendar("UTC"))
        let paris = DayMarkersBuilder(calendar: calendar("Europe/Paris"))
        let d = date("2026-03-15T12:00:00Z")
        XCTAssertNotNil(utc.markers(for: inputs, in: utc.monthInterval(containing: d)!)[DateComponents(year: 2026, month: 3, day: 10)])
        XCTAssertNotNil(paris.markers(for: inputs, in: paris.monthInterval(containing: d)!)[DateComponents(year: 2026, month: 3, day: 11)])
    }

    /// Neighbouring months' days shown greyed get dots; activities further away do not.
    func testIntervalPadding() {
        let builder = DayMarkersBuilder(calendar: calendar("UTC"))
        let interval = builder.monthInterval(containing: date("2026-03-15T12:00:00Z"))!
        let inputs = [
            input("2026-02-27T10:00:00Z", GC_TYPE_RUNNING),
            input("2026-04-03T10:00:00Z", GC_TYPE_RUNNING),
            input("2026-01-15T10:00:00Z", GC_TYPE_RUNNING),
        ]
        let markers = builder.markers(for: inputs, in: interval)
        XCTAssertEqual(markers.count, 2)
        XCTAssertNil(markers[DateComponents(year: 2026, month: 1, day: 15)])
    }

    /// Ski types keep their own colour over their primary type.
    func testSportUsesDetailedTypeFirst() {
        let builder = DayMarkersBuilder(calendar: calendar("UTC"))
        let interval = builder.monthInterval(containing: date("2026-03-15T12:00:00Z"))!
        let inputs = [input("2026-03-10T10:00:00Z", "unknown_new_type", GC_TYPE_CYCLING)]
        XCTAssertEqual(builder.markers(for: inputs, in: interval)[DateComponents(year: 2026, month: 3, day: 10)]?.dots, [.cycling])
    }
}
