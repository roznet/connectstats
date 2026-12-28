//  MIT License
//
//  Created on 28/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils

/// Number of days of an exponential average of the daily load (issue #209).
enum StatsAverageDays: Int, CaseIterable, Sendable {
    case week = 7
    case twoWeeks = 14
    case month = 30
    case sixWeeks = 42
    case threeMonths = 90

    var key: String {
        switch self {
        case .week: return "ui.stats.lag.week"
        case .twoWeeks: return "ui.stats.lag.twoWeeks"
        case .month: return "ui.stats.lag.month"
        case .sixWeeks: return "ui.stats.lag.days42"
        case .threeMonths: return "ui.stats.lag.threeMonths"
        }
    }
}

/// The load of every calendar day from the first activity to today, and its exponential
/// averages: Fitness (long) and Fatigue (short). Pure: no app state, no organizer.
///
/// The averages always start at the first activity, never at the first day shown: a day has
/// the same value whatever the lookback.
struct PerformanceLoad: Equatable, Sendable {

    /// The start of each calendar day, the first activity's to today, none left out.
    let days: [Date]
    /// The sum of the loads of each day; a day without activity is a load of 0.
    let loads: [Double]

    /// nil without an activity up to `now`. One dated after today is left out.
    init?(activities: [(date: Date, load: Double)], now: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: now)
        var sums: [Date: Double] = [:]
        for activity in activities where activity.load.isFinite {
            let day = calendar.startOfDay(for: activity.date)
            if day <= today {
                sums[day, default: 0] += activity.load
            }
        }
        guard let first = sums.keys.min(),
              let count = calendar.dateComponents([.day], from: first, to: today).day else { return nil }
        // Counted in calendar days: 23 to 25 h long around a daylight saving change
        days = (0...count).compactMap { calendar.date(byAdding: .day, value: $0, to: first).map(calendar.startOfDay(for:)) }
        loads = days.map { sums[$0] ?? 0 }
    }

    /// `value += (load - value) / days` for each day, from 0 before the first one.
    static func exponentialAverage(_ loads: [Double], days: Int) -> [Double] {
        let n = Double(max(1, days))
        var value = 0.0
        return loads.map { load in
            value += (load - value) / n
            return value
        }
    }

    /// The two lines from the day of `start` (nil: all the history) to today.
    /// - Parameter missing: dates of the activities that have no load, for want of a value.
    func input(longTerm: Int, shortTerm: Int, from start: Date?, missing: [Date] = [],
               calendar: Calendar) -> StatsPerformanceInput {
        let fitness = Self.exponentialAverage(loads, days: longTerm)
        let fatigue = Self.exponentialAverage(loads, days: shortTerm)
        let from = start.map(calendar.startOfDay(for:)) ?? .distantPast
        let index = days.firstIndex { $0 >= from } ?? days.count
        let x = days[index...].map(\.timeIntervalSince1970)
        var rv = StatsPerformanceInput(fitness: StatsAnalysisLine(x: x, y: Array(fitness[index...])),
                                       fatigue: StatsAnalysisLine(x: x, y: Array(fatigue[index...]), secondary: true),
                                       highestFatigue: fatigue.max() ?? 0)
        rv.historyDays = days.count
        rv.longTermDays = longTerm
        rv.withoutLoad = missing.filter { $0 >= from }.count
        return rv
    }
}

/// Reads the loads from the activities, for the card, the Performance screen and the
/// one-field screen, so that they always agree. Worker.
enum PerformanceSource {

    static let longTerm = StatsAverageDays.sixWeeks
    static let shortTerm = StatsAverageDays.week
    static let lookback = StatsLagPeriod.sixMonths

    struct Result {
        var input: StatsPerformanceInput
        /// "Performance Distance x Avg HR"
        var description: String
    }

    /// - Parameters:
    ///   - scaling: multiplies the summable field of each activity; nil for none.
    ///   - lookback: before today, `.none` for all the history.
    static func read(summable: GCField, scaling: GCField?, lookback: StatsLagPeriod = lookback,
                     longTerm: StatsAverageDays = longTerm, shortTerm: StatsAverageDays = shortTerm,
                     organizer: GCActivitiesOrganizer, now: Date, calendar: Calendar) -> Result? {
        guard let analysis = GCHistoryPerformanceAnalysis(from: nil, for: summable) else { return nil }
        analysis.summableField = summable
        analysis.scalingField = scaling
        return read(analysis, lookback: lookback, longTerm: longTerm, shortTerm: shortTerm,
                    organizer: organizer, now: now, calendar: calendar)
    }

    /// The field, or distance scaled by it when it does not sum (the one-field screen).
    static func read(field: GCField, organizer: GCActivitiesOrganizer, now: Date, calendar: Calendar) -> Result? {
        guard let analysis = GCHistoryPerformanceAnalysis(from: nil, for: field) else { return nil }
        return read(analysis, lookback: lookback, longTerm: longTerm, shortTerm: shortTerm,
                    organizer: organizer, now: now, calendar: calendar)
    }

    private static func read(_ analysis: GCHistoryPerformanceAnalysis, lookback: StatsLagPeriod,
                             longTerm: StatsAverageDays, shortTerm: StatsAverageDays,
                             organizer: GCActivitiesOrganizer, now: Date, calendar: Calendar) -> Result? {
        analysis.use(organizer)
        // No date: every activity of the sport, whatever is shown
        guard let serie = analysis.loadPerActivity()?.serie else { return nil }
        let activities = (0..<Int(serie.count())).compactMap { index -> (date: Date, load: Double)? in
            guard let point = serie[UInt(index)] else { return nil }
            return (point.date(), point.y_data)
        }
        guard let load = PerformanceLoad(activities: activities, now: now, calendar: calendar) else { return nil }
        let start = lookback == .none ? nil : GCLagPeriod(for: lookback.legacy).apply(to: now)
        var input = load.input(longTerm: longTerm.rawValue, shortTerm: shortTerm.rawValue, from: start,
                               missing: analysis.datesWithoutLoad ?? [], calendar: calendar)
        input.fitness.label = L10n.string("Fitness")
        input.fatigue.label = L10n.string("Fatigue")
        return Result(input: input, description: String(format: L10n.string("Performance %@"), analysis.seriesDescription ?? ""))
    }
}
