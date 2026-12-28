//  MIT License
//
//  Created on 04/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils
import RZUnits
import RZColumns
import RZChartSpec

// MARK: - Inputs (read from the legacy engine by `StatsAnalysesSource`)

/// The four analyses of the legacy summary page (`GC_SUMMARY_*`), in its order.
enum StatsAnalysisKind: String, CaseIterable, Sendable {
    case cumulative, performance, bestRolling, derivedHistory
}

/// One line of an analysis, in display units. x is seconds since 1970 for a date axis,
/// else seconds or a distance (best rolling).
struct StatsAnalysisLine {
    var x: [Double]
    var y: [Double]
    /// The calendar bucket of a cumulative line.
    var start: Date?
    /// The legacy legend ("Fitness", "CP 01:00").
    var label: String?
    /// The short term companion of a derived history line, or the "Fatigue" line.
    var secondary = false
}

struct StatsCumulativeInput {
    var metric: StatsMetric
    var unit: GCUnit
    /// `.year`, or `.month` under a year of data; the full screen also offers
    /// `.weekOfYear`.
    var component: Calendar.Component
    /// Newest first; x is seconds since the start of the line's bucket.
    var lines: [StatsAnalysisLine]
}

struct StatsPerformanceInput {
    var fitness: StatsAnalysisLine
    var fatigue: StatsAnalysisLine
    /// The highest Fatigue of all the history of the sport, shown or not: 100 on the graph,
    /// so that a day reads the same with every lookback.
    var highestFatigue: Double
    /// Days from the first activity to today, and those of the long term average: Fitness is
    /// still building up while there are fewer.
    var historyDays = Int.max
    var longTermDays = 0
    /// Activities shown that lack one of the two fields of the load: they count as rest.
    var withoutLoad = 0
}

/// A best rolling curve of one period. The card shows the first four; the full screen
/// can add all time.
enum StatsBestRollingPeriod: String, CaseIterable, Sendable {
    case month, previousMonth, year, previousYear, allTime
}

/// A field with best rolling curves, for the card's menu.
struct StatsAnalysisFieldChoice: Hashable, Identifiable, Sendable {
    var id: String { key }
    let key: String
    let name: String
}

struct StatsBestRollingInput {
    var field: StatsAnalysisFieldChoice
    /// Power: the legacy graph has a log x (`CONFIG_POWER_CURVE_LOG_SCALE`).
    var isPower: Bool
    /// x is a distance (speed curves), else a duration in seconds.
    var xUnit: GCUnit
    var unit: GCUnit
    /// The month shown, its previous month, its year and the previous year.
    var month: Date
    var curves: [StatsBestRollingPeriod: StatsAnalysisLine]
    /// x as shown per x as stored (meters or seconds): the km or mile of a meter.
    var xScale: Double = 1
}

struct StatsDerivedHistoryInput {
    var title: String
    var unit: GCUnit
    /// Long term then short term, per point.
    var lines: [StatsAnalysisLine]
}

/// Everything the cards need. A nil analysis has no data ("Not enough points").
struct StatsAnalysesInput {
    var cumulative: StatsCumulativeInput?
    var performance: StatsPerformanceInput?
    var bestRolling: StatsBestRollingInput?
    var derivedHistory: StatsDerivedHistoryInput?
    var bestRollingFields: [StatsAnalysisFieldChoice] = []
}

// MARK: - Model

struct StatsLegendItem: Hashable, Identifiable, Sendable {
    var id: String { name }
    let name: String
    let colorIndex: Int
    /// Drawn in the secondary colour (a comparison line).
    let dimmed: Bool
}

struct StatsAnalysisCard: Identifiable {
    var id: StatsAnalysisKind { kind }
    let kind: StatsAnalysisKind
    let title: String
    let spec: ChartSpec?
    let legend: [StatsLegendItem]
    /// Shown instead of the chart when `spec` is nil.
    let empty: String
    /// Under the chart: Fitness still building up.
    var note: String?
}

struct StatsAnalysesModel {
    let cards: [StatsAnalysisCard]
    let bestRollingFields: [StatsAnalysisFieldChoice]
    /// The field the best rolling card shows (the first one when none was chosen).
    let bestRollingKey: String?

    func card(_ kind: StatsAnalysisKind) -> StatsAnalysisCard? {
        cards.first { $0.kind == kind }
    }
}

/// The fields the cumulative card cycles, as the legacy summary.
enum StatsCumulativeChoice {
    static let metrics: [StatsMetric] = [.distance, .duration, .elevation]
}

// MARK: - Builder

/// Pure `(inputs, locale, calendar) -> StatsAnalysesModel`: the cards of the summary,
/// drawn as the legacy summary graphs. Computes no statistic.
struct StatsAnalysesBuilder {
    let locale: Locale
    let calendar: Calendar

    /// Indexes in `StatsStyle.style.palette` (`TrackGraphStyle`).
    enum Palette {
        static let main = 0
        static let second = 1
        static let third = 2
        /// chart1, chart2, chart3, then the sport colours: lines of earlier years.
        static let lines = [0, 6, 7, 8, 9, 10]
        /// The all-time best rolling curve of the full screen.
        static let allTime = 8
    }

    /// Lines the cumulative card shows, as the legacy graph.
    static let cumulativeLines = 6

    private var bundle: Bundle { L10n.bundle(for: locale) }
    private func s(_ key: String) -> String { L10n.string(key, bundle: bundle) }

    func model(_ input: StatsAnalysesInput, now: Date, bestRollingKey: String?) -> StatsAnalysesModel {
        let empty = s("Not enough points")
        var cards: [StatsAnalysisCard] = []

        if let cumulative = input.cumulative, let built = cumulativeSpec(cumulative, now: now) {
            cards.append(StatsAnalysisCard(kind: .cumulative, title: cumulativeTitle(cumulative.metric),
                                           spec: built.spec, legend: built.legend, empty: empty))
        } else {
            cards.append(StatsAnalysisCard(kind: .cumulative, title: cumulativeTitle(input.cumulative?.metric ?? .distance),
                                           spec: nil, legend: [], empty: empty))
        }

        let performanceTitle = s("ui.stats.analysis.performance")
        if let performance = input.performance, let built = performanceSpec(performance) {
            cards.append(StatsAnalysisCard(kind: .performance, title: performanceTitle, spec: built.spec,
                                           legend: built.legend, empty: empty, note: buildingUpNote(performance)))
        } else {
            cards.append(StatsAnalysisCard(kind: .performance, title: performanceTitle, spec: nil, legend: [],
                                           empty: empty))
        }

        let bestTitle = input.bestRolling.map { String(format: s("Best %@"), locale: locale, $0.field.name) }
            ?? s("ui.stats.analysis.bestRolling")
        if let best = input.bestRolling, let built = bestRollingSpec(best) {
            cards.append(StatsAnalysisCard(kind: .bestRolling, title: bestTitle, spec: built.spec,
                                           legend: built.legend, empty: empty))
        } else {
            cards.append(StatsAnalysisCard(kind: .bestRolling, title: bestTitle, spec: nil, legend: [], empty: empty))
        }

        let historyTitle = input.derivedHistory?.title ?? s("ui.stats.analysis.derivedHistory")
        if let history = input.derivedHistory, let built = derivedHistorySpec(history) {
            cards.append(StatsAnalysisCard(kind: .derivedHistory, title: historyTitle, spec: built.spec,
                                           legend: built.legend, empty: empty))
        } else {
            cards.append(StatsAnalysisCard(kind: .derivedHistory, title: historyTitle, spec: nil, legend: [],
                                           empty: empty))
        }

        return StatsAnalysesModel(cards: cards, bestRollingFields: input.bestRollingFields,
                                  bestRollingKey: input.bestRolling?.field.key ?? bestRollingKey)
    }

    func cumulativeTitle(_ metric: StatsMetric) -> String {
        s("ui.stats.analysis.cumulative.\(metric.rawValue)")
    }

    // MARK: Cumulative

    /// Each year (or month) accumulated from its start, laid over the current one so they
    /// compare at the same date: the newest six, and the best older one when it ends above
    /// all of them, as the legacy graph.
    func cumulativeSpec(_ input: StatsCumulativeInput, now: Date,
                        maxLines: Int = StatsAnalysesBuilder.cumulativeLines) -> (spec: ChartSpec, legend: [StatsLegendItem])? {
        let lines = input.lines.filter { !$0.x.isEmpty && $0.start != nil }
        guard !lines.isEmpty else { return nil }
        let origin = calendar.dateInterval(of: input.component, for: now)?.start ?? now
        let base = origin.timeIntervalSince1970
        let xSpec = FieldSpec(key: "date", unit: UnitKey(rawValue: "second"))
        let ySpec = FieldSpec(key: input.metric.rawValue, unit: input.unit.unitKey)

        let shown = Array(lines.prefix(max(1, maxLines)))
        // The best of the older lines, if it ends above every one shown.
        let shownBest = shown.compactMap { $0.y.last }.max() ?? -.infinity
        let best = lines.dropFirst(shown.count).max { ($0.y.last ?? -.infinity) < ($1.y.last ?? -.infinity) }
            .flatMap { ($0.y.last ?? -.infinity) > shownBest ? $0 : nil }

        func makeSeries(_ line: StatsAnalysisLine, id: String, colorIndex: Int, role: SeriesSpec.Role) -> SeriesSpec {
            var points = zip(line.x, line.y).filter { $0.0.isFinite && $0.1.isFinite }
            points.sort { $0.0 < $1.0 }
            return SeriesSpec(id: id, name: id, mark: .line,
                              x: NumericColumn(spec: xSpec, values: points.map { Optional(base + $0.0) }),
                              y: NumericColumn(spec: ySpec, values: points.map { Optional($0.1) }),
                              colorIndex: colorIndex, role: role)
        }

        var series: [SeriesSpec] = []
        var legend: [StatsLegendItem] = []
        if let best, let start = best.start {
            series.append(makeSeries(best, id: "best", colorIndex: Palette.main, role: .compare))
            legend.append(StatsLegendItem(name: String(format: s("ui.stats.analysis.best"), locale: locale,
                                                      bucketLabel(start, input.component)),
                                          colorIndex: Palette.main, dimmed: true))
        }
        // Oldest first, so the newest is drawn on top.
        for (index, line) in shown.enumerated().reversed() {
            guard let start = line.start else { continue }
            let color = Palette.lines[index % Palette.lines.count]
            series.append(makeSeries(line, id: "line\(index)", colorIndex: color, role: index == 0 ? .highlight : .main))
            let label = bucketLabel(start, input.component)
            legend.append(StatsLegendItem(name: index == 0 ? String(format: s("ui.stats.analysis.last"), locale: locale, label) : label,
                                          colorIndex: color, dimmed: false))
        }
        var axis = TrackChartSpecBuilder.axis(input.unit, label: s("ui.metric.\(input.metric.rawValue)"))
        axis.reversed = false
        axis.includesZero = true
        let spec = ChartSpec(title: input.metric.rawValue,
                             x: AxisSpec(label: "", unit: UnitKey(rawValue: "second"), unitLabel: "",
                                         format: .date(unit: cumulativeTicks(input.component))),
                             y: [axis], series: series)
        // Newest first in the legend.
        return (spec, legend.reversed())
    }

    /// Ticks of a cumulative x within one bucket: weeks of a month, days of a week.
    func cumulativeTicks(_ component: Calendar.Component) -> AxisSpec.DateUnit {
        switch component {
        case .month: return .week
        case .weekOfYear: return .day
        default: return .month
        }
    }

    /// "2026", "Nov 2026", and the first day of a week "3 Nov 2026".
    func bucketLabel(_ date: Date, _ component: Calendar.Component) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        let template: String
        switch component {
        case .month: template = "MMMy"
        case .weekOfYear: template = "dMMMy"
        default: template = "y"
        }
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }

    // MARK: Performance

    /// "Fitness is still building up", with less history than its average needs.
    func buildingUpNote(_ input: StatsPerformanceInput) -> String? {
        guard input.historyDays < input.longTermDays else { return nil }
        return String(format: s("ui.stats.performance.building"), locale: locale, input.historyDays, input.longTermDays)
    }

    /// Long term ("Fitness") and short term ("Fatigue") from 0 to 100, the highest Fatigue
    /// of the user's history of the sport. A relative index, not a unit.
    func performanceSpec(_ input: StatsPerformanceInput) -> (spec: ChartSpec, legend: [StatsLegendItem])? {
        let top = input.highestFatigue
        guard top > 0, input.fitness.x.count > 1 else { return nil }
        let xSpec = FieldSpec(key: "date", unit: UnitKey(rawValue: "second"))
        let ySpec = FieldSpec(key: "performance", unit: UnitKey(rawValue: "dimensionless"))
        func makeSeries(_ line: StatsAnalysisLine, id: String, colorIndex: Int, role: SeriesSpec.Role) -> SeriesSpec {
            let points = zip(line.x, line.y).filter { $0.0.isFinite && $0.1.isFinite }
            return SeriesSpec(id: id, name: line.label ?? id, mark: .line,
                              x: NumericColumn(spec: xSpec, values: points.map { Optional($0.0) }),
                              y: NumericColumn(spec: ySpec, values: points.map { Optional($0.1 / top * 100) }),
                              colorIndex: colorIndex, role: role)
        }
        let series = [
            makeSeries(input.fatigue, id: "fatigue", colorIndex: Palette.second, role: .main),
            makeSeries(input.fitness, id: "fitness", colorIndex: Palette.main, role: .highlight),
        ]
        let legend = [
            StatsLegendItem(name: input.fitness.label ?? s("Fitness"), colorIndex: Palette.main, dimmed: false),
            StatsLegendItem(name: input.fatigue.label ?? s("Fatigue"), colorIndex: Palette.second, dimmed: false),
        ]
        let spec = ChartSpec(title: "performance",
                             x: AxisSpec(label: "", unit: UnitKey(rawValue: "second"), unitLabel: "",
                                         format: .date(unit: .month)),
                             y: [AxisSpec(label: "", unit: UnitKey(rawValue: "dimensionless"), unitLabel: "",
                                          includesZero: true)],
                             series: series)
        return (spec, legend)
    }

    // MARK: Best rolling

    /// The month, previous month, year and previous year curves, as the legacy graph: the
    /// year behind in the secondary colour, the month on top. Speed is in the field's
    /// display unit (pace for running), from 400 m.
    /// - Parameters:
    ///   - logX: power on a log x when nil (the legacy default); the full screen can set it.
    ///   - shown: the curves drawn (all those in the input when nil).
    func bestRollingSpec(_ input: StatsBestRollingInput, logX: Bool? = nil,
                         shown: Set<StatsBestRollingPeriod>? = nil) -> (spec: ChartSpec, legend: [StatsLegendItem])? {
        let xSpec = FieldSpec(key: "x", unit: input.xUnit.unitKey)
        let ySpec = FieldSpec(key: input.field.key, unit: input.unit.unitKey, zeroIsMissing: input.unit.betterIsMin())
        let monthLabel = bucketLabel(input.month, .month)
        let previousMonth = calendar.date(byAdding: .month, value: -1, to: input.month) ?? input.month
        let previousYear = calendar.date(byAdding: .year, value: -1, to: input.month) ?? input.month
        struct Style {
            let period: StatsBestRollingPeriod
            let name: String
            let color: Int
            let role: SeriesSpec.Role
        }
        // Drawn first to last: all time and the year behind, the month on top.
        let styles = [
            Style(period: .allTime, name: s("ui.stats.analysis.allTime"), color: Palette.allTime, role: .main),
            Style(period: .year, name: bucketLabel(input.month, .year), color: Palette.main, role: .compare),
            Style(period: .previousYear, name: bucketLabel(previousYear, .year), color: Palette.third, role: .main),
            Style(period: .previousMonth, name: bucketLabel(previousMonth, .month), color: Palette.second, role: .main),
            Style(period: .month, name: monthLabel, color: Palette.main, role: .highlight),
        ]
        var series: [SeriesSpec] = []
        var legend: [StatsLegendItem] = []
        for style in styles where shown?.contains(style.period) ?? true {
            guard let line = input.curves[style.period] else { continue }
            var points = zip(line.x, line.y).filter { $0.0.isFinite && $0.1.isFinite && $0.0 > 0 }
            if input.unit.betterIsMin() {
                points = points.filter { $0.1 > 0 }
            }
            guard !points.isEmpty else { continue }
            series.append(SeriesSpec(id: style.period.rawValue, name: style.name, mark: .line,
                                     x: NumericColumn(spec: xSpec, values: points.map { Optional($0.0) }),
                                     y: NumericColumn(spec: ySpec, values: points.map { Optional($0.1) }),
                                     colorIndex: style.color, role: style.role))
            legend.append(StatsLegendItem(name: style.name, colorIndex: style.color, dimmed: style.role == .compare))
        }
        guard !series.isEmpty else { return nil }
        let xAxis: AxisSpec
        if input.xUnit.canConvert(to: GCUnit.second()) {
            // Power on a log x, as the legacy graph (`CONFIG_POWER_CURVE_LOG_SCALE`, default on).
            xAxis = AxisSpec(label: s("ui.metric.duration"), unit: input.xUnit.unitKey, unitLabel: "",
                             format: .duration(secondsPerUnit: 1), scale: (logX ?? input.isPower) ? .log : .linear)
        } else {
            xAxis = AxisSpec(label: s("ui.metric.distance"), unit: input.xUnit.unitKey, unitLabel: input.xUnit.abbr,
                             format: .number(decimals: 1))
        }
        let yAxis = TrackChartSpecBuilder.axis(input.unit, label: input.field.name)
        let spec = ChartSpec(title: input.field.key, x: xAxis, y: [yAxis], series: series)
        // Month first in the legend, as read.
        return (spec, legend.reversed())
    }

    // MARK: Derived history

    /// The best at each point over time: long term thick, short term thin in the same colour.
    func derivedHistorySpec(_ input: StatsDerivedHistoryInput) -> (spec: ChartSpec, legend: [StatsLegendItem])? {
        let xSpec = FieldSpec(key: "date", unit: UnitKey(rawValue: "second"))
        let ySpec = FieldSpec(key: "best", unit: input.unit.unitKey, zeroIsMissing: input.unit.betterIsMin())
        var series: [SeriesSpec] = []
        var legend: [StatsLegendItem] = []
        var colors: [String: Int] = [:]
        // Short terms first, so the long terms are drawn over them.
        for line in input.lines.filter(\.secondary) + input.lines.filter({ !$0.secondary }) {
            let label = line.label ?? ""
            let color = colors[label] ?? [Palette.main, Palette.second, Palette.third][colors.count % 3]
            colors[label] = color
            var points = zip(line.x, line.y).filter { $0.0.isFinite && $0.1.isFinite }
            if input.unit.betterIsMin() {
                points = points.filter { $0.1 > 0 }
            }
            guard !points.isEmpty else { continue }
            series.append(SeriesSpec(id: "\(label)\(line.secondary ? "-short" : "")", name: label, mark: .line,
                                     x: NumericColumn(spec: xSpec, values: points.map { Optional($0.0) }),
                                     y: NumericColumn(spec: ySpec, values: points.map { Optional($0.1) }),
                                     colorIndex: color, role: line.secondary ? .main : .highlight))
            if !line.secondary {
                legend.append(StatsLegendItem(name: label, colorIndex: color, dimmed: false))
            }
        }
        guard !series.isEmpty else { return nil }
        let spec = ChartSpec(title: "derivedHistory",
                             x: AxisSpec(label: "", unit: UnitKey(rawValue: "second"), unitLabel: "",
                                         format: .date(unit: .month)),
                             y: [TrackChartSpecBuilder.axis(input.unit, label: input.title)], series: series)
        return (spec, legend)
    }
}
