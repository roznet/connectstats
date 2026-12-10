//  MIT License
//
//  Created on 10/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils

/// Reads the full analysis screens through the legacy engine (`GCModernStatsAnalysesBridge`),
/// on the worker, with the options of each screen. Same conversions as the cards
/// (`StatsAnalysesSource`), so a screen with the card's options shows the card's numbers.
/// Never creates a derived curve.
enum StatsAnalysisScreensSource {

    /// What a build needs, captured on main.
    struct Request {
        var kind: StatsAnalysisKind
        var controls: StatsControls
        var config: GCStatsMultiFieldConfig
        var organizer: GCActivitiesOrganizer
        var now: Date
        var calendar: Calendar
        var cumulative = StatsCumulativeScreenConfig()
        var performance = StatsPerformanceScreenConfig()
        var bestRolling = StatsBestRollingScreenConfig()
        var derivedHistory = StatsDerivedHistoryScreenConfig()
    }

    static func input(_ request: Request) -> StatsAnalysisScreenInput {
        let typeKey = StatsSource.fieldTypeKey(request.controls)
        switch request.kind {
        case .cumulative: return .cumulative(cumulative(request, typeKey: typeKey))
        case .performance: return .performance(performance(request, typeKey: typeKey))
        case .bestRolling: return .bestRolling(bestRolling(request, typeKey: typeKey))
        case .derivedHistory: return .derivedHistory(derivedHistory(request, typeKey: typeKey))
        }
    }

    // MARK: Cumulative

    static func cumulative(_ request: Request, typeKey: String) -> StatsCumulativeInput? {
        let options = request.cumulative
        guard let field = GCField(for: options.metric.flag, andActivityType: typeKey) else { return nil }
        let analysis = GCModernStatsAnalysesBridge.cumulative(field: field, config: request.config,
                                                              organizer: request.organizer,
                                                              calendarUnit: options.unit.calendarUnit)
        guard let first = analysis.lines.first else { return nil }
        let unit = first.unit.forGlobalSystem()
        let lines = analysis.lines.map { legacy -> StatsAnalysisLine in
            var rv = StatsAnalysesSource.line(legacy.serie, from: legacy.unit, to: unit)
            rv.start = legacy.start
            return rv
        }
        let component: Calendar.Component
        switch analysis.calendarUnit {
        case .month: component = .month
        case .weekOfYear: component = .weekOfYear
        default: component = .year
        }
        return StatsCumulativeInput(metric: options.metric, unit: unit, component: component, lines: lines)
    }

    // MARK: Performance

    static func performance(_ request: Request, typeKey: String) -> StatsPerformanceScreenInput {
        let options = request.performance
        guard let summable = GCField(for: options.summable.flag, andActivityType: typeKey) else {
            return StatsPerformanceScreenInput()
        }
        let scaling = options.scaling.flatMap { GCField(for: $0.flag, andActivityType: typeKey) }
        let analysis = GCModernStatsAnalysesBridge.performance(summable: summable, scaling: scaling,
                                                               lookback: options.lookback.legacy,
                                                               longTerm: options.longTerm.legacy,
                                                               shortTerm: options.shortTerm.legacy,
                                                               organizer: request.organizer)
        guard analysis.lines.count == 2 else { return StatsPerformanceScreenInput() }
        func convert(_ legacy: GCModernStatsLine) -> StatsAnalysisLine {
            var rv = StatsAnalysesSource.line(legacy.serie, from: legacy.unit, to: legacy.unit,
                                              xOffset: StatsAnalysesSource.referenceOffset)
            rv.label = legacy.label
            rv.secondary = legacy.secondary
            return rv
        }
        return StatsPerformanceScreenInput(performance: StatsPerformanceInput(fitness: convert(analysis.lines[0]),
                                                                              fatigue: convert(analysis.lines[1])),
                                           description: analysis.title)
    }

    // MARK: Best rolling

    static func fields(typeKey: String) -> [GCField] {
        GCModernStatsBridge.bestRollingFields(activityType: typeKey)
    }

    static func bestRolling(_ request: Request, typeKey: String) -> StatsBestRollingScreenInput {
        let fields = fields(typeKey: typeKey)
        var rv = StatsBestRollingScreenInput()
        rv.fields = fields.map { StatsAnalysisFieldChoice(key: $0.key, name: $0.displayName()) }
        guard let field = fields.first(where: { $0.key == request.bestRolling.fieldKey }) ?? fields.first else {
            return rv
        }
        rv.months = GCModernStatsAnalysesBridge.bestRollingMonths(field: field)
        let calendar = request.calendar
        let month = request.bestRolling.month ?? calendar.dateInterval(of: .month, for: request.now)?.start ?? request.now
        rv.curves = StatsAnalysesSource.bestRolling(field, month: month, calendar: calendar,
                                                    allTime: request.bestRolling.shown.contains(.allTime))
        if rv.curves == nil {
            // Keep the field and month on screen when the month has no curve at all.
            let unit = (field.unit() ?? GCUnit.dimensionless()).forGlobalSystem()
            rv.curves = StatsBestRollingInput(field: StatsAnalysisFieldChoice(key: field.key, name: field.displayName()),
                                              isPower: field.fieldFlag == .power, xUnit: GCUnit.second(), unit: unit,
                                              month: month, curves: [:])
        }
        return rv
    }

    // MARK: Derived history

    static func derivedHistory(_ request: Request, typeKey: String) -> StatsDerivedHistoryScreenInput {
        let fields = fields(typeKey: typeKey)
        var rv = StatsDerivedHistoryScreenInput()
        rv.fields = fields.map { StatsAnalysisFieldChoice(key: $0.key, name: $0.displayName()) }
        guard let field = fields.first(where: { $0.key == request.derivedHistory.fieldKey }) ?? fields.first else {
            return rv
        }
        rv.fieldKey = field.key
        let config = request.derivedHistory
        let options = GCModernDerivedHistoryOptions()
        options.longTermSmoothing = config.method.smoothing.long
        options.shortTermSmoothing = config.method.smoothing.short
        options.drop = config.drop
        options.longTermPeriod = config.longTerm.legacy
        options.shortTermPeriod = config.shortTerm.legacy
        options.lookbackPeriod = config.lookback.legacy
        let xUnit: GCUnit = field.fieldFlag == .weightedMeanSpeed ? GCUnit.meter() : GCUnit.second()
        options.shortTermX = config.shortX.map { GCNumberWithUnit(unit: xUnit, andValue: $0) }
        options.longTermX = config.longX.map { GCNumberWithUnit(unit: xUnit, andValue: $0) }

        let result = GCModernStatsAnalysesBridge.derivedHistory(field: field, options: options)
        func choice(_ number: GCNumberWithUnit) -> StatsXChoice {
            let base = number.unit.canConvert(to: xUnit) ? number.convert(to: xUnit).value : number.value
            return StatsXChoice(value: base, label: number.formatDouble())
        }
        rv.xs = result.availableXs.map(choice)
        rv.points = result.points.map(choice)
        let analysis = result.analysis
        if let first = analysis.lines.first {
            let unit = first.unit.forGlobalSystem()
            let lines = analysis.lines.map { legacy -> StatsAnalysisLine in
                var line = StatsAnalysesSource.line(legacy.serie, from: legacy.unit, to: unit,
                                                    xOffset: StatsAnalysesSource.referenceOffset)
                line.label = legacy.label
                line.secondary = legacy.secondary
                return line
            }
            rv.history = StatsDerivedHistoryInput(title: analysis.title ?? field.displayName(), unit: unit, lines: lines)
        }
        return rv
    }
}
