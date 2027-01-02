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
import Foundation
import RZUtils

/// One week, month or year of the stats, with everything that decides which activities are in it:
/// enough to read it again anywhere and get the number that was tapped.
struct StatsPeriod: Hashable, Sendable {

    /// How the stats were cut when the period was shown.
    struct Slicing: Hashable, Sendable {
        let typeKey: String
        let matchPrimaryType: Bool
        /// Week, month or year, never `all`.
        let period: StatsControls.Period
        let periodType: StatsControls.PeriodType
        let useFilter: Bool
        /// Where rolling periods end. Fixed when they were built: without it they end "now", so a
        /// period read again a second later would be another one.
        let referenceDate: Date?
        /// To date: each period stops at the point this date has in its own.
        let cutOff: Date?

        init(controls: StatsControls, periodType: StatsControls.PeriodType? = nil, referenceDate: Date?, cutOff: Date?) {
            typeKey = controls.typeKey
            matchPrimaryType = controls.matchPrimaryType
            period = controls.period == .all ? .year : controls.period
            self.periodType = periodType ?? controls.periodType
            useFilter = controls.useFilter
            self.referenceDate = self.periodType == .rolling ? referenceDate : nil
            self.cutOff = self.periodType == .toDate ? cutOff : nil
        }

        /// The controls that show these periods.
        var controls: StatsControls {
            var rv = StatsControls()
            rv.typeKey = typeKey
            rv.matchPrimaryType = matchPrimaryType
            rv.view = .calendar
            rv.period = period
            rv.periodType = periodType
            rv.useFilter = useFilter
            return rv.normalized()
        }

        func starting(_ start: Date) -> StatsPeriod { StatsPeriod(slicing: self, start: start) }
    }

    let slicing: Slicing
    let start: Date

    func end(_ calendar: Calendar) -> Date {
        calendar.date(byAdding: slicing.controls.calendarComponent, value: 1, to: start) ?? start
    }

    /// The number of a field in this period.
    func number(_ metric: StatsMetric) -> NumberRef? {
        let typeKey = StatsSource.fieldTypeKey(slicing.controls)
        return GCField(for: metric.flag, andActivityType: typeKey).map {
            NumberRef(fieldKey: $0.key, typeKey: typeKey, place: .period(self))
        }
    }
}

// MARK: - Reading a period

extension StatsSource {

    /// The activities the stats count in a period, in the order given.
    static func activities(of period: StatsPeriod, in activities: [GCActivity], calendar: Calendar) -> [GCActivity] {
        let controls = period.slicing.controls
        let mode = ignoreMode(controls.typeKey)
        let end = period.end(calendar)
        // As `GCHistoryAggregatedStats` with a cut off
        let cut = period.slicing.cutOff.flatMap { cutOff in
            calendar.dateInterval(of: controls.calendarComponent, for: cutOff).map { cutOff.timeIntervalSince($0.start) }
        }
        let inside = activities.filter { activity in
            let date: Date = activity.date
            guard date >= period.start, date < end else { return false }
            return cut.map { date.timeIntervalSince(period.start) <= $0 } ?? true
        }
        return selection(controls).selected(activities: inside).filter { !$0.ignore(forStats: mode) }
    }

    /// The values of one period, by the same aggregation as all of them (`buckets`) but reading only
    /// its activities: cheap enough for main. `nil` without an activity.
    static func bucket(of period: StatsPeriod, in activities: [GCActivity], calendar: Calendar) -> StatsBucket? {
        let inside = self.activities(of: period, in: activities, calendar: calendar)
        guard !inside.isEmpty else { return nil }
        let controls = period.slicing.controls
        let stats = GCHistoryAggregatedStats(for: selection(controls))
        stats.activities = inside
        stats.aggregate(controls.calendarUnit, referenceDate: period.slicing.periodType == .rolling ? period.end(calendar) : nil,
                        ignoreMode: ignoreMode(controls.typeKey))
        var rv = stats.data(for: 0).flatMap { bucket($0, typeKey: fieldTypeKey(controls)) }
        rv?.start = period.start
        return rv
    }

    /// The periods up to and including `period`, oldest first, the empty ones added.
    static func buckets(upTo period: StatsPeriod, count: Int, in activities: [GCActivity], calendar: Calendar) -> [StatsBucket] {
        let slicing = period.slicing
        let request = Request(controls: slicing.controls, activities: activities, now: period.start, calendar: calendar,
                              referenceDate: slicing.referenceDate, cutOff: slicing.cutOff)
        let found = buckets(request, period: slicing.period).filter { $0.start <= period.start }.sorted { $0.start < $1.start }
        var rv: [StatsBucket] = []
        for bucket in found {
            // Forwards, as the aggregation steps: from the end of a month, back and forth aren't the same days
            while let last = rv.last, let next = calendar.date(byAdding: slicing.controls.calendarComponent, value: 1, to: last.start),
                  next < bucket.start {
                rv.append(StatsBucket(start: next, count: 0))
            }
            rv.append(bucket)
        }
        return Array(rv.suffix(count))
    }
}

// MARK: - The period's screen

struct StatsPeriodInput {
    struct Row {
        let activityId: String
        let name: String
        let typeName: String
        let typeKey: String
        let primaryTypeKey: String
        let date: Date
        /// `nil` when the activity doesn't have the field.
        let value: GCNumberWithUnit?
    }

    let period: StatsPeriod
    let bucket: StatsBucket?
    let typeName: String?
    /// Of the values of the rows.
    let fieldName: String
    /// Newest first.
    let rows: [Row]
}

/// A week, a month or a year: its totals and averages, then its activities. Every string is final.
struct StatsPeriodModel {
    struct Row: Identifiable {
        /// Activity id.
        let id: String
        let title: String
        let detail: String
        let value: String
        let symbol: String
        let sport: Theme.Sport
        let accessibilityLabel: String
    }

    let title: String
    let subtitle: String
    let values: [StatsCalendarValue]
    let fieldName: String
    let rows: [Row]
}

extension StatsSource {

    /// - Parameter fieldKey: the field shown for each activity. The distance, or the duration for a
    ///   period without any, when `nil`.
    static func period(_ period: StatsPeriod, fieldKey: String?, activities: [GCActivity], calendar: Calendar) -> StatsPeriodInput {
        let controls = period.slicing.controls
        let typeKey = fieldTypeKey(controls)
        let inside = self.activities(of: period, in: activities, calendar: calendar).sorted { $0.date > $1.date }
        let bucket = self.bucket(of: period, in: inside, calendar: calendar)
        let usual: gcFieldFlag = (bucket?.main(.distance)?.value ?? 0) > 0 ? .sumDistance : .sumDuration
        let field = fieldKey.flatMap { GCField(forKey: $0, andActivityType: typeKey) } ?? GCField(for: usual, andActivityType: typeKey)
        let rows = inside.map { activity -> StatsPeriodInput.Row in
            let type: GCActivityType = activity.activityTypeDetail
            let value = field.flatMap { field in
                activity.numberWithUnit(for: field).flatMap { number in
                    // A strength session is stored with a distance of 0: it has none
                    field.fieldFlag == .sumDistance && number.value == 0 ? nil : NumberCardSource.present(number, field: field, unit: nil)
                }
            }
            return .init(activityId: activity.activityId, name: activity.displayName ?? "", typeName: type.displayName(),
                         typeKey: type.key, primaryTypeKey: type.primary().key, date: activity.date, value: value)
        }
        return StatsPeriodInput(period: period, bucket: bucket,
                                typeName: controls.typeKey == GC_TYPE_ALL ? nil : GCActivityType(forKey: controls.typeKey).displayName(),
                                fieldName: field?.displayName() ?? "", rows: rows)
    }
}

/// Pure builder `(input, unit system, locale, calendar) -> StatsPeriodModel`.
struct StatsPeriodBuilder {
    let system: gcUnitSystem
    let locale: Locale
    let calendar: Calendar

    func model(_ input: StatsPeriodInput) -> StatsPeriodModel {
        let formatter = MetricFormatter(system: system, locale: locale)
        let bundle = L10n.bundle(for: locale)
        let kind = input.period.slicing.period
        // The very texts of the Periods view
        let row = StatsCalendarBuilder(system: system, locale: locale, calendar: calendar)
            .rows([input.bucket ?? StatsBucket(start: input.period.start, count: 0)], period: kind, comparison: .none)[0]
        let days = DateFormatter()
        days.locale = locale
        days.calendar = calendar
        days.timeZone = calendar.timeZone
        days.setLocalizedDateFormatFromTemplate(kind == .year ? "dMMM" : "EEEdMMM")
        let missing = L10n.string("ui.number.missing", bundle: bundle)
        return StatsPeriodModel(
            title: row.title,
            subtitle: [input.typeName, row.countText].compactMap { $0 }.joined(separator: " · "),
            values: input.bucket == nil ? [] : row.values,
            fieldName: input.fieldName,
            rows: input.rows.map { item in
                let title = item.name.trimmingCharacters(in: .whitespaces).isEmpty ? item.typeName : item.name
                let date = days.string(from: item.date)
                let value = item.value.flatMap { formatter.format($0)?.text }
                return .init(id: item.activityId, title: title, detail: date, value: value ?? "—",
                             symbol: Theme.symbolName(typeKey: item.typeKey, primaryTypeKey: item.primaryTypeKey),
                             sport: Theme.Sport(typeKey: item.typeKey, primaryTypeKey: item.primaryTypeKey),
                             accessibilityLabel: [title, item.typeName, date, value ?? missing].joined(separator: ", "))
            })
    }
}
