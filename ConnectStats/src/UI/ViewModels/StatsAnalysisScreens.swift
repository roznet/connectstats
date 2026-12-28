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

// MARK: - Options (what the user picked on a full screen)

/// The lag periods of the legacy analyses (`gcLagPeriod`, `GCLagPeriod`).
enum StatsLagPeriod: Int, CaseIterable, Sendable {
    case none, day, week, twoWeeks, month, threeMonths, sixMonths, year

    var legacy: gcLagPeriod { gcLagPeriod(rawValue: UInt(rawValue)) ?? .none }

    var key: String {
        switch self {
        case .none: return "ui.stats.lag.none"
        case .day: return "ui.stats.lag.day"
        case .week: return "ui.stats.lag.week"
        case .twoWeeks: return "ui.stats.lag.twoWeeks"
        case .month: return "ui.stats.lag.month"
        case .threeMonths: return "ui.stats.lag.threeMonths"
        case .sixMonths: return "ui.stats.lag.sixMonths"
        case .year: return "ui.stats.lag.year"
        }
    }
}

/// Best rolling screen (replaces `GCStatsDerivedAnalysisViewController`).
struct StatsBestRollingScreenConfig: Equatable, Sendable {
    /// nil: the first field with curves.
    var fieldKey: String?
    /// Start of the month shown; nil: the current month, as the card.
    var month: Date?
    /// The curves overlaid: the card's four by default, all time on request.
    var shown: Set<StatsBestRollingPeriod> = [.month, .previousMonth, .year, .previousYear]
    /// Power on a log x; nil: the legacy setting (`CONFIG_POWER_CURVE_LOG_SCALE`).
    var logX: Bool?
}

/// Derived history screen (replaces `GCStatsDerivedHistoryViewController`): every option
/// of `GCStatsDerivedHistory`, with its defaults.
struct StatsDerivedHistoryScreenConfig: Equatable, Sendable {
    /// The legacy methods: long term max and short term trend, both max, both trend.
    enum Method: String, CaseIterable, Sendable {
        case maxTrend, max, trend

        /// `gcDerivedHistSmoothing` of the long and short terms: max 0, moving average 1.
        var smoothing: (long: UInt, short: UInt) {
            switch self {
            case .maxTrend: return (0, 1)
            case .max: return (0, 0)
            case .trend: return (1, 1)
            }
        }
    }

    var fieldKey: String?
    var method: Method = .maxTrend
    /// Each point minus the first one ("dCP").
    var drop = false
    var longTerm: StatsLagPeriod = .twoWeeks
    var shortTerm: StatsLagPeriod = .none
    var lookback: StatsLagPeriod = .sixMonths
    /// The x of the short and long lines, in meters or seconds; nil: the legacy defaults.
    var shortX: Double?
    var longX: Double?

    /// No lag would read nothing: the lookback starts at the last activity.
    static let lookbacks: [StatsLagPeriod] = [.month, .threeMonths, .sixMonths, .year]
}

/// Performance screen: the options of `PerformanceSource`.
struct StatsPerformanceScreenConfig: Equatable, Sendable {
    var summable: StatsMetric = .distance
    /// Multiplies the summable field per activity; nil for none.
    var scaling: StatsMetric? = .heartRate
    /// Before today; `.none` for all the history.
    var lookback = PerformanceSource.lookback
    /// Days of the exponential averages, Fitness and Fatigue.
    var longTerm = PerformanceSource.longTerm
    var shortTerm = PerformanceSource.shortTerm

    static let summables: [StatsMetric] = [.distance, .duration]
    static let scalings: [StatsMetric] = [.heartRate, .power]
    static let lookbacks: [StatsLagPeriod] = [.threeMonths, .sixMonths, .year, .none]
    static let terms = StatsAverageDays.allCases
}

/// Cumulative screen: field, calendar unit and how many periods are overlaid.
struct StatsCumulativeScreenConfig: Equatable, Sendable {
    enum Unit: String, CaseIterable, Sendable {
        /// As the card: years, months under a year of data.
        case auto, week, month, year

        var calendarUnit: NSCalendar.Unit {
            switch self {
            case .auto: return []
            case .week: return .weekOfYear
            case .month: return .month
            case .year: return .year
            }
        }
    }

    var metric: StatsMetric = .distance
    var unit: Unit = .auto
    /// Periods overlaid, newest first; 0 for all of them.
    var lines: Int = StatsAnalysesBuilder.cumulativeLines

    static let lineChoices = [3, StatsAnalysesBuilder.cumulativeLines, 0]
}

// MARK: - Inputs (read from the legacy engine by `StatsAnalysisScreensSource`)

/// An x of the derived history curves, in meters or seconds.
struct StatsXChoice: Hashable, Identifiable, Sendable {
    var id: Double { value }
    let value: Double
    let label: String
}

struct StatsBestRollingScreenInput {
    var fields: [StatsAnalysisFieldChoice] = []
    /// Months with a curve of the field, newest first.
    var months: [Date] = []
    var curves: StatsBestRollingInput?
}

struct StatsDerivedHistoryScreenInput {
    var fields: [StatsAnalysisFieldChoice] = []
    var fieldKey: String?
    var history: StatsDerivedHistoryInput?
    /// Every x the curves have, for the short and long pickers.
    var xs: [StatsXChoice] = []
    /// The short and long x used.
    var points: [StatsXChoice] = []
}

struct StatsPerformanceScreenInput {
    var performance: StatsPerformanceInput?
    /// "Distance x Heart Rate", the legacy description of what is summed.
    var description: String?
}

enum StatsAnalysisScreenInput {
    case cumulative(StatsCumulativeInput?)
    case performance(StatsPerformanceScreenInput)
    case bestRolling(StatsBestRollingScreenInput)
    case derivedHistory(StatsDerivedHistoryScreenInput)
}

// MARK: - Model

/// One value of a best rolling curve at a point, tap to open the activity that set it.
struct StatsBestRollingCell: Identifiable, Sendable {
    var id: String { period.rawValue }
    let period: StatsBestRollingPeriod
    /// nil when the curve has no value at this point: shown as a dash, never 0.
    let text: String?
    let colorIndex: Int
    let dimmed: Bool
}

/// A fixed point of the curves (a race distance, a duration) with each curve's value.
struct StatsBestRollingPointRow: Identifiable, Sendable {
    var id: Double { x }
    let label: String
    /// Meters or seconds, as the derived curves store x.
    let x: Double
    let cells: [StatsBestRollingCell]
}

struct StatsMonthChoice: Hashable, Identifiable, Sendable {
    var id: Date { date }
    let date: Date
    let label: String
}

struct StatsAnalysisScreenModel {
    let kind: StatsAnalysisKind
    let title: String
    var subtitle: String?
    let spec: ChartSpec?
    let legend: [StatsLegendItem]
    /// Shown instead of the chart when `spec` is nil.
    let empty: String
    /// For `ChartView`: x distance of the ruler, and the narrowest zoom, in x units.
    var rulerTolerance: Double = 15
    var minimumSpan: Double = 30
    /// Under the chart (performance): what to know to read the lines.
    var notes: [String] = []
    /// HRV and resting HR over the dates of the chart (performance), when there are any.
    var health: HealthStatsModel?

    // Best rolling and derived history
    var fields: [StatsAnalysisFieldChoice] = []
    var fieldKey: String?
    // Best rolling
    var months: [StatsMonthChoice] = []
    var month: Date?
    var isPower = false
    var points: [StatsBestRollingPointRow] = []
    // Derived history
    var xs: [StatsXChoice] = []
    var shortX: StatsXChoice?
    var longX: StatsXChoice?
}

// MARK: - Builder

/// Pure `(inputs, options, locale, calendar) -> StatsAnalysisScreenModel`: the full
/// screens of the four summary analyses. Uses `StatsAnalysesBuilder` for the charts, so a
/// screen draws what its card draws; computes no statistic.
struct StatsAnalysisScreenBuilder {
    let system: gcUnitSystem
    let locale: Locale
    let calendar: Calendar

    private var bundle: Bundle { L10n.bundle(for: locale) }
    private func s(_ key: String) -> String { L10n.string(key, bundle: bundle) }
    private var cards: StatsAnalysesBuilder { StatsAnalysesBuilder(locale: locale, calendar: calendar) }

    static let day = 86_400.0

    // MARK: Cumulative

    func cumulative(_ input: StatsCumulativeInput?, config: StatsCumulativeScreenConfig, now: Date) -> StatsAnalysisScreenModel {
        let title = cards.cumulativeTitle(config.metric)
        guard let input, let built = cards.cumulativeSpec(input, now: now,
                                                           maxLines: config.lines == 0 ? Int.max : config.lines) else {
            return StatsAnalysisScreenModel(kind: .cumulative, title: title, spec: nil, legend: [], empty: s("Not enough points"))
        }
        // One point per activity: the ruler reaches the nearest within a period's share.
        let span: (tolerance: Double, minimum: Double)
        switch input.component {
        case .weekOfYear: span = (Self.day / 2, Self.day)
        case .month: span = (Self.day, 3 * Self.day)
        default: span = (3 * Self.day, 14 * Self.day)
        }
        return StatsAnalysisScreenModel(kind: .cumulative, title: title, spec: built.spec, legend: built.legend,
                                        empty: s("Not enough points"), rulerTolerance: span.tolerance,
                                        minimumSpan: span.minimum)
    }

    // MARK: Performance

    func performance(_ input: StatsPerformanceScreenInput) -> StatsAnalysisScreenModel {
        let title = s("ui.stats.analysis.performance")
        guard let performance = input.performance, let built = cards.performanceSpec(performance) else {
            return StatsAnalysisScreenModel(kind: .performance, title: title, subtitle: input.description, spec: nil,
                                            legend: [], empty: s("Not enough points"))
        }
        var notes = [cards.buildingUpNote(performance)].compactMap { $0 }
        if performance.withoutLoad > 0 {
            notes.append(String(format: s("ui.stats.performance.withoutLoad"), locale: locale, performance.withoutLoad))
        }
        // Daily points.
        return StatsAnalysisScreenModel(kind: .performance, title: title, subtitle: input.description, spec: built.spec,
                                        legend: built.legend, empty: s("Not enough points"),
                                        rulerTolerance: Self.day, minimumSpan: 14 * Self.day, notes: notes)
    }

    // MARK: Best rolling

    /// Race distances for speed (meters), durations for the others (seconds).
    static let distancePoints: [(meters: Double, key: String)] = [
        (400, "ui.stats.point.400m"), (1_000, "ui.stats.point.1k"), (1_609.344, "ui.stats.point.mile"),
        (5_000, "ui.stats.point.5k"), (10_000, "ui.stats.point.10k"), (21_097.5, "ui.stats.point.half"),
        (42_195, "ui.stats.point.marathon"),
    ]
    static let durationPoints: [Double] = [5, 15, 30, 60, 120, 300, 600, 1_200, 1_800, 3_600, 7_200]

    /// Display order of the curves, in the legend and in the points table.
    static let periodOrder: [StatsBestRollingPeriod] = [.month, .previousMonth, .year, .previousYear, .allTime]

    func bestRolling(_ input: StatsBestRollingScreenInput, config: StatsBestRollingScreenConfig) -> StatsAnalysisScreenModel {
        let curves = input.curves
        let title = curves.map { String(format: s("Best %@"), locale: locale, $0.field.name) } ?? s("ui.stats.analysis.bestRolling")
        var model = StatsAnalysisScreenModel(kind: .bestRolling, title: title, spec: nil, legend: [],
                                             empty: s("Not enough points"))
        model.fields = input.fields
        model.fieldKey = curves?.field.key ?? config.fieldKey
        model.months = input.months.map { StatsMonthChoice(date: $0, label: cards.bucketLabel($0, .month)) }
        model.month = curves?.month ?? config.month
        model.isPower = curves?.isPower ?? false
        guard let curves, let built = cards.bestRollingSpec(curves, logX: config.logX, shown: config.shown) else {
            return model
        }
        model = StatsAnalysisScreenModel(kind: .bestRolling, title: title, spec: built.spec, legend: built.legend,
                                         empty: model.empty, fields: model.fields, fieldKey: model.fieldKey,
                                         months: model.months, month: model.month, isPower: model.isPower)
        if built.spec.x.scale == .linear {
            let xs = built.spec.series.flatMap { $0.x.storage }.filter(\.isFinite)
            let extent = (xs.max() ?? 1) - (xs.min() ?? 0)
            model.rulerTolerance = max(extent / 100, 1e-6)
            model.minimumSpan = max(extent / 50, 1e-6)
        }
        model.points = points(curves, shown: config.shown)
        return model
    }

    /// Each shown curve at the fixed points it reaches. A value is the curve's own point
    /// at that x (within 1.5% or 15 m / 2 s), never interpolated: a missing one is nil.
    func points(_ input: StatsBestRollingInput, shown: Set<StatsBestRollingPeriod>) -> [StatsBestRollingPointRow] {
        let isDistance = !input.xUnit.canConvert(to: GCUnit.second())
        let targets: [(x: Double, label: String)] = isDistance
            ? Self.distancePoints.map { ($0.meters, s($0.key)) }
            : Self.durationPoints.map { ($0, durationLabel($0)) }
        let formatter = MetricFormatter(system: system, locale: locale)
        let colors = styles(input)
        var rv: [StatsBestRollingPointRow] = []
        for target in targets {
            let shownX = target.x * input.xScale
            let tolerance = max(target.x * 0.015, isDistance ? 15 : 2) * input.xScale
            var cells: [StatsBestRollingCell] = []
            var any = false
            for period in Self.periodOrder where shown.contains(period) {
                guard let line = input.curves[period] else { continue }
                var text: String?
                if let value = nearest(line, shownX, tolerance: tolerance, lowerIsBetter: input.unit.betterIsMin()) {
                    text = formatter.format(GCNumberWithUnit(unit: input.unit, andValue: value))?.text
                }
                any = any || text != nil
                let style = colors[period] ?? (StatsAnalysesBuilder.Palette.main, false)
                cells.append(StatsBestRollingCell(period: period, text: text, colorIndex: style.color, dimmed: style.dimmed))
            }
            if any {
                rv.append(StatsBestRollingPointRow(label: target.label, x: target.x, cells: cells))
            }
        }
        return rv
    }

    /// Colour of each curve, as `StatsAnalysesBuilder.bestRollingSpec` draws it.
    func styles(_ input: StatsBestRollingInput) -> [StatsBestRollingPeriod: (color: Int, dimmed: Bool)] {
        [
            .month: (StatsAnalysesBuilder.Palette.main, false),
            .previousMonth: (StatsAnalysesBuilder.Palette.second, false),
            .year: (StatsAnalysesBuilder.Palette.main, true),
            .previousYear: (StatsAnalysesBuilder.Palette.third, false),
            .allTime: (StatsAnalysesBuilder.Palette.allTime, false),
        ]
    }

    func nearest(_ line: StatsAnalysisLine, _ x: Double, tolerance: Double, lowerIsBetter: Bool) -> Double? {
        var best: (distance: Double, value: Double)?
        for (index, lineX) in line.x.enumerated() where index < line.y.count {
            let value = line.y[index]
            guard value.isFinite, !(lowerIsBetter && value <= 0) else { continue }
            let distance = abs(lineX - x)
            if distance <= tolerance && (best == nil || distance < best!.distance) {
                best = (distance, value)
            }
        }
        return best?.value
    }

    /// "5 s", "1 min", "2 h" (SI symbols, the same in every language). The points are
    /// whole seconds, minutes or hours.
    func durationLabel(_ seconds: Double) -> String {
        let value = Int(seconds.rounded())
        if value < 60 {
            return "\(value) s"
        } else if value < 3_600 {
            return "\(value / 60) min"
        }
        return "\(value / 3_600) h"
    }

    // MARK: Derived history

    func derivedHistory(_ input: StatsDerivedHistoryScreenInput) -> StatsAnalysisScreenModel {
        let title = input.history?.title ?? s("ui.stats.analysis.derivedHistory")
        var model = StatsAnalysisScreenModel(kind: .derivedHistory, title: title, spec: nil, legend: [],
                                             empty: s("Not enough points"))
        if let history = input.history, let built = cards.derivedHistorySpec(history) {
            model = StatsAnalysisScreenModel(kind: .derivedHistory, title: title, spec: built.spec, legend: built.legend,
                                             empty: model.empty, rulerTolerance: 3.5 * Self.day,
                                             minimumSpan: 14 * Self.day)
        }
        model.fields = input.fields
        model.fieldKey = input.fieldKey
        model.xs = input.xs
        model.shortX = input.points.first
        model.longX = input.points.count > 1 ? input.points[1] : nil
        return model
    }
}
