//  MIT License
//
//  Created on 04/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils

/// Reads the summary analyses through the legacy engine (`GCModernStatsBridge`), on the
/// worker: the same numbers as the legacy summary graphs. Never creates a derived curve
/// (`derivedDataSerie:` would add and save one); it reads the ones that exist.
enum StatsAnalysesSource {

    /// What a build needs, captured on main.
    struct Request {
        var controls: StatsControls
        var config: GCStatsMultiFieldConfig
        var organizer: GCActivitiesOrganizer
        var now: Date
        var calendar: Calendar
        var cumulative: StatsMetric
        /// The best rolling field chosen in the card's menu; the first one when nil or gone.
        var bestRollingKey: String?
        /// The derived curves are the app's: off in tests that have none.
        var readDerived = true
    }

    /// Seconds between 1970 and the reference date of `GCStatsDataPoint` dates.
    static let referenceOffset = Date(timeIntervalSinceReferenceDate: 0).timeIntervalSince1970

    static func input(_ request: Request) -> StatsAnalysesInput {
        var input = StatsAnalysesInput()
        let typeKey = StatsSource.fieldTypeKey(request.controls)
        input.cumulative = cumulative(request, typeKey: typeKey)
        input.performance = performance(request, typeKey: typeKey)
        if request.readDerived {
            let fields = GCModernStatsBridge.bestRollingFields(activityType: typeKey)
            input.bestRollingFields = fields.map { StatsAnalysisFieldChoice(key: $0.key, name: $0.displayName()) }
            let chosen = fields.first { $0.key == request.bestRollingKey } ?? fields.first
            if let chosen {
                let month = request.calendar.dateInterval(of: .month, for: request.now)?.start ?? request.now
                input.bestRolling = bestRolling(chosen, month: month, calendar: request.calendar)
                input.derivedHistory = derivedHistory(chosen)
            }
        }
        return input
    }

    // MARK: Conversion

    /// Points of a legacy serie, x as given, y converted to `unit`.
    static func line(_ serie: GCStatsDataSerie, from: GCUnit, to unit: GCUnit, xOffset: Double = 0,
                     xScale: (Double) -> Double = { $0 }) -> StatsAnalysisLine {
        var xs: [Double] = []
        var ys: [Double] = []
        let count = Int(serie.count())
        xs.reserveCapacity(count)
        ys.reserveCapacity(count)
        let same = from.key == unit.key
        for i in 0..<count {
            guard let p = serie[UInt(i)], p.x_data.isFinite, p.y_data.isFinite else { continue }
            xs.append(xScale(p.x_data) + xOffset)
            ys.append(same ? p.y_data : GCNumberWithUnit(unit: from, andValue: p.y_data).convert(to: unit).value)
        }
        return StatsAnalysisLine(x: xs, y: ys)
    }

    // MARK: Analyses

    static func cumulative(_ request: Request, typeKey: String) -> StatsCumulativeInput? {
        guard let field = GCField(for: request.cumulative.flag, andActivityType: typeKey) else { return nil }
        let analysis = GCModernStatsBridge.cumulative(field: field, config: request.config, organizer: request.organizer)
        guard let first = analysis.lines.first else { return nil }
        let unit = first.unit.forGlobalSystem()
        let lines = analysis.lines.map { legacy -> StatsAnalysisLine in
            var rv = line(legacy.serie, from: legacy.unit, to: unit)
            rv.start = legacy.start
            return rv
        }
        let component: Calendar.Component = analysis.calendarUnit == .month ? .month : .year
        return StatsCumulativeInput(metric: request.cumulative, unit: unit, component: component, lines: lines)
    }

    static func performance(_ request: Request, typeKey: String) -> StatsPerformanceInput? {
        let analysis = GCModernStatsBridge.performance(activityType: typeKey, organizer: request.organizer)
        guard analysis.lines.count == 2 else { return nil }
        func convert(_ legacy: GCModernStatsLine) -> StatsAnalysisLine {
            var rv = line(legacy.serie, from: legacy.unit, to: legacy.unit, xOffset: referenceOffset)
            rv.label = legacy.label
            rv.secondary = legacy.secondary
            return rv
        }
        return StatsPerformanceInput(fitness: convert(analysis.lines[0]), fatigue: convert(analysis.lines[1]))
    }

    /// The curves of the month (its start), its previous month, its year and the previous
    /// year, and all time when asked (the full screen).
    static func bestRolling(_ field: GCField, month: Date, calendar: Calendar,
                            allTime: Bool = false) -> StatsBestRollingInput? {
        let dates: [StatsBestRollingPeriod: (date: Date, year: Bool)] = [
            .month: (month, false),
            .previousMonth: (calendar.date(byAdding: .month, value: -1, to: month) ?? month, false),
            .year: (month, true),
            .previousYear: (calendar.date(byAdding: .year, value: -1, to: month) ?? month, true),
        ]
        let isSpeed = field.fieldFlag == .weightedMeanSpeed
        let fieldUnit: GCUnit = field.unit() ?? GCUnit.dimensionless()
        let unit = fieldUnit.forGlobalSystem()
        var xUnit: GCUnit = GCUnit.second()
        var xScale = 1.0
        var curves: [StatsBestRollingPeriod: StatsAnalysisLine] = [:]
        var series: [(StatsBestRollingPeriod, GCStatsDataSerieWithUnit)] = dates.compactMap { period, at in
            GCModernStatsBridge.bestRolling(field: field, year: at.year, date: at.date).map { (period, $0) }
        }
        if allTime, let all = GCModernStatsAnalysesBridge.bestRollingAllTime(field: field), all.serie.count() > 0 {
            series.append((.allTime, all))
        }
        for (period, serie) in series {
            var rv: StatsAnalysisLine
            if isSpeed, let meter = GCUnit(forKey: "meter") {
                // Distances: shown in km or miles, from 400 m as the legacy graph
                // (`GCSimpleGraphCachedDataSource adjustedSerie:field:logScale:`).
                let display = (GCUnit(forKey: "kilometer") ?? meter).forGlobalSystem()
                xUnit = display
                let scale = GCNumberWithUnit(unit: meter, andValue: 1).convert(to: display).value
                xScale = scale
                rv = line(serie.serie, from: serie.unit, to: unit, xScale: { $0 * scale })
                let minimum = 400 * scale
                let kept = rv.x.indices.filter { rv.x[$0] >= minimum }
                rv = StatsAnalysisLine(x: kept.map { rv.x[$0] }, y: kept.map { rv.y[$0] })
            } else {
                rv = line(serie.serie, from: serie.unit, to: unit)
            }
            curves[period] = rv
        }
        guard !curves.isEmpty else { return nil }
        return StatsBestRollingInput(field: StatsAnalysisFieldChoice(key: field.key, name: field.displayName()),
                                     isPower: field.fieldFlag == .power, xUnit: xUnit, unit: unit,
                                     month: month, curves: curves, xScale: xScale)
    }

    static func derivedHistory(_ field: GCField) -> StatsDerivedHistoryInput? {
        let analysis = GCModernStatsBridge.derivedHistory(field: field)
        guard let first = analysis.lines.first else { return nil }
        let unit = first.unit.forGlobalSystem()
        let lines = analysis.lines.map { legacy -> StatsAnalysisLine in
            var rv = line(legacy.serie, from: legacy.unit, to: unit, xOffset: referenceOffset)
            rv.label = legacy.label
            rv.secondary = legacy.secondary
            return rv
        }
        return StatsDerivedHistoryInput(title: analysis.title ?? field.displayName(), unit: unit, lines: lines)
    }
}
