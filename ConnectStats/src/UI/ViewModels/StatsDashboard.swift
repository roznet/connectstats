//  MIT License
//
//  Created on 03/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils
import RZUtilsSwift
import RZUnits
import RZColumns
import RZChartSpec

// MARK: - Inputs (read from the legacy engine by `StatsSource`)

/// The values the stats screen shows per bucket, one legacy field each.
enum StatsMetric: String, CaseIterable, Sendable {
    case distance, duration, elevation, speed, heartRate, power, cadence

    var flag: gcFieldFlag {
        switch self {
        case .distance: return .sumDistance
        case .duration: return .sumDuration
        case .elevation: return .altitudeMeters
        case .speed: return .weightedMeanSpeed
        case .heartRate: return .weightedMeanHeartRate
        case .power: return .power
        case .cadence: return .cadence
        }
    }

    /// Totals add up; the others are averages (speed rebuilt from distance and time, power
    /// weighted by time, the rest by count, as `GCHistoryAggregatedDataHolder` decides).
    var isTotal: Bool { self == .distance || self == .duration || self == .elevation }
}

/// One field of one bucket. `nil` is missing, never 0.
struct StatsMetricValues {
    /// The sum for a total, else the preferred average.
    var main: GCNumberWithUnit?
    var max: GCNumberWithUnit?
    var min: GCNumberWithUnit?
    /// Activities with a value for the field.
    var count: Int = 0
}

/// One bucket (a week, a month, a year) of `GCHistoryAggregatedStats`.
struct StatsBucket {
    var start: Date
    /// Activities in the bucket (count of the duration field: every activity has one).
    var count: Int
    var values: [StatsMetric: StatsMetricValues] = [:]

    func main(_ metric: StatsMetric) -> GCNumberWithUnit? {
        guard let number = values[metric]?.main, number.value.isFinite else { return nil }
        return number
    }
}

/// Day by day totals of the current and the previous period, for the trend chart.
struct StatsTrendInput {
    /// Distance, or duration for a sport with no distance.
    var metric: StatsMetric
    var unit: GCUnit
    /// Index = day of the period, from 0.
    var current: [Double]
    var previous: [Double]
    /// Days elapsed in the current period, today included.
    var elapsedDays: Int
}

/// The all-time best of a field and where it is on its curve, to find the activity later.
struct StatsBestEffortKey: Hashable, Sendable {
    let flag: gcFieldFlag
    let typeKey: String
    /// Distance in meters or duration in seconds, as on the best rolling curve.
    let x: Double
}

enum StatsRecordKind: Hashable, Sendable {
    case longestDistance, longestDuration, mostElevation
    case bestEffort(StatsBestEffortKey)
}

struct StatsRecordInput {
    var kind: StatsRecordKind
    /// "5 km", "20 min" for a best effort; the builder names the others.
    var label: String?
    var value: GCNumberWithUnit
    /// A pace or speed shown after the value (best efforts over a distance).
    var secondary: GCNumberWithUnit?
    var activityId: String?
    var date: Date?
}

struct StatsDashboardInput {
    var period: StatsControls.Period
    var typeName: String?
    /// Any order, may have gaps: the builder fills empty buckets.
    var buckets: [StatsBucket]
    /// Start of the first bucket to show (`nil` = from the first bucket with data).
    var lookbackStart: Date?
    /// The calendar period containing now, to now, and the previous one to the same point.
    var current: PeriodTotals
    var previous: PeriodTotals
    var currentStart: Date
    var trend: StatsTrendInput?
    var records: [StatsRecordInput]
}

// MARK: - Model

struct StatsTile: Hashable, Identifiable, Sendable {
    let id: String
    let caption: String
    let value: FormattedMetric
    /// "+12% vs last week", or nil when there is nothing to compare with.
    let delta: String?
    /// The delta is an improvement (more distance); nil when no delta.
    let deltaIsUp: Bool?
}

struct StatsRecord: Hashable, Identifiable, Sendable {
    let id: String
    let title: String
    let value: String
    /// Date, or "Tap to find the activity" for a best effort.
    let detail: String
    let activityId: String?
    let bestEffort: StatsBestEffortKey?
}

struct StatsDashboardModel {
    let title: String
    let subtitle: String
    let tiles: [StatsTile]
    let barsTitle: String
    /// Distance, or duration for a sport with no distance: what the cumulative graph shows.
    let barsMetric: StatsMetric
    let bars: ChartSpec?
    /// The bars with an activity, which open their period.
    let columns: [ChartColumn]
    let peak: String?
    let trendTitle: String
    /// What the trend adds up, over time on its field's screen.
    let trendMetric: StatsMetric?
    let trend: ChartSpec?
    let records: [StatsRecord]
    let isEmpty: Bool
}

// MARK: - Builder

/// Pure `(inputs, unit system, locale, calendar) -> StatsDashboardModel`. Computes no
/// statistic: the buckets and totals come from the legacy aggregation, the builder only
/// fills empty buckets, accumulates the trend and formats.
struct StatsDashboardBuilder {
    let system: gcUnitSystem
    let locale: Locale
    let calendar: Calendar

    enum Palette {
        static let bars = 0
        static let peak = 2
        static let current = 0
        static let previous = 3
    }

    private var bundle: Bundle { L10n.bundle(for: locale) }
    private func s(_ key: String) -> String { L10n.string(key, bundle: bundle) }

    func model(_ input: StatsDashboardInput) -> StatsDashboardModel {
        let formatter = MetricFormatter(system: system, locale: locale)
        let periodKey = input.period == .all ? StatsControls.Period.year.rawValue : input.period.rawValue
        let title = s("ui.stats.this.\(periodKey)")

        var subtitleParts: [String] = []
        if let typeName = input.typeName {
            subtitleParts.append(typeName)
        }
        if input.current.count > 0 {
            let format = s(input.current.count == 1 ? "ui.summary.count.one" : "ui.summary.count.other")
            subtitleParts.append(String(format: format, locale: locale, input.current.count))
        } else {
            subtitleParts.append(s("ui.stats.empty.\(periodKey)"))
        }

        let tiles = self.tiles(current: input.current, previous: input.previous, periodKey: periodKey,
                               formatter: formatter)
        let buckets = StatsDashboardBuilder.filled(input.buckets, component: component(input.period),
                                                   from: input.lookbackStart, through: input.currentStart,
                                                   calendar: calendar)
        let barMetric: StatsMetric = buckets.contains { ($0.main(.distance)?.value ?? 0) > 0 } ? .distance : .duration
        let bars = barsSpec(buckets, metric: barMetric, period: input.period)
        let trend = input.trend.flatMap { trendSpec($0, period: input.period) }

        return StatsDashboardModel(
            title: title,
            subtitle: subtitleParts.joined(separator: " · "),
            tiles: tiles,
            barsTitle: s("ui.stats.bars.\(barMetric.rawValue).\(periodKey)"),
            barsMetric: barMetric,
            bars: bars?.spec,
            columns: bars == nil ? [] : columns(buckets, metric: barMetric, period: input.period, formatter: formatter),
            peak: bars?.peak.map { peakText($0, period: input.period, formatter: formatter) },
            trendTitle: s("ui.stats.trend.\(input.trend?.metric.rawValue ?? StatsMetric.distance.rawValue).\(periodKey)"),
            trendMetric: input.trend?.metric,
            trend: trend,
            records: records(input.records, formatter: formatter),
            isEmpty: buckets.allSatisfy { $0.count == 0 } && input.current.count == 0)
    }

    // MARK: Tiles

    private func tiles(current: PeriodTotals, previous: PeriodTotals, periodKey: String,
                       formatter: MetricFormatter) -> [StatsTile] {
        let parts: [(String, String, GCNumberWithUnit?, GCNumberWithUnit?)] = [
            ("distance", s("ui.metric.distance"), current.distance, previous.distance),
            ("duration", s("ui.metric.duration"), current.duration, previous.duration),
            ("elevation", s("ui.metric.elevation"), current.elevationGain, previous.elevationGain),
        ]
        return parts.compactMap { id, caption, value, before in
            // Missing or 0 is absent, never a 0 tile (same rule as the detail KPIs).
            guard let value, value.value.isFinite, value.value > 0, let text = formatter.format(value) else {
                return nil
            }
            let change = StatsDashboardBuilder.percentChange(value, before)
            let delta = change.map {
                String(format: s("ui.stats.delta.\(periodKey)"), locale: locale, StatsDashboardBuilder.signedPercent($0, locale: locale))
            }
            return StatsTile(id: id, caption: caption, value: text, delta: delta, deltaIsUp: change.map { $0 >= 0 })
        }
    }

    /// Change in percent from `before` to `value`. `nil` when there is nothing to compare
    /// with: a previous period with no value is not a +100%.
    static func percentChange(_ value: GCNumberWithUnit, _ before: GCNumberWithUnit?) -> Double? {
        guard let before, before.value.isFinite, before.value > 0 else { return nil }
        let other = before.unit.key == value.unit.key ? before.value : before.convert(to: value.unit).value
        guard other.isFinite, other > 0 else { return nil }
        return (value.value / other - 1) * 100
    }

    /// "+12 %", "-3 %", "0 %" in the locale's percent format. Below half a percent is 0,
    /// without a sign: a "-0 %" reads as a change.
    static func signedPercent(_ value: Double, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .percent
        formatter.maximumFractionDigits = 0
        let shown = abs(value) < 0.5 ? 0 : value
        if shown > 0 {
            formatter.positivePrefix = formatter.plusSign
        }
        return formatter.string(from: NSNumber(value: shown / 100)) ?? "\(Int(shown.rounded()))%"
    }

    // MARK: Buckets

    func component(_ period: StatsControls.Period) -> Calendar.Component {
        switch period {
        case .week: return .weekOfYear
        case .month: return .month
        case .year, .all: return .year
        }
    }

    /// Buckets in date order with the empty ones added: from `from` (or the first bucket)
    /// through the bucket starting at `through`. A bucket with no activity is a real 0
    /// (nothing done that week), not missing. Rolling buckets keep their anchor, since
    /// every step is one unit from the first start.
    static func filled(_ buckets: [StatsBucket], component: Calendar.Component, from: Date?, through: Date,
                       calendar: Calendar) -> [StatsBucket] {
        let sorted = buckets.sorted { $0.start < $1.start }
        guard let oldest = sorted.first?.start, var newest = sorted.last?.start else { return [] }
        let byStart = Dictionary(sorted.map { ($0.start, $0) }, uniquingKeysWith: { first, _ in first })
        // The latest buckets may be empty: step on to the one starting at or before `through`.
        var steps = 0
        while let next = calendar.date(byAdding: component, value: 1, to: newest), next <= through, steps < 10_000 {
            newest = next
            steps += 1
        }
        let first = from ?? oldest
        var starts: [Date] = []
        var date = newest
        while date >= first, starts.count < 10_000 {
            starts.append(date)
            guard let previous = calendar.date(byAdding: component, value: -1, to: date) else { break }
            date = previous
        }
        // `date` is now the start before `first`: its bucket holds `from` when `from` is
        // not itself a bucket start.
        if from != nil, let last = starts.last, last > first {
            starts.append(date)
        }
        return starts.reversed().map { byStart[$0] ?? StatsBucket(start: $0, count: 0) }
    }

    static func bucketSeconds(_ period: StatsControls.Period) -> Double {
        switch period {
        case .week: return 7 * 86_400
        case .month: return 30.44 * 86_400
        case .year, .all: return 365.25 * 86_400
        }
    }

    /// Bars of one total per bucket, the peak drawn on top in the accent colour.
    private func barsSpec(_ buckets: [StatsBucket], metric: StatsMetric,
                          period: StatsControls.Period) -> (spec: ChartSpec, peak: (StatsBucket, GCNumberWithUnit)?)? {
        guard let unit = buckets.lazy.compactMap({ $0.main(metric)?.unit }).first else { return nil }
        let width = StatsDashboardBuilder.bucketSeconds(period)
        // Bars sit in the middle of their bucket.
        let x = buckets.map { Optional($0.start.timeIntervalSince1970 + width / 2) }
        let y = buckets.map { bucket -> Double? in
            guard let number = bucket.main(metric) else { return bucket.count == 0 ? 0 : nil }
            return number.unit.key == unit.key ? number.value : number.convert(to: unit).value
        }
        let xSpec = FieldSpec(key: "date", unit: UnitKey(rawValue: "second"))
        let ySpec = FieldSpec(key: metric.rawValue, unit: unit.unitKey)
        var series = [SeriesSpec(id: "bars", name: metric.rawValue, mark: .bar,
                                 x: NumericColumn(spec: xSpec, values: x), y: NumericColumn(spec: ySpec, values: y),
                                 colorIndex: Palette.bars, barWidth: width)]
        var peak: (StatsBucket, GCNumberWithUnit)?
        if let index = y.indices.max(by: { (y[$0] ?? -.infinity) < (y[$1] ?? -.infinity) }),
           let top = y[index], top > 0, let number = buckets[index].main(metric) {
            peak = (buckets[index], number)
            series.append(SeriesSpec(id: "peak", name: "peak", mark: .bar,
                                     x: NumericColumn(spec: xSpec, values: [x[index]]),
                                     y: NumericColumn(spec: ySpec, values: [top]),
                                     colorIndex: Palette.peak, role: .highlight, barWidth: width))
        }
        var axis = TrackChartSpecBuilder.axis(unit, label: s("ui.metric.\(metric.rawValue)"))
        axis.reversed = false
        axis.includesZero = true
        let spec = ChartSpec(title: metric.rawValue,
                             x: AxisSpec(label: "", unit: UnitKey(rawValue: "second"), unitLabel: "",
                                         format: .date(unit: dateUnit(period))),
                             y: [axis], series: series)
        return (spec, peak)
    }

    /// Where `barsSpec` draws the bar of each bucket with an activity.
    private func columns(_ buckets: [StatsBucket], metric: StatsMetric, period: StatsControls.Period,
                         formatter: MetricFormatter) -> [ChartColumn] {
        let width = StatsDashboardBuilder.bucketSeconds(period)
        return buckets.enumerated().compactMap { index, bucket in
            guard bucket.count > 0 else { return nil }
            let from = bucket.start.timeIntervalSince1970
            let value = bucket.main(metric).flatMap { formatter.format($0)?.text }
            return ChartColumn(id: index, from: from, to: from + width, start: bucket.start,
                               label: [bucketLabel(bucket.start, period: period), value].compactMap { $0 }.joined(separator: ", "))
        }
    }

    /// The bars of the Calendar view: the same chart as the dashboard, over the lookback.
    func periodChart(_ buckets: [StatsBucket], period: StatsControls.Period, from: Date?,
                     through: Date) -> ChartSpec? {
        let filled = StatsDashboardBuilder.filled(buckets, component: component(period), from: from,
                                                  through: through, calendar: calendar)
        let metric: StatsMetric = filled.contains { ($0.main(.distance)?.value ?? 0) > 0 } ? .distance : .duration
        return barsSpec(filled, metric: metric, period: period)?.spec
    }

    func dateUnit(_ period: StatsControls.Period) -> AxisSpec.DateUnit {
        switch period {
        case .week: return .week
        case .month: return .month
        case .year, .all: return .year
        }
    }

    private func peakText(_ peak: (StatsBucket, GCNumberWithUnit), period: StatsControls.Period,
                          formatter: MetricFormatter) -> String {
        let value = formatter.format(peak.1)?.text ?? ""
        return String(format: s("ui.stats.peak"), locale: locale, value, bucketLabel(peak.0.start, period: period))
    }

    /// "3 Nov", "Nov 2026", "2026".
    func bucketLabel(_ date: Date, period: StatsControls.Period) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        let template: String
        switch period {
        case .week: template = "dMMMy"
        case .month: template = "MMMy"
        case .year, .all: template = "y"
        }
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }

    // MARK: Trend

    /// Cumulative total by day: this period up to today, the previous one in full behind it.
    private func trendSpec(_ trend: StatsTrendInput, period: StatsControls.Period) -> ChartSpec? {
        func cumulative(_ days: [Double]) -> [Double?] {
            var total = 0.0
            return days.map { value in
                total += value.isFinite ? value : 0
                return total
            }
        }
        let current = Array(cumulative(trend.current).prefix(max(trend.elapsedDays, 0)))
        let previous = cumulative(trend.previous)
        guard current.contains(where: { ($0 ?? 0) > 0 }) || previous.contains(where: { ($0 ?? 0) > 0 }) else {
            return nil
        }
        let xSpec = FieldSpec(key: "day", unit: UnitKey(rawValue: "dimensionless"))
        let ySpec = FieldSpec(key: trend.metric.rawValue, unit: trend.unit.unitKey)
        func column(_ count: Int) -> NumericColumn {
            NumericColumn(spec: xSpec, values: (0..<count).map { Optional(Double($0 + 1)) })
        }
        var series: [SeriesSpec] = []
        if !previous.isEmpty {
            series.append(SeriesSpec(id: "previous", name: s("ui.stats.previous.\(period.rawValue)"), mark: .line,
                                     x: column(previous.count), y: NumericColumn(spec: ySpec, values: previous),
                                     colorIndex: Palette.previous, role: .compare))
        }
        if !current.isEmpty {
            series.append(SeriesSpec(id: "current", name: s("ui.stats.this.\(period.rawValue)"), mark: .line,
                                     x: column(current.count), y: NumericColumn(spec: ySpec, values: current),
                                     colorIndex: Palette.current, role: .highlight))
        }
        var axis = TrackChartSpecBuilder.axis(trend.unit, label: s("ui.metric.\(trend.metric.rawValue)"))
        axis.reversed = false
        axis.includesZero = true
        return ChartSpec(title: trend.metric.rawValue,
                         x: AxisSpec(label: s("ui.stats.day"), unit: UnitKey(rawValue: "dimensionless"), unitLabel: ""),
                         y: [axis], series: series)
    }

    // MARK: Records

    private func records(_ inputs: [StatsRecordInput], formatter: MetricFormatter) -> [StatsRecord] {
        let dateFormatter = DateFormatter()
        dateFormatter.locale = locale
        dateFormatter.calendar = calendar
        dateFormatter.timeZone = calendar.timeZone
        dateFormatter.setLocalizedDateFormatFromTemplate("dMMMy")
        return inputs.compactMap { input in
            guard input.value.value.isFinite, input.value.value > 0, let value = formatter.format(input.value) else {
                return nil
            }
            var text = value.text
            if let secondary = input.secondary, let more = formatter.format(secondary) {
                text += " · \(more.text)"
            }
            let title: String
            var bestEffort: StatsBestEffortKey?
            switch input.kind {
            case .longestDistance: title = s("ui.stats.record.distance")
            case .longestDuration: title = s("ui.stats.record.duration")
            case .mostElevation: title = s("ui.stats.record.elevation")
            case .bestEffort(let key):
                title = input.label ?? ""
                bestEffort = key
            }
            let detail = input.date.map { dateFormatter.string(from: $0) } ?? s("ui.stats.record.find")
            let id: String
            switch input.kind {
            case .bestEffort(let key): id = "best-\(key.flag.rawValue)-\(key.x)"
            default: id = title
            }
            return StatsRecord(id: id, title: title, value: text, detail: detail,
                               activityId: input.activityId, bestEffort: bestEffort)
        }
    }
}
