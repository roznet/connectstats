//  MIT License
//
//  Created on 10/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils
import RZUnits
import RZColumns
import RZChartSpec

// MARK: - Configuration

/// What the second chart of the one-field screen shows (legacy `gcOneFieldSecondGraph`, same order).
enum OneFieldSecondGraph: String, CaseIterable, Sendable {
    case history, performance, histogram
}

/// Everything the user picks on the one-field screen (`GCStatsOneFieldConfig`): the slicing
/// controls (calendar unit, lookback, period type, comparison, bars or cumulative), the
/// field, its x and the second chart.
struct OneFieldConfig: Equatable, Sendable {
    var controls: StatsControls
    var fieldKey: String
    var xFieldKey: String?
    var secondGraph: OneFieldSecondGraph = .history

    /// As `GCStatsOneFieldConfig configFromMultiFieldConfig:`: the calendar view of the
    /// controls the Fields view had (all time becomes years), and the legacy screen's
    /// comparison in percent.
    init(fields controls: StatsControls, fieldKey: String, xFieldKey: String?) {
        var one = controls
        one.view = .calendar
        one.comparison = .percent
        self.controls = one.normalized()
        self.fieldKey = fieldKey
        self.xFieldKey = xFieldKey
    }

    func normalized() -> OneFieldConfig {
        var rv = self
        rv.controls.view = .calendar
        rv.controls = rv.controls.normalized()
        return rv
    }
}

// MARK: - Inputs (read from the legacy engine by `OneFieldSource`)

/// The field against x, in the units the legacy history holds (the global system).
struct OneFieldScatterInput {
    var xKey: String
    var xName: String
    var xUnit: GCUnit
    var unit: GCUnit
    var x: [Double]
    var y: [Double]
    /// The legacy least-squares line, at the points, sorted by x.
    var regression: (x: [Double], y: [Double])?
    /// The activity of each point. `nil` for a health measure, which has none. Empty when not known.
    var activities: [Activity?] = []

    struct Activity: Equatable {
        let id: String
        let name: String
        let date: Date
    }
}

/// The history chart: bars (one line, x the start of each period in seconds since 1970) or
/// cumulative (one line per period, newest first, x seconds since the start of its period).
/// To date: the cut lines, then the full ones as `secondary`, drawn behind.
struct OneFieldHistoryInput {
    var graph: StatsControls.Graph
    var period: StatsControls.Period
    var unit: GCUnit
    /// Bars are the sum per period; otherwise the legacy average.
    var canSum: Bool
    var lines: [StatsAnalysisLine]
}

/// Counts of the history per bucket of values (x the start of the bucket, in `unit`).
struct OneFieldHistogramInput {
    var unit: GCUnit
    var x: [Double]
    var y: [Double]
}

/// One statistic of a period row, as the legacy cell lists them.
enum OneFieldStat: String, CaseIterable, Sendable {
    case sum, avg, wvg, max, cnt, min
}

struct OneFieldPeriodInput {
    var start: Date
    /// In the legacy order: the preferred statistic, max, count, time weighted average
    /// (unless preferred), min. Only valid values other than 0, as legacy.
    var values: [(stat: OneFieldStat, value: GCNumberWithUnit)]
}

struct OneFieldInput {
    var fieldName: String
    var typeName: String
    /// Activities in the history (legacy header "%lu items").
    var count: Int = 0
    var scatter: OneFieldScatterInput?
    var history: OneFieldHistoryInput?
    var histogram: OneFieldHistogramInput?
    var performance: StatsPerformanceInput?
    /// Newest first, each compared with the one after it.
    var periods: [OneFieldPeriodInput] = []
    var xChoices: [StatsAnalysisFieldChoice] = []
}

// MARK: - Model

struct OneFieldChart {
    let spec: ChartSpec
    let legend: [StatsLegendItem]
    /// Under the chart: Fitness still building up.
    var note: String?
    /// The dots that open an activity, oldest first.
    var points: [ChartPoint] = []
}

struct OneFieldPeriodRow: Identifiable {
    var id: Date { start }
    let start: Date
    let title: String
    /// `metric` is the `OneFieldStat` raw value.
    let values: [StatsCalendarValue]
}

struct OneFieldModel {
    let title: String
    let subtitle: String
    let scatterTitle: String
    let scatter: OneFieldChart?
    let secondTitle: String
    let second: OneFieldChart?
    /// Shown instead of a chart with no data.
    let empty: String
    let periods: [OneFieldPeriodRow]
    let xChoices: [StatsAnalysisFieldChoice]
}

// MARK: - Builder

/// Pure `(input, config, units, locale, calendar) -> OneFieldModel`: the charts of the legacy
/// one-field screen as `ChartSpec`s and its period rows. Computes no statistic: every number
/// comes from the legacy engine; this places and formats them.
struct OneFieldBuilder {
    let system: gcUnitSystem
    let locale: Locale
    let calendar: Calendar

    enum Palette {
        static let main = StatsAnalysesBuilder.Palette.main
        static let second = StatsAnalysesBuilder.Palette.second
        static let lines = StatsAnalysesBuilder.Palette.lines
    }

    /// Lines the cumulative chart shows, as the legacy graph.
    static let cumulativeLines = 6

    private var bundle: Bundle { L10n.bundle(for: locale) }
    private func s(_ key: String) -> String { L10n.string(key, bundle: bundle) }
    private var periodLabels: StatsDashboardBuilder {
        StatsDashboardBuilder(system: system, locale: locale, calendar: calendar)
    }

    func model(_ input: OneFieldInput, config: OneFieldConfig, now: Date) -> OneFieldModel {
        let countText = String(format: s("ui.stats.count"), locale: locale, input.count)
        let subtitle = input.typeName.isEmpty ? countText : "\(input.typeName) · \(countText)"
        let xName = input.scatter?.xName
            ?? input.xChoices.first { $0.key == config.xFieldKey }?.name ?? ""
        let scatterTitle = xName.isEmpty ? input.fieldName
            : String(format: s("ui.stats.onefield.scatter"), locale: locale, input.fieldName, xName)

        let cards = StatsAnalysesBuilder(locale: locale, calendar: calendar)
        var second: OneFieldChart?
        let secondTitle: String
        switch config.secondGraph {
        case .history:
            secondTitle = historyTitle(input, config: config)
            second = input.history.flatMap { historyChart($0, now: now) }
        case .performance:
            secondTitle = s("ui.stats.analysis.performance")
            if let performance = input.performance,
               let built = cards.performanceSpec(performance) {
                second = OneFieldChart(spec: built.spec, legend: built.legend, note: cards.buildingUpNote(performance))
            }
        case .histogram:
            secondTitle = String(format: s("ui.stats.onefield.histogram"), locale: locale, input.fieldName)
            second = input.histogram.flatMap { histogramChart($0, name: input.fieldName) }
        }

        return OneFieldModel(title: input.fieldName, subtitle: subtitle, scatterTitle: scatterTitle,
                             scatter: input.scatter.flatMap { scatterChart($0, name: input.fieldName) },
                             secondTitle: secondTitle, second: second, empty: s("Not enough points"),
                             periods: rows(input.periods, period: config.controls.period,
                                           comparison: config.controls.comparison),
                             xChoices: input.xChoices)
    }

    private func historyTitle(_ input: OneFieldInput, config: OneFieldConfig) -> String {
        let key = config.controls.graph == .cumulative ? "ui.stats.onefield.history.cumulative"
            : (input.history?.canSum ?? true ? "ui.stats.onefield.history.total" : "ui.stats.onefield.history.average")
        let unit = s("ui.stats.period.\(config.controls.period.rawValue)").lowercased(with: locale)
        return String(format: s(key), locale: locale, input.fieldName, unit)
    }

    // MARK: Scatter

    /// Points of y against x and the legacy regression line. A pace of 0 is missing on
    /// either axis; x is never reversed (as the legacy graph), a pace y is.
    func scatterChart(_ input: OneFieldScatterInput, name: String) -> OneFieldChart? {
        let xSpec = FieldSpec(key: input.xKey, unit: input.xUnit.unitKey, zeroIsMissing: input.xUnit.betterIsMin())
        let ySpec = FieldSpec(key: "y", unit: input.unit.unitKey, zeroIsMissing: input.unit.betterIsMin())
        func isDrawn(_ x: Double, _ y: Double) -> Bool {
            x.isFinite && y.isFinite && (x > 0 || !input.xUnit.betterIsMin()) && (y > 0 || !input.unit.betterIsMin())
        }
        var points = zip(input.x, input.y).filter { isDrawn($0.0, $0.1) }
        guard !points.isEmpty else { return nil }
        points.sort { $0.0 < $1.0 }
        var series = [SeriesSpec(id: "points", name: name, mark: .point,
                                 x: NumericColumn(spec: xSpec, values: points.map { Optional($0.0) }),
                                 y: NumericColumn(spec: ySpec, values: points.map { Optional($0.1) }),
                                 colorIndex: Palette.main)]
        var legend = [StatsLegendItem(name: name, colorIndex: Palette.main, dimmed: false)]
        if let regression = input.regression, regression.x.count > 1 {
            let line = zip(regression.x, regression.y).filter { $0.0.isFinite && $0.1.isFinite }
            series.append(SeriesSpec(id: "regression", name: s("ui.stats.onefield.regression"), mark: .line,
                                     x: NumericColumn(spec: xSpec, values: line.map { Optional($0.0) }),
                                     y: NumericColumn(spec: ySpec, values: line.map { Optional($0.1) }),
                                     colorIndex: Palette.second, role: .highlight))
            legend.append(StatsLegendItem(name: s("ui.stats.onefield.regression"), colorIndex: Palette.second,
                                          dimmed: false))
        }
        var xAxis = TrackChartSpecBuilder.axis(input.xUnit, label: input.xName)
        xAxis.reversed = false
        let spec = ChartSpec(title: "\(name) x \(input.xName)", x: xAxis,
                             y: [TrackChartSpecBuilder.axis(input.unit, label: name)], series: series)
        return OneFieldChart(spec: spec, legend: legend, points: scatterPoints(input, isDrawn: isDrawn))
    }

    private func scatterPoints(_ input: OneFieldScatterInput, isDrawn: (Double, Double) -> Bool) -> [ChartPoint] {
        guard input.activities.count == input.x.count else { return [] }
        let formatter = MetricFormatter(system: system, locale: locale)
        let days = DateFormatter()
        days.locale = locale
        days.calendar = calendar
        days.timeZone = calendar.timeZone
        days.setLocalizedDateFormatFromTemplate("dMMMy")
        func text(_ value: Double, _ unit: GCUnit) -> String? {
            formatter.format(GCNumberWithUnit(unit: unit, andValue: value))?.text
        }
        return input.activities.indices.compactMap { index -> (Date, ChartPoint)? in
            guard let activity = input.activities[index], isDrawn(input.x[index], input.y[index]) else { return nil }
            let title = [days.string(from: activity.date), activity.name].filter { !$0.isEmpty }.joined(separator: " · ")
            let value = [text(input.y[index], input.unit), text(input.x[index], input.xUnit)].compactMap { $0 }.joined(separator: " · ")
            return (activity.date, ChartPoint(id: activity.id, x: input.x[index], y: input.y[index], title: title, value: value))
        }.sorted { $0.0 < $1.0 }.map(\.1)
    }

    // MARK: History

    func historyChart(_ input: OneFieldHistoryInput, now: Date) -> OneFieldChart? {
        switch input.graph {
        case .bars: return barsChart(input)
        case .cumulative: return cumulativeChart(input, now: now)
        }
    }

    /// One bar per period (the sum), or for a field that does not sum a line of the legacy
    /// average per period, broken where a period has no activity. To date: the full
    /// periods behind, in grey.
    func barsChart(_ input: OneFieldHistoryInput) -> OneFieldChart? {
        let width = StatsDashboardBuilder.bucketSeconds(input.period)
        let xSpec = FieldSpec(key: "date", unit: UnitKey(rawValue: "second"))
        let ySpec = FieldSpec(key: "y", unit: input.unit.unitKey, zeroIsMissing: input.unit.betterIsMin())
        var series: [SeriesSpec] = []
        // Full periods (to date) first: drawn behind.
        for line in input.lines.filter(\.secondary) + input.lines.filter({ !$0.secondary }) {
            var points = zip(line.x, line.y).filter { $0.0.isFinite && $0.1.isFinite }
            if input.unit.betterIsMin() {
                points = points.filter { $0.1 > 0 }
            }
            guard !points.isEmpty else { continue }
            points.sort { $0.0 < $1.0 }
            let id = line.secondary ? "full" : "main"
            let role: SeriesSpec.Role = line.secondary ? .background : .highlight
            if input.canSum {
                // Bars sit in the middle of their period.
                series.append(SeriesSpec(id: id, name: id, mark: .bar,
                                         x: NumericColumn(spec: xSpec, values: points.map { Optional($0.0 + width / 2) }),
                                         y: NumericColumn(spec: ySpec, values: points.map { Optional($0.1) }),
                                         colorIndex: Palette.main, role: role, barWidth: width))
            } else {
                let rows = broken(points, period: input.period)
                series.append(SeriesSpec(id: id, name: id, mark: .line,
                                         x: NumericColumn(spec: xSpec, values: rows.map { Optional($0.x + width / 2) }),
                                         y: NumericColumn(spec: ySpec, values: rows.map(\.y)),
                                         colorIndex: Palette.main, role: role))
                series.append(SeriesSpec(id: "\(id)-points", name: id, mark: .point,
                                         x: NumericColumn(spec: xSpec, values: points.map { Optional($0.0 + width / 2) }),
                                         y: NumericColumn(spec: ySpec, values: points.map { Optional($0.1) }),
                                         colorIndex: Palette.main, role: role))
            }
        }
        guard !series.isEmpty else { return nil }
        var axis = TrackChartSpecBuilder.axis(input.unit, label: "")
        axis.includesZero = input.canSum
        if input.canSum {
            axis.reversed = false
        }
        let spec = ChartSpec(title: "history",
                             x: AxisSpec(label: "", unit: UnitKey(rawValue: "second"), unitLabel: "",
                                         format: .date(unit: periodLabels.dateUnit(input.period))),
                             y: [axis], series: series)
        return OneFieldChart(spec: spec, legend: [])
    }

    /// Rows with a missing one at every period between two that have a value, so the line
    /// breaks where nothing was done, as the legacy step graph.
    func broken(_ points: [(Double, Double)], period: StatsControls.Period) -> [(x: Double, y: Double?)] {
        let component = periodLabels.component(period)
        var rv: [(x: Double, y: Double?)] = []
        for (index, point) in points.enumerated() {
            if index > 0 {
                let previous = Date(timeIntervalSince1970: points[index - 1].0)
                if let next = calendar.date(byAdding: component, value: 1, to: previous),
                   next.timeIntervalSince1970 < point.0 - 86_400 {
                    rv.append((next.timeIntervalSince1970, nil))
                }
            }
            rv.append((point.0, point.1))
        }
        return rv
    }

    /// Each period accumulated from its start, laid over the current one: the newest six,
    /// and the best older one when it ends better than them all (lower for a pace; legacy
    /// took the highest for every field), as the legacy graph (and the
    /// summary card, `StatsAnalysesBuilder.cumulativeSpec`). To date: the full periods
    /// behind, without a legend.
    func cumulativeChart(_ input: OneFieldHistoryInput, now: Date) -> OneFieldChart? {
        let component = periodLabels.component(input.period)
        let origin = calendar.dateInterval(of: component, for: now)?.start ?? now
        let base = origin.timeIntervalSince1970
        let xSpec = FieldSpec(key: "date", unit: UnitKey(rawValue: "second"))
        let ySpec = FieldSpec(key: "y", unit: input.unit.unitKey, zeroIsMissing: input.unit.betterIsMin())

        func makeSeries(_ line: StatsAnalysisLine, id: String, colorIndex: Int, role: SeriesSpec.Role) -> SeriesSpec {
            var points = zip(line.x, line.y).filter { $0.0.isFinite && $0.1.isFinite }
            points.sort { $0.0 < $1.0 }
            return SeriesSpec(id: id, name: id, mark: .line,
                              x: NumericColumn(spec: xSpec, values: points.map { Optional(base + $0.0) }),
                              y: NumericColumn(spec: ySpec, values: points.map { Optional($0.1) }),
                              colorIndex: colorIndex, role: role)
        }

        let lines = input.lines.filter { !$0.secondary && !$0.x.isEmpty && $0.start != nil }
        guard !lines.isEmpty else { return nil }
        let shown = Array(lines.prefix(OneFieldBuilder.cumulativeLines))
        // Best is where the line ends, in the field's direction: lowest for a lower-is-better
        // unit (pace). Legacy took the highest for every field, which for pace drew the
        // slowest period as "(best)".
        let lowerIsBetter = input.unit.betterIsMin()
        func score(_ line: StatsAnalysisLine) -> Double {
            guard let last = line.y.last, last.isFinite, !(lowerIsBetter && last <= 0) else { return -.infinity }
            return lowerIsBetter ? -last : last
        }
        let shownBest = shown.map(score).max() ?? -.infinity
        let best = lines.dropFirst(shown.count).max { score($0) < score($1) }
            .flatMap { score($0) > shownBest ? $0 : nil }

        var series: [SeriesSpec] = []
        var legend: [StatsLegendItem] = []
        let background = input.lines.filter { $0.secondary && !$0.x.isEmpty }.prefix(OneFieldBuilder.cumulativeLines)
        for (index, line) in background.enumerated() {
            series.append(makeSeries(line, id: "full\(index)", colorIndex: Palette.main, role: .background))
        }
        if let best, let start = best.start {
            series.append(makeSeries(best, id: "best", colorIndex: Palette.main, role: .compare))
            legend.append(StatsLegendItem(name: String(format: s("ui.stats.analysis.best"), locale: locale,
                                                      periodLabels.bucketLabel(start, period: input.period)),
                                          colorIndex: Palette.main, dimmed: true))
        }
        // Oldest first, so the newest is drawn on top.
        for (index, line) in shown.enumerated().reversed() {
            guard let start = line.start else { continue }
            let color = Palette.lines[index % Palette.lines.count]
            series.append(makeSeries(line, id: "line\(index)", colorIndex: color, role: index == 0 ? .highlight : .main))
            let label = periodLabels.bucketLabel(start, period: input.period)
            legend.append(StatsLegendItem(name: index == 0 ? String(format: s("ui.stats.analysis.last"), locale: locale, label) : label,
                                          colorIndex: color, dimmed: false))
        }
        var axis = TrackChartSpecBuilder.axis(input.unit, label: "")
        axis.reversed = input.canSum ? false : axis.reversed
        axis.includesZero = input.canSum
        let tick: AxisSpec.DateUnit
        switch input.period {
        case .week: tick = .day
        case .month: tick = .week
        case .year, .all: tick = .month
        }
        let spec = ChartSpec(title: "cumulative",
                             x: AxisSpec(label: "", unit: UnitKey(rawValue: "second"), unitLabel: "", format: .date(unit: tick)),
                             y: [axis], series: series)
        return OneFieldChart(spec: spec, legend: legend.reversed())
    }

    // MARK: Histogram

    /// Count of activities per bucket of values: bars as wide as a bucket, centred on it
    /// (the legacy x is where a bucket starts). x is never
    /// reversed (a pace histogram reads slow to fast, left to right, as the legacy one).
    func histogramChart(_ input: OneFieldHistogramInput, name: String) -> OneFieldChart? {
        let points = zip(input.x, input.y).filter { $0.0.isFinite && $0.1.isFinite }.sorted { $0.0 < $1.0 }
        guard points.contains(where: { $0.1 > 0 }) else { return nil }
        let width = points.count > 1 ? (points[points.count - 1].0 - points[0].0) / Double(points.count - 1) : nil
        let xSpec = FieldSpec(key: "x", unit: input.unit.unitKey)
        let ySpec = FieldSpec(key: "count", unit: UnitKey(rawValue: "dimensionless"))
        let series = [SeriesSpec(id: "histogram", name: name, mark: .bar,
                                 x: NumericColumn(spec: xSpec, values: points.map { Optional($0.0 + (width ?? 0) / 2) }),
                                 y: NumericColumn(spec: ySpec, values: points.map { Optional($0.1) }),
                                 colorIndex: Palette.main, barWidth: width)]
        var xAxis = TrackChartSpecBuilder.axis(input.unit, label: name)
        xAxis.reversed = false
        let spec = ChartSpec(title: "histogram", x: xAxis,
                             y: [AxisSpec(label: "", unit: UnitKey(rawValue: "dimensionless"), unitLabel: "",
                                          includesZero: true)],
                             series: series)
        return OneFieldChart(spec: spec, legend: [])
    }

    // MARK: Periods

    /// Newest first. Each statistic is compared with the same one of the row below, as
    /// the legacy cell (`setupAggregatedComparison`), with the rules of the Calendar view.
    func rows(_ periods: [OneFieldPeriodInput], period: StatsControls.Period,
              comparison: StatsControls.Comparison) -> [OneFieldPeriodRow] {
        let formatter = MetricFormatter(system: system, locale: locale)
        let compare = StatsCalendarBuilder(system: system, locale: locale, calendar: calendar)
        let labels = periodLabels
        return periods.enumerated().map { index, row in
            let before = index + 1 < periods.count ? periods[index + 1] : nil
            let values = row.values.compactMap { stat, number -> StatsCalendarValue? in
                guard let text = formatter.format(number)?.text else { return nil }
                let previous = before?.values.first { $0.stat == stat }?.value
                let (comparisonText, better) = compare.compare(number, previous, comparison, formatter: formatter)
                return StatsCalendarValue(metric: stat.rawValue, caption: s("ui.stats.onefield.stat.\(stat.rawValue)"),
                                          value: text, comparison: comparisonText, comparisonIsBetter: better,
                                          range: nil)
            }
            return OneFieldPeriodRow(start: row.start, title: labels.bucketLabel(row.start, period: period),
                                     values: values)
        }
    }
}
