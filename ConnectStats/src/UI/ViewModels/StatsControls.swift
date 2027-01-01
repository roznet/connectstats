//  MIT License
//
//  Created on 03/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils

/// The slicing controls of the stats screen (`ui-modernization.md` §5.3): activity type,
/// view, period, lookback, period type, comparison, graph. Every dimension of the legacy
/// screen, as one value.
///
/// The state stays in `GCStatsMultiFieldConfig` (it has the regression test
/// `testStatsConfig`, and the legacy drill-down screens take it): this is a value copy for
/// SwiftUI and the builders, converted both ways on main.
struct StatsControls: Equatable, Sendable {

    enum View: String, CaseIterable, Sendable {
        case dashboard, fields, calendar
    }

    /// The calendar unit. `all` is only for the Fields view (statistics over all time),
    /// the other views have no "all" bucket.
    enum Period: String, CaseIterable, Sendable {
        case week, month, year, all
    }

    /// How far back the charts look (legacy `gcStatsViewConfig`).
    enum Lookback: String, CaseIterable, Sendable {
        case all, threeMonths, sixMonths, oneYear
    }

    /// Calendar buckets, rolling buckets ending today, or each bucket cut at the same
    /// point as today (month to date, year to date).
    enum PeriodType: String, CaseIterable, Sendable {
        case calendar, rolling, toDate
    }

    enum Comparison: String, CaseIterable, Sendable {
        case none, value, percent, difference
    }

    enum Graph: String, CaseIterable, Sendable {
        case bars, cumulative
    }

    /// `GC_TYPE_ALL` for every sport.
    var typeKey: String = GC_TYPE_ALL
    /// Match on the primary type (running for trail running) or on the exact type.
    var matchPrimaryType = true
    var view: View = .dashboard
    var period: Period = .week
    var lookback: Lookback = .oneYear
    var periodType: PeriodType = .calendar
    var comparison: Comparison = .none
    var graph: Graph = .bars
    /// Stats on the activity list's search instead of all activities.
    var useFilter = false

    /// The periods a view offers.
    static func periods(for view: View) -> [Period] {
        view == .fields ? Period.allCases : [.week, .month, .year]
    }

    /// The lookbacks a period offers: legacy offers no 3 months on months, only all on years.
    static func lookbacks(for period: Period) -> [Lookback] {
        switch period {
        case .week: return [.all, .threeMonths, .sixMonths, .oneYear]
        case .month: return [.all, .sixMonths, .oneYear]
        case .year, .all: return [.all]
        }
    }

    /// Keeps the combination valid after one control changed: a period the view does not
    /// offer becomes year, a lookback the period does not offer becomes all.
    func normalized() -> StatsControls {
        var rv = self
        if !StatsControls.periods(for: rv.view).contains(rv.period) {
            rv.period = .year
        }
        if !StatsControls.lookbacks(for: rv.period).contains(rv.lookback) {
            rv.lookback = .all
        }
        // Fields has no to-date period (legacy disables it there).
        if rv.view == .fields && rv.periodType == .toDate {
            rv.periodType = .calendar
        }
        return rv
    }

    /// Start of the lookback window before `date` (`nil` = all).
    func lookbackStart(before date: Date, calendar: Calendar) -> Date? {
        switch lookback {
        case .all: return nil
        case .threeMonths: return calendar.date(byAdding: .month, value: -3, to: date)
        case .sixMonths: return calendar.date(byAdding: .month, value: -6, to: date)
        case .oneYear: return calendar.date(byAdding: .year, value: -1, to: date)
        }
    }

    var calendarComponent: Calendar.Component {
        switch period {
        case .week: return .weekOfYear
        case .month: return .month
        case .year, .all: return .year
        }
    }

    var calendarUnit: NSCalendar.Unit {
        switch period {
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        case .all: return kCalendarUnitNone
        }
    }
}

// MARK: - Remembered between launches

extension StatsControls {

    private static let periodKey = "net.ro-z.connectstats.modern.statsPeriod"

    /// The period last chosen on the stats screen; nil when never chosen, or not one this
    /// version knows. It can be one the view on screen does not offer: see `normalized()`.
    /// In `UserDefaults`, not the app settings: saving those announces a settings change,
    /// which would rebuild all the statistics a second time.
    static func storedPeriod(in defaults: UserDefaults) -> Period? {
        defaults.string(forKey: periodKey).flatMap(Period.init(rawValue:))
    }

    static func store(period: Period, in defaults: UserDefaults) {
        defaults.set(period.rawValue, forKey: periodKey)
    }
}

// MARK: - Legacy config

extension StatsControls {

    /// Read from the legacy config.
    init(config: GCStatsMultiFieldConfig) {
        let selection = config.activityTypeSelection
        typeKey = selection?.activityTypeDetail.key ?? GC_TYPE_ALL
        matchPrimaryType = selection?.matchPrimaryType ?? true
        switch config.viewChoice {
        case .fields: view = .fields
        case .calendar: view = .calendar
        default: view = .dashboard
        }
        let unit = config.calendarConfig.calendarUnit
        if unit == .weekOfYear {
            period = .week
        } else if unit == .month {
            period = .month
        } else if unit == .year {
            period = .year
        } else {
            period = view == .fields ? .all : .week
        }
        switch config.viewConfig {
        case .last3M: lookback = .threeMonths
        case .last6M: lookback = .sixMonths
        case .last1Y: lookback = .oneYear
        default: lookback = .all
        }
        switch config.calendarConfig.periodType {
        case .rolling: periodType = .rolling
        case .toDate: periodType = .toDate
        default: periodType = .calendar
        }
        switch config.comparisonMetric {
        case .value: comparison = .value
        case .percent: comparison = .percent
        case .valueDifference: comparison = .difference
        default: comparison = .none
        }
        graph = config.graphChoice == .cumulative ? .cumulative : .bars
        useFilter = config.useFilter
    }

    /// A new legacy config with these controls, starting from `base` for what the controls
    /// do not cover (the cumulative field, the reference date).
    func config(from base: GCStatsMultiFieldConfig?) -> GCStatsMultiFieldConfig {
        let rv: GCStatsMultiFieldConfig = GCStatsMultiFieldConfig.fieldListConfig(from: base)
        rv.activityTypeSelection = GCActivityTypeSelection(activityTypeDetail: GCActivityType(forKey: typeKey),
                                                           matchPrimaryType: matchPrimaryType)
        switch view {
        case .dashboard: rv.viewChoice = .summary
        case .fields: rv.viewChoice = .fields
        case .calendar: rv.viewChoice = .calendar
        }
        rv.calendarConfig.calendarUnit = calendarUnit
        switch lookback {
        case .all: rv.viewConfig = .all
        case .threeMonths: rv.viewConfig = .last3M
        case .sixMonths: rv.viewConfig = .last6M
        case .oneYear: rv.viewConfig = .last1Y
        }
        switch periodType {
        case .calendar: rv.calendarConfig.periodType = .calendar
        case .rolling: rv.calendarConfig.periodType = .rolling
        case .toDate: rv.calendarConfig.periodType = .toDate
        }
        switch comparison {
        case .none: rv.comparisonMetric = .none
        case .value: rv.comparisonMetric = .value
        case .percent: rv.comparisonMetric = .percent
        case .difference: rv.comparisonMetric = .valueDifference
        }
        rv.graphChoice = graph == .cumulative ? .cumulative : .barGraph
        rv.useFilter = useFilter
        return rv
    }
}
