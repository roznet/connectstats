//  MIT License
//
//  Created on 03/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils

/// Reads the stats screen's inputs through the legacy engine (`GCHistoryAggregatedStats`,
/// `GCHistoryFieldSummaryStats`, the derived best rolling curves), on the worker. Every
/// number is the legacy one; nothing here aggregates on its own except the day by day sums
/// of the trend and the maxima of the records, which the legacy engine does not provide.
enum StatsSource {

    /// What a build needs, captured on main.
    struct Request {
        var controls: StatsControls
        var activities: [GCActivity]
        var now: Date
        /// `GCAppGlobal.calculationCalendar()`: the one the aggregation buckets with.
        var calendar: Calendar
        /// Rolling periods anchor (legacy `calendarConfig.referenceDate`).
        var referenceDate: Date?
        /// To-date cut (legacy `calendarConfig.cutOff`).
        var cutOff: Date?
    }

    static func ignoreMode(_ typeKey: String) -> gcIgnoreMode {
        typeKey == GC_TYPE_DAY ? .dayFocus : .activityFocus
    }

    static func selection(_ controls: StatsControls) -> GCActivityTypeSelection {
        GCActivityTypeSelection(activityTypeDetail: GCActivityType(forKey: controls.typeKey),
                                matchPrimaryType: controls.matchPrimaryType)
    }

    /// The key the legacy fields of a selection use: the primary type ("running" for trail).
    static func fieldTypeKey(_ controls: StatsControls) -> String {
        GCActivityType(forKey: controls.typeKey).primary().key
    }

    // MARK: Buckets

    /// Every bucket of the period, newest first, as the legacy stats tab aggregates them.
    static func buckets(_ request: Request, period: StatsControls.Period) -> [StatsBucket] {
        let controls = request.controls
        let stats = GCHistoryAggregatedStats(for: selection(controls))
        stats.activities = request.activities
        let unit: NSCalendar.Unit = period == .month ? .month : (period == .week ? .weekOfYear : .year)
        stats.aggregate(unit, referenceDate: controls.periodType == .rolling ? request.referenceDate : nil,
                        cutOff: controls.periodType == .toDate ? request.cutOff : nil,
                        ignoreMode: ignoreMode(controls.typeKey))
        let typeKey = fieldTypeKey(controls)
        var rv: [StatsBucket] = []
        for index in 0..<stats.count() {
            guard let holder = stats.data(for: index), let bucket = bucket(holder, typeKey: typeKey) else { continue }
            rv.append(bucket)
        }
        return rv
    }

    static func bucket(_ holder: GCHistoryAggregatedDataHolder, typeKey: String) -> StatsBucket? {
        guard let start = holder.date else { return nil }
        let available = Set(holder.availableFields().map(\.key))
        var bucket = StatsBucket(start: start, count: 0)
        for metric in StatsMetric.allCases {
            // Cadence across sports mixes rpm and steps per minute, and the legacy "all"
            // field is whichever cadence field loaded first: not shown for all sports.
            if metric == .cadence && typeKey == GC_TYPE_ALL {
                continue
            }
            guard let field = GCField(for: metric.flag, andActivityType: typeKey), available.contains(field.key) else {
                continue
            }
            var values = StatsMetricValues()
            values.main = metric.isTotal ? holder.number(withUnit: field, statType: .sum) : holder.preferredNumber(withUnit: field)
            values.max = holder.number(withUnit: field, statType: .max)
            values.min = holder.number(withUnit: field, statType: .min)
            values.count = Int((holder.number(withUnit: field, statType: .cnt)?.value ?? 0).rounded())
            bucket.values[metric] = values
        }
        // Every activity has a duration, not every one a distance: count on duration.
        bucket.count = bucket.values[.duration]?.count ?? 0
        return bucket
    }

    // MARK: Current period

    /// Totals from `interval.start` to `end` (excluded), one legacy bucket.
    static func totals(_ request: Request, in interval: DateInterval, until end: Date,
                       unit: NSCalendar.Unit) -> PeriodTotals {
        let last = min(interval.end, end)
        let inPeriod = request.activities.filter { $0.date >= interval.start && $0.date < last }
        guard !inPeriod.isEmpty else { return .empty }
        let stats = GCHistoryAggregatedStats(for: selection(request.controls))
        stats.activities = inPeriod
        stats.aggregate(unit, referenceDate: nil, ignoreMode: ignoreMode(request.controls.typeKey))
        guard let holder = stats.data(for: interval.start),
              let b = bucket(holder, typeKey: fieldTypeKey(request.controls)) else { return .empty }
        return PeriodTotals(count: b.count, distance: b.main(.distance), duration: b.main(.duration),
                            elevationGain: b.main(.elevation))
    }

    // MARK: Dashboard

    /// Weeks or months in the dashboard bars.
    static let dashboardBars = 12

    static func dashboard(_ request: Request) -> StatsDashboardInput {
        let controls = request.controls
        let period: StatsControls.Period = controls.period == .all ? .year : controls.period
        let component: Calendar.Component = period == .month ? .month : (period == .week ? .weekOfYear : .year)
        let unit: NSCalendar.Unit = period == .month ? .month : (period == .week ? .weekOfYear : .year)
        let calendar = request.calendar
        let currentInterval = calendar.dateInterval(of: component, for: request.now)
            ?? DateInterval(start: request.now, duration: 0)
        let previousInterval = calendar.dateInterval(of: component, for: currentInterval.start.addingTimeInterval(-1))
            ?? currentInterval
        let elapsed = request.now.timeIntervalSince(currentInterval.start)
        let current = totals(request, in: currentInterval, until: request.now.addingTimeInterval(1), unit: unit)
        let previous = totals(request, in: previousInterval, until: previousInterval.start.addingTimeInterval(elapsed + 1),
                              unit: unit)

        // The dashboard bars are the last 12 weeks or months, or every year (the lookback
        // control is for the Calendar view). The builder fills the empty ones.
        let buckets = self.buckets(request, period: period)
        let lookbackStart: Date? = period == .year
            ? nil : calendar.date(byAdding: component, value: -(dashboardBars - 1), to: currentInterval.start)
        let typeName: String? = controls.typeKey == GC_TYPE_ALL ? nil : GCActivityType(forKey: controls.typeKey).displayName()
        return StatsDashboardInput(period: period, typeName: typeName, buckets: buckets, lookbackStart: lookbackStart,
                                   current: current, previous: previous, currentStart: currentInterval.start,
                                   trend: trend(request, current: currentInterval, previous: previousInterval),
                                   records: records(request))
    }

    /// Day by day distance (or duration, for a sport with no distance) of both periods.
    static func trend(_ request: Request, current: DateInterval, previous: DateInterval) -> StatsTrendInput? {
        let controls = request.controls
        let mode = ignoreMode(controls.typeKey)
        let selected = selection(controls).selected(activities: request.activities.filter {
            $0.date >= previous.start && $0.date < current.end
        }).filter { !$0.ignore(forStats: mode) }
        let calendar = request.calendar
        let typeKey = fieldTypeKey(controls)

        func days(_ interval: DateInterval) -> Int {
            calendar.dateComponents([.day], from: interval.start, to: interval.end).day ?? 0
        }
        func sums(_ flag: gcFieldFlag, unit: GCUnit, in interval: DateInterval) -> [Double] {
            var rv = [Double](repeating: 0, count: max(days(interval), 1))
            for activity in selected where interval.contains(activity.date) {
                guard let field = GCField(for: flag, andActivityType: activity.activityType),
                      let number = activity.numberWithUnit(for: field) else { continue }
                let value = number.convert(to: unit).value
                guard value.isFinite, value > 0 else { continue }
                let day = calendar.dateComponents([.day], from: interval.start, to: activity.date).day ?? 0
                if day >= 0 && day < rv.count {
                    rv[day] += value
                }
            }
            return rv
        }
        func displayUnit(_ flag: gcFieldFlag) -> GCUnit? {
            GCField(for: flag, andActivityType: typeKey)?.unit()?.forGlobalSystem()
        }
        let elapsed = (calendar.dateComponents([.day], from: current.start, to: request.now).day ?? 0) + 1
        if let unit = displayUnit(.sumDistance) {
            let currentDays = sums(.sumDistance, unit: unit, in: current)
            let previousDays = sums(.sumDistance, unit: unit, in: previous)
            if currentDays.contains(where: { $0 > 0 }) || previousDays.contains(where: { $0 > 0 }) {
                return StatsTrendInput(metric: .distance, unit: unit, current: currentDays, previous: previousDays,
                                       elapsedDays: elapsed)
            }
        }
        guard let seconds = GCUnit(forKey: "second") else { return nil }
        let currentDays = sums(.sumDuration, unit: seconds, in: current)
        let previousDays = sums(.sumDuration, unit: seconds, in: previous)
        guard currentDays.contains(where: { $0 > 0 }) || previousDays.contains(where: { $0 > 0 }) else { return nil }
        return StatsTrendInput(metric: .duration, unit: seconds, current: currentDays, previous: previousDays,
                               elapsedDays: elapsed)
    }

    // MARK: Records

    /// Race distances for running, power durations for cycling (`designs/ui-modern-foundation.md`).
    static let runningEfforts: [(meters: Double, key: String)] = [
        (1_000, "ui.stats.best.1k"), (5_000, "ui.stats.best.5k"), (10_000, "ui.stats.best.10k"),
        (21_097.5, "ui.stats.best.half"), (42_195, "ui.stats.best.marathon"),
    ]
    static let powerEfforts: [(seconds: Double, key: String)] = [
        (5, "ui.stats.best.5s"), (60, "ui.stats.best.1min"), (300, "ui.stats.best.5min"),
        (1_200, "ui.stats.best.20min"), (3_600, "ui.stats.best.60min"),
    ]

    /// All-time maxima of the selection (with the activity), then the best efforts.
    static func records(_ request: Request) -> [StatsRecordInput] {
        let controls = request.controls
        let mode = ignoreMode(controls.typeKey)
        let selected = selection(controls).selected(activities: request.activities).filter { !$0.ignore(forStats: mode) }
        var rv: [StatsRecordInput] = []
        let maxima: [(StatsRecordKind, gcFieldFlag)] = [
            (.longestDistance, .sumDistance), (.longestDuration, .sumDuration), (.mostElevation, .altitudeMeters),
        ]
        for (kind, flag) in maxima {
            var best: GCActivity?
            var bestValue = 0.0
            for activity in selected {
                let value = activity.summaryFieldValue(inStoreUnit: flag)
                if value.isFinite && value > bestValue {
                    bestValue = value
                    best = activity
                }
            }
            if let best, let field = GCField(for: flag, andActivityType: best.activityType),
               let number = best.numberWithUnit(for: field) {
                rv.append(StatsRecordInput(kind: kind, value: number, activityId: best.activityId, date: best.date))
            }
        }
        rv.append(contentsOf: bestEfforts(controls))
        return rv
    }

    /// Values of the all-time best rolling curves at fixed points. The activity is found on
    /// tap (`bestActivity`), since it reads one month of tracks.
    static func bestEfforts(_ controls: StatsControls) -> [StatsRecordInput] {
        guard controls.typeKey != GC_TYPE_ALL else { return [] }
        let typeKey = fieldTypeKey(controls)
        let bundle = Bundle.main
        func nearest(_ rows: TrackGraphSeries, _ x: Double, tolerance: Double) -> Double? {
            var best: (distance: Double, value: Double)?
            for (index, rowX) in rows.x.enumerated() {
                guard let value = rows.y[index] else { continue }
                let distance = abs(rowX - x)
                if distance <= tolerance && (best == nil || distance < best!.distance) {
                    best = (distance, value)
                }
            }
            return best?.value
        }
        var rv: [StatsRecordInput] = []
        if typeKey == GC_TYPE_RUNNING,
           let serie = GCModernStatsBridge.bestRollingAllTime(flag: .weightedMeanSpeed, activityType: typeKey),
           let mps = GCUnit(forKey: "mps"), let meter = GCUnit(forKey: "meter"), let second = GCUnit(forKey: "second") {
            let rows = TrackGraphSeries(serie: serie).converted(to: mps).convertedX(to: meter)
            let paceUnit = GCField(for: .weightedMeanSpeed, andActivityType: typeKey)?.unit()
            for effort in runningEfforts {
                guard let speed = nearest(rows, effort.meters, tolerance: 15), speed > 0 else { continue }
                let pace = GCNumberWithUnit(unit: mps, andValue: speed)
                rv.append(StatsRecordInput(kind: .bestEffort(StatsBestEffortKey(flag: .weightedMeanSpeed, typeKey: typeKey, x: effort.meters)),
                                           label: L10n.string(effort.key, bundle: bundle),
                                           value: GCNumberWithUnit(unit: second, andValue: effort.meters / speed),
                                           secondary: paceUnit.map { pace.convert(to: $0) } ?? pace))
            }
        }
        if typeKey == GC_TYPE_CYCLING,
           let serie = GCModernStatsBridge.bestRollingAllTime(flag: .power, activityType: typeKey),
           let second = GCUnit(forKey: "second") {
            let rows = TrackGraphSeries(serie: serie).convertedX(to: second)
            for effort in powerEfforts {
                guard let watts = nearest(rows, effort.seconds, tolerance: max(5, effort.seconds * 0.02)), watts > 0 else { continue }
                rv.append(StatsRecordInput(kind: .bestEffort(StatsBestEffortKey(flag: .power, typeKey: typeKey, x: effort.seconds)),
                                           label: L10n.string(effort.key, bundle: bundle),
                                           value: GCNumberWithUnit(unit: rows.unit, andValue: watts)))
            }
        }
        return rv
    }

    // MARK: Fields

    /// The Fields view, as the legacy one: every field of the selection (only the sport's
    /// own when one sport was found, else the all-sports ones), health measures included.
    static func fields(_ request: Request) -> (sections: [StatsFieldSectionInput], allFields: [GCField]) {
        let controls = request.controls
        let mode = ignoreMode(controls.typeKey)
        let stats = GCHistoryFieldSummaryStats(activities: request.activities, activityTypeSelection: selection(controls),
                                               referenceDate: controls.periodType == .rolling ? request.referenceDate : nil,
                                               ignoreMode: mode)
        let health = GCAppGlobal.health()
        if health.hasHealthData() {
            stats.add(health.measures, referenceDate: controls.periodType == .rolling ? request.referenceDate : nil)
        }
        let found = stats.foundActivityTypes
        let typeKey = found.count == 1 ? found[0] : GC_TYPE_ALL
        let all = stats.fieldData.keys.filter { $0.activityType == typeKey || $0.isHealthField() }
        let which: gcHistoryStats
        switch controls.period {
        case .week: which = .week
        case .month: which = .month
        case .year: which = .year
        case .all: which = .all
        }
        var sections: [StatsFieldSectionInput] = []
        for category in GCFields.categorizeAndOrder(Array(all)) {
            var fields: [StatsFieldInput] = []
            for field in category.fields {
                let found: GCHistoryFieldSummaryDataHolder? = stats.data(for: field)
                guard let holder = found else { continue }
                let count = Int(holder.count(which).rounded())
                guard count > 0 else { continue }
                let info = holder.relevantNumbers(histStats: which)
                fields.append(StatsFieldInput(fieldKey: field.key, name: field.displayName() ?? field.key,
                                              main: info.main, extra: info.extra, extraLabel: info.extraLabel,
                                              count: count))
            }
            let key = category.category ?? ""
            sections.append(StatsFieldSectionInput(category: key, title: key, fields: fields))
        }
        return (sections, Array(all))
    }
}

/// Which statistics of a field the Fields view shows: the total and the average for a field that sums,
/// the weighted average, or the average and the maximum.
extension GCHistoryFieldSummaryDataHolder {
    func relevantNumbers(histStats which: gcHistoryStats) -> (main: GCNumberWithUnit?, extra : GCNumberWithUnit?, extraLabel: String?) {
        var rv : (main: GCNumberWithUnit?, extra : GCNumberWithUnit?, extraLabel: String?)
        if field.canSum {
            rv.main = self.sum(withUnit: which)
            rv.extra  = self.average(withUnit: which)
            rv.extraLabel = NSLocalizedString("Avg", comment: "Summary Field Stats")
        }else if field.isWeightedAverage {
            rv.main = self.weightedAverage(withUnit: which)
        }else {
            rv.main = self.average(withUnit: which)
            
            if field.isMax {
                rv.extra = self.max(withUnit: which)
                rv.extraLabel = NSLocalizedString("Max", comment: "Summary Field Stats")
            }else{
                rv.extra = self.average(withUnit: which)
                rv.extraLabel = NSLocalizedString("Avg", comment: "Summary Field Stats")
            }
        }
        return rv
    }
}
