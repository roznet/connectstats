//  MIT License
//
//  Created on 10/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils

/// Reads the one-field screen's inputs through the legacy engine (`GCModernOneFieldBridge`,
/// the calls of `GCStatsOneFieldViewController`), on the worker. Values stay in the units
/// the legacy history holds (the global unit system); only dates move to seconds since 1970.
enum OneFieldSource {

    /// What a build needs, captured on main.
    struct Request {
        var config: OneFieldConfig
        /// The legacy config of `config.controls` (`StatsControls.config(from:)`).
        var legacy: GCStatsMultiFieldConfig
        var field: GCField
        var xField: GCField?
        /// The fields of the Fields view, for the x picker.
        var allFields: [GCField]
        var organizer: GCActivitiesOrganizer
        /// To date: where each period is cut (legacy `calendarConfig.cutOff`, which reads
        /// the app's organizer).
        var cutOff: Date?
        /// Buckets of the histogram (legacy: 24 on a screen wider than 320 points, else 16).
        var histogramBuckets: UInt = 24
        /// The performance lines run to today, in calendar days.
        var now: Date
        var calendar: Calendar
    }

    static func input(_ request: Request) -> OneFieldInput {
        let field = request.field
        let type = request.config.controls.typeKey
        var input = OneFieldInput(fieldName: field.displayName() ?? field.key,
                                  typeName: type == GC_TYPE_ALL ? "" : GCActivityType(forKey: type).displayName())
        input.xChoices = GCModernOneFieldBridge.xFieldChoices(for: field, allFields: request.allFields)
            .map { StatsAnalysisFieldChoice(key: $0.key, name: $0.displayName() ?? $0.key) }

        let history = GCModernOneFieldBridge.history(field: field, config: request.legacy, organizer: request.organizer)
        input.count = Int(history.count())
        input.scatter = scatter(request, history: history)
        switch request.config.secondGraph {
        case .history: input.history = historyGraph(request, history: history)
        case .histogram: input.histogram = histogram(history, buckets: request.histogramBuckets)
        case .performance: input.performance = performance(request)
        }
        input.periods = periods(request)
        return input
    }

    // MARK: Charts

    static func scatter(_ request: Request, history: GCHistoryFieldDataSerie) -> OneFieldScatterInput? {
        guard let xField = request.xField,
              let xy = GCModernOneFieldBridge.scatter(field: request.field, xField: xField, config: request.legacy,
                                                      history: history, organizer: request.organizer),
              let unit = xy.yUnit(0), let xUnit = xy.xUnit() else { return nil }
        let points = xy.dataSerie(0)
        var xs: [Double] = []
        var ys: [Double] = []
        for i in 0..<Int(points?.count() ?? 0) {
            guard let p = points?[UInt(i)] else { continue }
            xs.append(p.x_data)
            ys.append(p.y_data)
        }
        var regression: (x: [Double], y: [Double])?
        if let line = GCModernOneFieldBridge.regression(scatter: xy) {
            var rx: [Double] = []
            var ry: [Double] = []
            for i in 0..<Int(line.count()) {
                guard let p = line[UInt(i)] else { continue }
                rx.append(p.x_data)
                ry.append(p.y_data)
            }
            regression = (rx, ry)
        }
        return OneFieldScatterInput(xKey: xField.key, xName: xField.displayName() ?? xField.key, xUnit: xUnit,
                                    unit: unit, x: xs, y: ys, regression: regression,
                                    activities: scatterActivities(request, xy, count: xs.count))
    }

    /// The activity of each point. The points are made from `gradientSerie` in its order, which has
    /// their dates: those of the activities.
    private static func scatterActivities(_ request: Request, _ xy: GCHistoryFieldDataSerie, count: Int) -> [OneFieldScatterInput.Activity?] {
        guard let dated = xy.gradientSerie?.serie, Int(dated.count()) == count else { return [] }
        let selection = StatsSource.selection(request.config.controls)
        let mode = StatsSource.ignoreMode(request.config.controls.typeKey)
        var byDate: [Double: GCActivity] = [:]
        for activity in selection.selected(activities: request.organizer.activities) where !activity.ignore(forStats: mode) {
            byDate[activity.date.timeIntervalSinceReferenceDate] = activity
        }
        return (0..<count).map { index in
            dated[UInt(index)].flatMap { byDate[$0.x_data] }.map { .init(id: $0.activityId, name: $0.displayName ?? "", date: $0.date) }
        }
    }

    static func historyGraph(_ request: Request, history: GCHistoryFieldDataSerie) -> OneFieldHistoryInput? {
        let analysis = GCModernOneFieldBridge.historyGraph(history: history, config: request.legacy, cutOff: request.cutOff)
        guard let first = analysis.lines.first else { return nil }
        let graph = request.config.controls.graph
        let lines = analysis.lines.map { legacy -> StatsAnalysisLine in
            // Bars are dated (seconds since the reference date): moved to 1970. Cumulative
            // x is seconds within the period.
            var rv = StatsAnalysesSource.line(legacy.serie, from: legacy.unit, to: first.unit,
                                              xOffset: graph == .bars ? StatsAnalysesSource.referenceOffset : 0)
            rv.start = legacy.start
            rv.secondary = legacy.secondary
            return rv
        }
        return OneFieldHistoryInput(graph: graph, period: request.config.controls.period, unit: first.unit,
                                    canSum: request.field.canSum, lines: lines)
    }

    static func histogram(_ history: GCHistoryFieldDataSerie, buckets: UInt) -> OneFieldHistogramInput? {
        guard history.count() > 0, let unit = history.yUnit(0) else { return nil }
        guard let serie = GCModernOneFieldBridge.histogram(history: history, buckets: buckets) else { return nil }
        var xs: [Double] = []
        var ys: [Double] = []
        for i in 0..<Int(serie.count()) {
            guard let p = serie[UInt(i)], p.x_data.isFinite, p.y_data.isFinite else { continue }
            xs.append(p.x_data)
            ys.append(p.y_data)
        }
        return OneFieldHistogramInput(unit: unit, x: xs, y: ys)
    }

    static func performance(_ request: Request) -> StatsPerformanceInput? {
        PerformanceSource.read(field: request.field, organizer: request.organizer, now: request.now,
                               calendar: request.calendar)?.input
    }

    // MARK: Periods

    /// The legacy cell's statistics, in its order: preferred, max, count, time weighted
    /// average (power's preferred already is), min. Only valid values other than 0.
    static func periods(_ request: Request) -> [OneFieldPeriodInput] {
        let field = request.field
        let stats = GCModernOneFieldBridge.periods(field: field, xField: request.xField, config: request.legacy,
                                                   cutOff: request.cutOff, organizer: request.organizer)
        var rv: [OneFieldPeriodInput] = []
        for index in 0..<stats.count() {
            guard let holder = stats.data(for: index), let start = holder.date else { continue }
            let preferred = holder.preferredAggregatedType(for: field)
            let order: [gcAggregatedType] = preferred == .wvg ? [preferred, .max, .cnt, .min]
                : [preferred, .max, .cnt, .wvg, .min]
            var values: [(stat: OneFieldStat, value: GCNumberWithUnit)] = []
            for type in order {
                let found = type == preferred ? holder.preferredNumber(withUnit: field)
                    : holder.number(withUnit: field, statType: type)
                guard let number = found, number.isValidValue(), number.value != 0,
                      let stat = stat(type) else { continue }
                values.append((stat, number))
            }
            rv.append(OneFieldPeriodInput(start: start, values: values))
        }
        return rv
    }

    static func stat(_ type: gcAggregatedType) -> OneFieldStat? {
        switch type {
        case .sum: return .sum
        case .avg: return .avg
        case .wvg: return .wvg
        case .max: return .max
        case .cnt: return .cnt
        case .min: return .min
        default: return nil
        }
    }
}
