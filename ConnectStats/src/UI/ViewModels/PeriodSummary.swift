//  MIT License
//
//  Created on 01/12/2026 for ConnectStats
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

/// Totals of one period, as `GCHistoryAggregatedStats` computes them. `nil` means the
/// aggregator has no value for the field (missing is not zero).
struct PeriodTotals {
    var count: Int
    var distance: GCNumberWithUnit?
    var duration: GCNumberWithUnit?
    var elevationGain: GCNumberWithUnit?

    static let empty = PeriodTotals(count: 0, distance: nil, duration: nil, elevationGain: nil)
}

extension PeriodTotals {

    /// Totals of the week containing `now`, for one activity type (`nil` = all sports).
    ///
    /// Wraps `GCHistoryAggregatedStats` so the numbers are the ones the stats tab shows:
    /// same bucketing (the calculation calendar, whose first day of the week comes from
    /// the settings), same `gcIgnoreModeActivityFocus` (no day summaries, no multisport
    /// parents, no ignored activities). `now` is explicit: there is no fallback to the
    /// last active week, an empty week is shown as empty.
    ///
    /// - Parameter calendar: must be the calendar the aggregator buckets with,
    ///   `GCAppGlobal.calculationCalendar()`. Only used to pre-select this week's
    ///   activities so a 10k history is not aggregated for one card.
    static func week(containing now: Date,
                     activities: [GCActivity],
                     typeKey: String?,
                     calendar: Calendar) -> PeriodTotals {
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: now) else {
            return .empty
        }
        let inWeek = activities.filter { $0.date >= interval.start && $0.date < interval.end }
        guard !inWeek.isEmpty else {
            return .empty
        }
        let type = typeKey ?? GC_TYPE_ALL
        let stats = GCHistoryAggregatedStats(forActivityType: type)
        stats.activities = inWeek
        stats.aggregate(.weekOfYear, referenceDate: nil, ignoreMode: .activityFocus)
        guard let holder = stats.data(for: now) else {
            return .empty
        }

        func field(_ flag: gcFieldFlag) -> GCField? {
            guard let field = GCField(for: flag, andActivityType: type), holder.hasField(field) else {
                return nil
            }
            return field
        }
        func sum(_ flag: gcFieldFlag) -> GCNumberWithUnit? {
            field(flag).flatMap { holder.number(withUnit: $0, statType: .sum) }
        }
        // Every activity has a duration, not every one a distance: count on duration.
        let count = field(.sumDuration).flatMap { holder.number(withUnit: $0, statType: .cnt) }?.value ?? 0

        return PeriodTotals(count: Int(count.rounded()),
                            distance: sum(.sumDistance),
                            duration: sum(.sumDuration),
                            elevationGain: sum(.altitudeMeters))
    }
}

/// The "this week" card above the list (`designs/ui-modernization.md` §4.3 and §5.1).
/// Every string is final: the view only lays them out.
struct PeriodSummary: Hashable, Sendable {
    /// "This week · Running · 3 activities · Elev. 420 m". Title and sport always, the
    /// count and elevation only when there are some.
    let kicker: String
    /// "42.3 km · 3:25:00", or the empty text when the week has no activity yet.
    let headline: String
    /// No totals to show: nothing this week, or the details are still loading.
    let isEmpty: Bool
    /// The parts, for tests and for callers that lay them out differently.
    let countText: String?
    let metrics: [FormattedMetric]
    let elevationGain: FormattedMetric?
    let accessibilityLabel: String
}

/// Pure builder `(totals, sport, unit system, locale) -> PeriodSummary`.
struct PeriodSummaryBuilder {
    let system: gcUnitSystem
    let locale: Locale

    /// The card until the organizer has loaded the details: no number rather than a
    /// partial one.
    func loadingWeekSummary(sportName: String?) -> PeriodSummary {
        let bundle = L10n.bundle(for: locale)
        return withoutTotals(title: weekTitle(sportName: sportName, bundle: bundle),
                             headline: L10n.string("ui.summary.loading", bundle: bundle))
    }

    private func weekTitle(sportName: String?, bundle: Bundle) -> [String] {
        [L10n.string("ui.summary.thisweek", bundle: bundle), sportName].compactMap { $0 }
    }

    private func withoutTotals(title: [String], headline: String) -> PeriodSummary {
        let kicker = title.joined(separator: " · ")
        return PeriodSummary(kicker: kicker, headline: headline, isEmpty: true,
                             countText: nil, metrics: [], elevationGain: nil,
                             accessibilityLabel: "\(kicker), \(headline)")
    }

    func weekSummary(_ totals: PeriodTotals, sportName: String?) -> PeriodSummary {
        let bundle = L10n.bundle(for: locale)
        func s(_ key: String) -> String { L10n.string(key, bundle: bundle) }

        let title = weekTitle(sportName: sportName, bundle: bundle)
        let formatter = MetricFormatter(system: system, locale: locale)
        // Same rule as the rows: zero or invalid is not shown.
        func metric(_ number: GCNumberWithUnit?) -> FormattedMetric? {
            guard let number = number, number.value.isFinite, number.value > 0 else {
                return nil
            }
            return formatter.format(number)
        }

        let metrics = [metric(totals.distance), metric(totals.duration)].compactMap { $0 }
        guard totals.count > 0, !metrics.isEmpty else {
            return withoutTotals(title: title, headline: s("ui.summary.empty"))
        }

        let countFormat = s(totals.count == 1 ? "ui.summary.count.one" : "ui.summary.count.other")
        let countText = String(format: countFormat, locale: locale, totals.count)
        let elevation = metric(totals.elevationGain)

        var kickerParts = title + [countText]
        if let elevation = elevation {
            kickerParts.append("\(s("ui.metric.elevation.short")) \(elevation.text)")
        }
        let kicker = kickerParts.joined(separator: " · ")
        let headline = metrics.map(\.text).joined(separator: " · ")
        return PeriodSummary(kicker: kicker, headline: headline, isEmpty: false,
                             countText: countText, metrics: metrics, elevationGain: elevation,
                             accessibilityLabel: "\(kicker), \(headline)")
    }
}
