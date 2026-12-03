//  MIT License
//
//  Created on 03/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils

// MARK: - Fields view

/// One field of the Fields view, as the legacy cell shows it: the total or the average for
/// the period, a second number (max, or the average of a total) and the count.
struct StatsFieldInput {
    var fieldKey: String
    var name: String
    var main: GCNumberWithUnit?
    var extra: GCNumberWithUnit?
    var extraLabel: String?
    var count: Int
}

struct StatsFieldSectionInput {
    var category: String
    var title: String
    var fields: [StatsFieldInput]
}

struct StatsFieldRow: Hashable, Identifiable, Sendable {
    var id: String { fieldKey }
    let fieldKey: String
    let name: String
    let main: String?
    let extra: String?
    let count: String
}

struct StatsFieldSection: Hashable, Identifiable, Sendable {
    var id: String { category }
    let category: String
    let title: String
    let rows: [StatsFieldRow]
}

struct StatsFieldsBuilder {
    let system: gcUnitSystem
    let locale: Locale

    func sections(_ inputs: [StatsFieldSectionInput]) -> [StatsFieldSection] {
        let formatter = MetricFormatter(system: system, locale: locale)
        let bundle = L10n.bundle(for: locale)
        let countFormat = L10n.string("ui.stats.count", bundle: bundle)
        return inputs.compactMap { section in
            let rows = section.fields.map { field -> StatsFieldRow in
                let main = field.main.flatMap { formatter.format($0)?.text }
                var extra = field.extra.flatMap { formatter.format($0)?.text }
                if let text = extra, let label = field.extraLabel, !label.isEmpty {
                    extra = "\(label) \(text)"
                }
                return StatsFieldRow(fieldKey: field.fieldKey, name: field.name, main: main, extra: extra,
                                     count: String(format: countFormat, locale: locale, field.count))
            }
            return rows.isEmpty ? nil : StatsFieldSection(category: section.category, title: section.title, rows: rows)
        }
    }
}

// MARK: - Calendar view

/// One value of a period row and its comparison with the period before.
struct StatsCalendarValue: Hashable, Identifiable, Sendable {
    var id: String { metric }
    let metric: String
    let caption: String
    let value: String
    /// Per the comparison control: the previous value, the difference or the change in %.
    let comparison: String?
    /// The comparison is an improvement; nil when there is none.
    let comparisonIsBetter: Bool?
    /// Max and min, for the expanded row.
    let range: String?
}

struct StatsCalendarRow: Hashable, Identifiable, Sendable {
    var id: Date { start }
    let start: Date
    let title: String
    let countText: String
    let values: [StatsCalendarValue]
}

struct StatsCalendarBuilder {
    let system: gcUnitSystem
    let locale: Locale
    let calendar: Calendar

    /// The metrics of a row, in order. Speed shows as pace when the sport prefers it (the
    /// unit of the legacy field does that).
    static let metrics: [StatsMetric] = [.distance, .duration, .speed, .heartRate, .power, .elevation, .cadence]

    /// Newest first, as the legacy list. Each row is compared with the one below it.
    func rows(_ buckets: [StatsBucket], period: StatsControls.Period,
              comparison: StatsControls.Comparison) -> [StatsCalendarRow] {
        let formatter = MetricFormatter(system: system, locale: locale)
        let bundle = L10n.bundle(for: locale)
        func s(_ key: String) -> String { L10n.string(key, bundle: bundle) }
        let label = StatsDashboardBuilder(system: system, locale: locale, calendar: calendar)
        let sorted = buckets.sorted { $0.start > $1.start }
        return sorted.enumerated().map { index, bucket in
            let before = index + 1 < sorted.count ? sorted[index + 1] : nil
            let values = StatsCalendarBuilder.metrics.compactMap { metric -> StatsCalendarValue? in
                guard let number = bucket.main(metric), number.value > 0 || metric.isTotal,
                      let text = formatter.format(number)?.text else {
                    return nil
                }
                let (comparisonText, better) = compare(number, before?.main(metric), comparison, formatter: formatter)
                var range: String?
                if !metric.isTotal, let values = bucket.values[metric],
                   let max = values.max.flatMap({ formatter.format($0)?.text }),
                   let min = values.min.flatMap({ formatter.format($0)?.text }) {
                    range = "\(min) – \(max)"
                } else if metric.isTotal, let max = bucket.values[metric]?.max.flatMap({ formatter.format($0)?.text }) {
                    range = "\(s("ui.stats.max")) \(max)"
                }
                return StatsCalendarValue(metric: metric.rawValue, caption: caption(metric, unit: number.unit, s),
                                          value: text, comparison: comparisonText, comparisonIsBetter: better,
                                          range: range)
            }
            let countFormat = s(bucket.count == 1 ? "ui.summary.count.one" : "ui.summary.count.other")
            return StatsCalendarRow(start: bucket.start, title: label.bucketLabel(bucket.start, period: period),
                                    countText: String(format: countFormat, locale: locale, bucket.count),
                                    values: values)
        }
    }

    private func caption(_ metric: StatsMetric, unit: GCUnit, _ s: (String) -> String) -> String {
        switch metric {
        case .speed: return s(unit.betterIsMin() ? "ui.metric.pace" : "ui.metric.speed")
        case .heartRate: return s("ui.metric.heartrate")
        case .cadence: return s("ui.metric.cadence")
        default: return s("ui.metric.\(metric.rawValue)")
        }
    }

    /// Same rules as the legacy cells (`GCCellGrid+Templates`): percent is value over
    /// previous minus one, difference is value minus previous, "better" follows the unit
    /// (a lower pace is better).
    func compare(_ value: GCNumberWithUnit, _ before: GCNumberWithUnit?, _ comparison: StatsControls.Comparison,
                 formatter: MetricFormatter) -> (String?, Bool?) {
        guard comparison != .none, let before, before.value.isFinite else { return (nil, nil) }
        let other = before.unit.key == value.unit.key ? before : before.convert(to: value.unit)
        guard other.value.isFinite else { return (nil, nil) }
        let lowerIsBetter = value.unit.betterIsMin()
        let better = lowerIsBetter ? value.value < other.value : value.value > other.value
        switch comparison {
        case .none:
            return (nil, nil)
        case .value:
            return (formatter.format(other)?.text, better)
        case .percent:
            guard other.value != 0 else { return (nil, nil) }
            let change = (value.value / other.value - 1) * 100
            return (StatsDashboardBuilder.signedPercent(change, locale: locale), better)
        case .difference:
            let diff = value.value - other.value
            let number = GCNumberWithUnit(unit: value.unit, andValue: abs(diff))
            guard let text = formatter.format(number)?.text else { return (nil, nil) }
            // A pace of "-0:12" is not something GCUnit prints: the sign goes in front.
            return ((diff < 0 ? "-" : "+") + text, better)
        }
    }
}
