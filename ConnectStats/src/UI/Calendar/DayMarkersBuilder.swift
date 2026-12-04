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

import Foundation

/// One activity as the calendar month view needs it: when, and which sport colour.
struct DayMarkerInput: Hashable, Sendable {
    let date: Date
    let typeKey: String
    let primaryTypeKey: String
}

extension DayMarkerInput {
    /// Day summaries (`GC_TYPE_DAY`) are not activities and get no dot.
    static func inputs(for activities: [GCActivity]) -> [DayMarkerInput] {
        activities.compactMap { activity in
            let type = activity.activityTypeDetail
            guard type.key != GC_TYPE_DAY else {
                return nil
            }
            return DayMarkerInput(date: activity.date, typeKey: type.key, primaryTypeKey: type.primary().key)
        }
    }
}

/// The dots of one day in the month view (`designs/ui-modernization.md` §4.7): one per
/// activity in start order, at most `DayMarkersBuilder.maxDots`, then a "+".
struct DayMarkers: Hashable, Sendable {
    let dots: [Theme.Sport]
    let count: Int
    var hasOverflow: Bool { count > dots.count }
}

/// Pure builder `(activities, calendar) -> dots per day`, replacing the marker part of
/// `GCCalendarDataDateMarkers` (legacy keyed days with `KalDate`, i.e. the current
/// calendar; here the calendar is explicit so tests fix the time zone).
struct DayMarkersBuilder {
    static let maxDots = 3

    /// The calendar the month view shows. Its time zone decides which day an activity
    /// falls on; its `firstWeekday` does not matter here.
    let calendar: Calendar

    /// The key the month view uses for a day: year, month and day in `calendar`.
    func dayKey(_ date: Date) -> DateComponents {
        // Only year, month and day: `Calendar.dateComponents` also sets `isLeapMonth`, which
        // keeps `==` but changes the hash, so lookups with a plain key would miss.
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return DateComponents(year: c.year, month: c.month, day: c.day)
    }

    /// Dots for every day of `interval` (usually the visible month) that has activities.
    /// Days without activity are absent. `inputs` need not be sorted.
    func markers(for inputs: [DayMarkerInput], in interval: DateInterval) -> [DateComponents: DayMarkers] {
        var byDay: [DateComponents: [DayMarkerInput]] = [:]
        for input in inputs where input.date >= interval.start && input.date < interval.end {
            byDay[dayKey(input.date), default: []].append(input)
        }
        return byDay.mapValues { day in
            let sorted = day.sorted { $0.date < $1.date }
            let dots = sorted.prefix(Self.maxDots).map { Theme.Sport(typeKey: $0.typeKey, primaryTypeKey: $0.primaryTypeKey) }
            return DayMarkers(dots: Array(dots), count: sorted.count)
        }
    }

    /// The month containing `date`, widened by `padding` days each side, so days of the
    /// neighbouring months that the month view greys in also get their dots.
    func monthInterval(containing date: Date, padding: Int = 7) -> DateInterval? {
        guard let month = calendar.dateInterval(of: .month, for: date),
              let start = calendar.date(byAdding: .day, value: -padding, to: month.start),
              let end = calendar.date(byAdding: .day, value: padding, to: month.end) else {
            return nil
        }
        return DateInterval(start: start, end: end)
    }
}
