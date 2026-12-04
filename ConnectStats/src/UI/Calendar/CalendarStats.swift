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
import RZUtils

/// The legacy aggregates around one calendar day: the day itself, its week and month,
/// and the week and month before (`designs/ui-modernization.md` §4.7, §5.4).
struct CalendarPeriodBuckets {
    var day: StatsBucket?
    var week: StatsBucket?
    var previousWeek: StatsBucket?
    var month: StatsBucket?
    var previousMonth: StatsBucket?
}

/// Reads the buckets through `GCHistoryAggregatedStats`, so the totals are the ones the
/// stats tab shows (same calculation calendar, same `gcIgnoreModeActivityFocus`).
enum CalendarSource {

    /// - Parameters:
    ///   - activities: already restricted to the selected sport.
    ///   - fieldTypeKey: the key the legacy fields use, the primary type ("all" for all).
    ///   - calendar: `GCAppGlobal.calculationCalendar()`, the one the aggregator buckets with.
    static func periodBuckets(activities: [GCActivity], fieldTypeKey: String,
                              day: Date, calendar: Calendar) -> CalendarPeriodBuckets {
        let selection = GCActivityTypeSelection(activityType: fieldTypeKey)
        let ignoreMode: gcIgnoreMode = fieldTypeKey == GC_TYPE_DAY ? .dayFocus : .activityFocus

        /// One legacy bucket over the activities of `interval`, aggregated by `unit`.
        /// `GCStatsDateBuckets` has no day unit: a day is aggregated by week, with only
        /// that day's activities in it.
        func bucket(_ interval: DateInterval?, unit: NSCalendar.Unit) -> StatsBucket? {
            guard let interval else { return nil }
            let inPeriod = activities.filter { $0.date >= interval.start && $0.date < interval.end }
            guard !inPeriod.isEmpty else { return nil }
            let stats = GCHistoryAggregatedStats(for: selection)
            stats.activities = inPeriod
            stats.aggregate(unit, referenceDate: nil, ignoreMode: ignoreMode)
            guard let holder = stats.data(for: interval.start),
                  var rv = StatsSource.bucket(holder, typeKey: fieldTypeKey) else { return nil }
            rv.start = interval.start
            return rv.count > 0 ? rv : nil
        }
        func previous(_ interval: DateInterval?, _ component: Calendar.Component) -> DateInterval? {
            interval.flatMap { calendar.dateInterval(of: component, for: $0.start.addingTimeInterval(-1)) }
        }

        let dayInterval = calendar.dateInterval(of: .day, for: day)
        let week = calendar.dateInterval(of: .weekOfYear, for: day)
        let month = calendar.dateInterval(of: .month, for: day)
        return CalendarPeriodBuckets(
            day: bucket(dayInterval, unit: .weekOfYear),
            week: bucket(week, unit: .weekOfYear),
            previousWeek: bucket(previous(week, .weekOfYear), unit: .weekOfYear),
            month: bucket(month, unit: .month),
            previousMonth: bucket(previous(month, .month), unit: .month))
    }
}

/// One card of the calendar's stats segment.
struct CalendarStatsRow: Hashable, Identifiable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case day, week, month
    }
    var id: Kind { kind }
    let kind: Kind
    let title: String
    /// "3 activities", or the empty text.
    let countText: String
    let isEmpty: Bool
    /// Same values and comparison rules as the stats tab's period rows.
    let values: [StatsCalendarValue]
}

/// Pure builder `(buckets, day, comparison) -> cards`. The day is not compared; the week
/// and month are compared with the period before, as the legacy calendar did.
struct CalendarStatsBuilder {
    let system: gcUnitSystem
    let locale: Locale
    let calendar: Calendar

    /// The comparisons a tap cycles through (the legacy cell's tap did the same).
    static let comparisons: [StatsControls.Comparison] = [.percent, .difference, .value]

    static func next(after comparison: StatsControls.Comparison) -> StatsControls.Comparison {
        guard let index = comparisons.firstIndex(of: comparison) else { return comparisons[0] }
        return comparisons[(index + 1) % comparisons.count]
    }

    func rows(_ buckets: CalendarPeriodBuckets, day: Date,
              comparison: StatsControls.Comparison) -> [CalendarStatsRow] {
        let bundle = L10n.bundle(for: locale)
        func s(_ key: String) -> String { L10n.string(key, bundle: bundle) }
        let periods = StatsCalendarBuilder(system: system, locale: locale, calendar: calendar)

        func formatted(_ template: String, _ date: Date) -> String {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.setLocalizedDateFormatFromTemplate(template)
            return formatter.string(from: date)
        }

        func row(_ kind: CalendarStatsRow.Kind, title: String, current: StatsBucket?,
                 before: StatsBucket?, comparison: StatsControls.Comparison) -> CalendarStatsRow {
            guard let current else {
                return CalendarStatsRow(kind: kind, title: title, countText: s("ui.calendar.empty"),
                                        isEmpty: true, values: [])
            }
            // The stats tab's rows compare each period with the one after it in the list.
            // The period only picks the row label, which the card replaces with `title`.
            let built = periods.rows([current] + [before].compactMap { $0 }, period: kind == .month ? .month : .week,
                                     comparison: comparison)
            let first = built.first { $0.start == current.start } ?? built.first
            return CalendarStatsRow(kind: kind, title: title, countText: first?.countText ?? "",
                                    isEmpty: false, values: first?.values ?? [])
        }

        let weekStart = calendar.dateInterval(of: .weekOfYear, for: day)?.start ?? day
        return [
            row(.day, title: formatted("EEEEdMMMM", day), current: buckets.day, before: nil, comparison: .none),
            row(.week, title: String(format: s("ui.calendar.week"), locale: locale, formatted("dMMM", weekStart)),
                current: buckets.week, before: buckets.previousWeek, comparison: comparison),
            row(.month, title: formatted("MMMMy", day), current: buckets.month, before: buckets.previousMonth,
                comparison: comparison),
        ]
    }
}
