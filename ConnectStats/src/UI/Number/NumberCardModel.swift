//  MIT License
//
//  Created on 01/01/2027 for ConnectStats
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

/// A number that can be tapped: which field, for which sport, and where it was shown.
/// Every screen describes its numbers this way, and `NumberCardStore` opens the card of one.
struct NumberRef: Hashable, Sendable {
    enum Place: Hashable, Sendable {
        case activity(id: String)
        /// `index` in `GCActivity.laps`.
        case lap(activityId: String, index: Int)
        /// A health value (weight), measured at `date`.
        case measure(date: Date)
        /// The total or the average of a week, a month or a year.
        case period(StatsPeriod)
    }

    let fieldKey: String
    /// The activity type of the field (`GCField.activityType`): always a primary type, so trail
    /// running is with running, as in the field's stats screen.
    let typeKey: String
    let place: Place

    var field: GCField? { GCField(forKey: fieldKey, andActivityType: typeKey) }

    var activityId: String? {
        switch place {
        case .activity(let id): return id
        case .lap(let id, _): return id
        case .measure, .period: return nil
        }
    }

    var period: StatsPeriod? {
        if case .period(let period) = place { return period }
        return nil
    }

    /// Another field at the same place.
    func with(fieldKey: String) -> NumberRef {
        NumberRef(fieldKey: fieldKey, typeKey: typeKey, place: place)
    }

    func at(_ place: Place) -> NumberRef {
        NumberRef(fieldKey: fieldKey, typeKey: typeKey, place: place)
    }
}

/// A way to see a number, offered by its card.
enum NumberWay: Hashable, Sendable {
    /// The track graph of this field (not always the number's own: distance has the elevation).
    case graph(fieldKey: String)
    case laps
    /// The activities of its period.
    case activities
    /// The field's stats screen.
    case overTime

    var id: String {
        switch self {
        case .graph: return "graph"
        case .laps: return "laps"
        case .activities: return "activities"
        case .overTime: return "overTime"
        }
    }

    /// The one place that decides which ways a number has. Only those that show something.
    /// - Parameters:
    ///   - graphFieldKey: the track field that draws it, when the activity has that track.
    ///   - lapValues: laps with this value.
    ///   - statsValues: activities (or measures) with this value that the stats count.
    ///   - periodActivities: activities of the number's period, unless the screen already lists them.
    static func available(graphFieldKey: String?, lapValues: Int, statsValues: Int, periodActivities: Int = 0) -> [NumberWay] {
        var rv: [NumberWay] = []
        if let graphFieldKey {
            rv.append(.graph(fieldKey: graphFieldKey))
        }
        // One lap, or one activity, is the number itself
        if lapValues > 1 {
            rv.append(.laps)
        }
        if periodActivities > 0 {
            rv.append(.activities)
        }
        if statsValues > 1 {
            rv.append(.overTime)
        }
        return rv
    }
}

// MARK: - Input

/// What the card needs, read by `NumberCardSource`.
struct NumberCardInput {
    struct Related {
        /// `nil` when it has no card of its own.
        let ref: NumberRef?
        let label: String
        let value: GCNumberWithUnit
    }

    let ref: NumberRef
    let title: String
    /// "Lap 3", on a lap. The card of a period is named by the builder.
    let place: String?
    /// In the unit the screen shows it in.
    let value: GCNumberWithUnit
    let related: [Related]
    let graphFieldKey: String?
    let lapValues: Int
    /// See `NumberWay.available`.
    var periodActivities = 0
}

/// The same field in the activities (or the periods) up to this one, oldest first.
struct NumberHistoryInput {
    struct Point {
        /// `nil` for a health measure, which has no screen of its own.
        let activityId: String?
        let date: Date
        /// `nil` when the activity doesn't have it.
        let value: GCNumberWithUnit?
        let isCurrent: Bool
        /// The period to open. `nil` on an activity, and for a period with nothing in it.
        var period: StatsPeriod?
    }

    /// Of the sport, for the title. Empty for health measures.
    let typeName: String
    let isMeasure: Bool
    /// A total, drawn as bars from 0. Else dots between the lowest and the highest.
    let isTotal: Bool
    let points: [Point]
    /// See `NumberWay.available`.
    let statsValues: Int
    /// The points are weeks, months or years.
    var periods: StatsControls.Period?
}

// MARK: - Model

/// The card, ready to render. Every string is final.
struct NumberCardModel {
    struct Related: Identifiable {
        /// The labels of one card must differ.
        var id: String { label }
        let ref: NumberRef?
        let label: String
        let value: FormattedMetric
    }

    struct Point: Identifiable {
        let id: Int
        let activityId: String?
        /// 0...1 in the height of the drawing, better or larger is higher. `nil` is a gap.
        let position: Double?
        let isCurrent: Bool
        let accessibilityLabel: String
        var period: StatsPeriod?
    }

    struct History {
        let title: String
        let isTotal: Bool
        let points: [Point]
        /// The values at the top and the bottom of the drawing. No bottom for bars: it is 0.
        let top: String
        let bottom: String?
        let firstDate: String
        let lastDate: String
    }

    let ref: NumberRef
    let title: String
    let place: String?
    let value: FormattedMetric
    let related: [Related]
    let ways: [NumberWay]
    let history: History?
    /// Why there is no history, once it is known.
    let note: String?
    let isLoadingHistory: Bool
}

/// One field for every lap.
struct NumberLapsModel {
    struct Row: Identifiable {
        /// Lap index.
        let id: Int
        let title: String
        /// `nil` when the lap doesn't have it.
        let value: FormattedMetric?
        /// 0...1 against the largest (the fastest, for a pace).
        let relative: Double?
    }

    let title: String
    let rows: [Row]
}

struct NumberLapsInput {
    let title: String
    let rows: [(title: String, value: GCNumberWithUnit?)]
}

// MARK: - Builder

/// Pure builder `(inputs, unit system, locale, calendar) -> models`.
struct NumberCardBuilder {
    let system: gcUnitSystem
    let locale: Locale
    let calendar: Calendar

    /// - Parameter history: `nil` while it is being read.
    /// - Returns: `nil` when the value can't be shown.
    func model(_ input: NumberCardInput, history: NumberHistoryInput?, now: Date = Date()) -> NumberCardModel? {
        let formatter = MetricFormatter(system: system, locale: locale)
        guard let value = formatter.format(input.value) else { return nil }
        let drawn = history.flatMap { self.history($0, formatter: formatter) }
        var note: String?
        if let history, drawn == nil {
            note = string(history.isMeasure ? "ui.number.history.none.measures"
                : history.periods != nil ? "ui.number.history.none.periods" : "ui.number.history.none")
        }
        return NumberCardModel(
            ref: input.ref, title: input.title, place: input.ref.period.map { title(of: $0, now: now) } ?? input.place, value: value,
            related: input.related.compactMap { related in
                formatter.format(related.value).map { .init(ref: related.ref, label: related.label, value: $0) }
            },
            ways: NumberWay.available(graphFieldKey: input.graphFieldKey, lapValues: input.lapValues,
                                      statsValues: history?.statsValues ?? 0, periodActivities: input.periodActivities),
            history: drawn, note: note, isLoadingHistory: history == nil)
    }

    /// "This month", "Nov 2026": a period that isn't over says so.
    private func title(of period: StatsPeriod, now: Date) -> String {
        let kind = period.slicing.period
        if period.slicing.periodType == .calendar, period.start <= now, now < period.end(calendar) {
            return string("ui.stats.this.\(kind.rawValue)")
        }
        return StatsDashboardBuilder(system: system, locale: locale, calendar: calendar).bucketLabel(period.start, period: kind)
    }

    /// `nil` with fewer than two values: nothing to compare.
    private func history(_ input: NumberHistoryInput, formatter: MetricFormatter) -> NumberCardModel.History? {
        let shown = input.points.map { $0.value.flatMap { $0.isValidValue() ? $0 : nil } }
        let values = shown.compactMap { $0?.value }
        guard values.count > 1, let lowest = values.min(), let highest = values.max(),
              let unit = shown.compactMap({ $0?.unit }).first,
              let firstDate = input.points.first?.date, let lastDate = input.points.last?.date else { return nil }
        // A faster pace is a smaller number: higher in the drawing, as in the graphs
        let reversed = !input.isTotal && unit.betterIsMin()
        func text(_ value: Double) -> String {
            formatter.format(GCNumberWithUnit(unit: unit, andValue: value))?.text ?? ""
        }
        func position(_ value: Double) -> Double {
            if input.isTotal {
                return highest > 0 ? max(0, value / highest) : 0
            }
            guard highest > lowest else { return 0.5 }
            let rv = (value - lowest) / (highest - lowest)
            return reversed ? 1 - rv : rv
        }

        let days = dateFormatter("dMMMy")
        let periods = StatsDashboardBuilder(system: system, locale: locale, calendar: calendar)
        func day(_ date: Date) -> String {
            input.periods.map { periods.bucketLabel(date, period: $0) } ?? days.string(from: date)
        }
        let missing = string("ui.number.missing")
        let current = string(input.periods.map { "ui.number.this.\($0.rawValue)" } ?? "ui.number.this")
        let points = input.points.enumerated().map { index, point in
            let value = shown[index]
            let label = [day(point.date), value.flatMap { formatter.format($0)?.text } ?? missing,
                         point.isCurrent ? current : nil].compactMap { $0 }.joined(separator: ", ")
            return NumberCardModel.Point(id: index, activityId: point.activityId, position: value.map { position($0.value) },
                                         isCurrent: point.isCurrent, accessibilityLabel: label, period: point.period)
        }
        let title = input.isMeasure
            ? String(format: string("ui.number.history.measures"), input.points.count)
            : input.periods.map { String(format: string("ui.number.history.\($0.rawValue)"), input.typeName, input.points.count) }
            ?? String(format: string("ui.number.history"), input.typeName, input.points.count)
        return NumberCardModel.History(title: title, isTotal: input.isTotal, points: points,
                                       top: text(reversed ? lowest : highest),
                                       bottom: input.isTotal ? nil : text(reversed ? highest : lowest),
                                       firstDate: day(firstDate), lastDate: day(lastDate))
    }

    func laps(_ input: NumberLapsInput) -> NumberLapsModel {
        let formatter = MetricFormatter(system: system, locale: locale)
        // A ratio of speeds, never of paces
        let amounts = input.rows.map { row -> Double? in
            guard let value = row.value, value.isValidValue() else { return nil }
            guard value.unit.betterIsMin() else { return value.value }
            guard value.value > 0 else { return nil }
            return value.unit.reference.map { value.convert(to: $0).value } ?? 1 / value.value
        }
        let largest = amounts.compactMap { $0 }.max() ?? 0
        return NumberLapsModel(title: input.title, rows: input.rows.enumerated().map { index, row in
            NumberLapsModel.Row(id: index, title: row.title, value: row.value.flatMap { formatter.format($0) },
                                relative: amounts[index].flatMap { largest > 0 ? min(1, max(0, $0 / largest)) : nil })
        })
    }

    private func string(_ key: String) -> String {
        L10n.string(key, bundle: L10n.bundle(for: locale))
    }

    private func dateFormatter(_ template: String) -> DateFormatter {
        let rv = DateFormatter()
        rv.locale = locale
        rv.calendar = calendar
        rv.timeZone = calendar.timeZone
        rv.setLocalizedDateFormatFromTemplate(template)
        return rv
    }
}
