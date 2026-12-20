//  MIT License
//
//  Created on 03/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils

/// Reads what `TrackGraphBuilder` needs from an activity, through the legacy engine
/// (`GCActivity+Series`, `GCActivity+CalculatedTracks`, `GCTrackStats` logic). No
/// statistic is reimplemented here: histogram, zones, best rolling, cumulative difference
/// and the scatter pairing are the legacy ones.
///
/// Loads the trackpoints if needed and computes calculated tracks synchronously: call it
/// off the main thread (the store uses `GCAppGlobal.worker()`).
enum TrackGraphSource {

    /// Fields with a rolling best and a histogram in the legacy track graph
    /// (`GCTrackFieldChoices allTrackFieldChoicesWithActivity:`), not for swims.
    static let bestRollingFlags: [gcFieldFlag] = [.weightedMeanSpeed, .weightedMeanHeartRate, .power]

    static func data(activity: GCActivity, config: TrackGraphConfig, compare: GCActivity?) -> TrackGraphData? {
        guard activity.trackpointsReadyOrLoad(), let points = activity.trackpoints, let first = points.first else {
            return nil
        }
        let fields = ActivityMapModel.gradientFields(for: activity)
        let field = config.fieldKey.flatMap { key in fields.first { $0.key == key } }
            ?? TrackChartBuilder.defaultField(in: fields, activityType: activity.activityType)
        guard let field else {
            return nil
        }
        let distanceAxis = config.distanceAxis
        let distanceUnit = activity.distanceDisplayUnit.forGlobalSystem()

        // x of every trackpoint, as the series compute it (`trackSerieForField:`).
        let trackX: [Double] = points.map { point in
            distanceAxis ? meters(point.distanceMeters, to: distanceUnit) : point.time.timeIntervalSince(first.time)
        }

        let main = TrackGraphData.Field(key: field.key, name: name(field), isNoisy: field.isNoisy,
                                        rows: rows(activity, field, distanceAxis: distanceAxis, distanceUnit: distanceUnit))
        var second: TrackGraphData.Field?
        if let key = config.secondKey, key != field.key, let other = fields.first(where: { $0.key == key }) {
            second = .init(key: other.key, name: name(other), isNoisy: other.isNoisy,
                           rows: rows(activity, other, distanceAxis: distanceAxis, distanceUnit: distanceUnit))
        }

        let end = trackX.last ?? 0
        let lapStarts = lapStarts(lapIndices: points.map { $0.lapNumber ?? -1 }, trackX: trackX,
                                  lapCount: Int(activity.lapCount()), end: end)

        var lengths: [TrackChartSpecBuilder.Length] = []
        if activity.garminSwimAlgorithm {
            lengths = points.indices.map { i in
                let point = points[i]
                return .init(start: trackX[i], end: i + 1 < points.count ? trackX[i + 1] : end,
                             stroke: point.active ? Int(point.directSwimStroke.rawValue) : nil)
            }
        }

        // `.auto` window, on the time serie as the legacy estimate.
        var autoWindow = 0
        if field.isNoisy {
            let timeRows = distanceAxis ? rows(activity, field, distanceAxis: false, distanceUnit: distanceUnit) : main.rows
            autoWindow = TrackGraphSeries.estimatedWindow(x: timeRows.x)
        }

        var compareRows: TrackGraphSeries?
        if let compare, compare.trackpointsReadyOrLoad(), compare.hasTrack(for: field) {
            compareRows = rows(compare, field, distanceAxis: distanceAxis, distanceUnit: distanceUnit, unit: main.rows.unit)
        }

        let isSwim = activity.activityType == GC_TYPE_SWIMMING
        let zoneCalculator = GCAppGlobal.health().zoneCalculator(for: field)
        var views: [TrackGraphConfig.View] = [.line]
        if !isSwim && bestRollingFlags.contains(field.fieldFlag) {
            views += [.rollingBest, .histogram]
        }
        if zoneCalculator != nil {
            views.append(.zones)
        }
        if compare != nil {
            views.append(.compare)
        }

        var data = TrackGraphData(activityId: activity.activityId, fields: fields.map { .init(key: $0.key, name: name($0)) },
                                  main: main, second: second, compare: compareRows, trackX: trackX,
                                  lapStarts: lapStarts, end: end, lengths: lengths, autoWindow: autoWindow, views: views)

        switch views.contains(config.view) ? config.view : .line {
        case .line:
            if config.secondRole == .scatter, let second {
                data.scatter = scatter(main: main, second: second, data: data, config: config)
            }
        case .rollingBest:
            data.rollingBest = rollingBest(activity, field)
        case .histogram:
            let serie = activity.timeSerie(for: field)
            let converted: GCStatsDataSerieWithUnit? = serie.dataSerieConverted(to: main.rows.unit)
            if let histogram = (converted ?? serie).histogram(with: 30) {
                data.histogram = rows(of: histogram.serie, unit: GCUnit.dimensionless(), xUnit: main.rows.unit)
            }
        case .zones:
            if let zoneCalculator {
                data.zones = zones(activity, field, calculator: zoneCalculator, unit: main.rows.unit, lapIndex: config.lapIndex)
            }
        case .compare:
            if let compare {
                let difference = activity.cumulativeDifferenceSerie(with: compare, timeAxis: !distanceAxis)
                var ahead = TrackGraphSeries(serie: difference)
                if distanceAxis {
                    ahead = ahead.convertedX(to: distanceUnit)
                }
                data.cumulativeDifference = ahead
            }
        }
        return data
    }

    // MARK: Laps

    /// The start x of every lap: its first trackpoint. A lap with no trackpoint starts where
    /// the next one does (`end` if none follows), so its band is empty and its neighbours
    /// keep their ranges. Indices stay lap indices.
    static func lapStarts(lapIndices: [Int], trackX: [Double], lapCount: Int, end: Double) -> [Double] {
        var starts: [Double?] = Array(repeating: nil, count: max(lapCount, 0))
        for (i, lap) in zip(lapIndices.indices, lapIndices) where lap >= 0 && lap < starts.count && starts[lap] == nil {
            starts[lap] = trackX[i]
        }
        var next = end
        for lap in starts.indices.reversed() {
            if let start = starts[lap] {
                next = start
            } else {
                starts[lap] = next
            }
        }
        return starts.map { $0 ?? end }
    }

    // MARK: Series

    static func name(_ field: GCField) -> String {
        field.displayName() ?? field.key
    }

    static func meters(_ value: Double, to unit: GCUnit) -> Double {
        guard let meter = GCUnit(forKey: "meter") else { return value }
        return meter.convert(value, to: unit)
    }

    /// The field over time or distance, in its display unit (or `unit`), distance x in km
    /// or miles. A converted copy: `timeSerie` can return the activity's cached calculated
    /// serie, which converting in place would change for every other reader.
    static func rows(_ activity: GCActivity, _ field: GCField, distanceAxis: Bool, distanceUnit: GCUnit,
                     unit: GCUnit? = nil) -> TrackGraphSeries {
        let raw = distanceAxis ? activity.distanceSerie(for: field) : activity.timeSerie(for: field)
        let display = unit ?? activity.displayUnit(for: field).forGlobalSystem()
        let converted: GCStatsDataSerieWithUnit? = raw.dataSerieConverted(to: display)
        var rv = TrackGraphSeries(serie: converted ?? raw)
        if distanceAxis {
            rv = rv.convertedX(to: distanceUnit)
        }
        return rv
    }

    static func rows(of serie: GCStatsDataSerie, unit: GCUnit, xUnit: GCUnit) -> TrackGraphSeries {
        var xs: [Double] = []
        var ys: [Double?] = []
        for i in 0..<Int(serie.count()) {
            guard let p = serie[UInt(i)], p.x_data.isFinite else { continue }
            xs.append(p.x_data)
            ys.append(p.hasValue && p.y_data.isFinite ? p.y_data : nil)
        }
        var rv = TrackGraphSeries(x: xs, y: ys, unit: unit, xUnit: xUnit)
        rv.sortByX()
        return rv
    }

    /// Recorded rows only, for the legacy analyses that do not know missing values.
    static func recorded(_ rows: TrackGraphSeries) -> GCStatsDataSerieWithUnit {
        let kept = rows.x.indices.filter { rows.y[$0] != nil }
        return TrackGraphSeries(x: kept.map { rows.x[$0] }, y: kept.map { rows.y[$0] },
                                unit: rows.unit, xUnit: rows.xUnit).legacySerie()
    }

    /// The legacy scatter (`GCTrackStats setupForField:xField:`): both series reduced to
    /// their common range, paired by interpolation, and the regression line.
    static func scatter(main: TrackGraphData.Field, second: TrackGraphData.Field, data: TrackGraphData,
                        config: TrackGraphConfig) -> (xy: GCStatsDataSerieWithUnit, regression: TrackGraphSeries?)? {
        let mainWindow = TrackGraphBuilder.window(config.smoothing, noisy: main.isNoisy, auto: data.autoWindow)
        let secondWindow = config.smoothing == .off || !second.isNoisy ? 0 : TrackGraphBuilder.secondWindow
        let y = recorded(TrackGraphBuilder.prepared(main.rows, trackX: data.trackX, window: mainWindow))
        let x = recorded(TrackGraphBuilder.prepared(second.rows, trackX: data.trackX, window: secondWindow))
        GCStatsDataSerieWithUnit.reduce(toCommonRange: y, and: x)
        guard let xy = GCStatsInterpFunction.xySerieWithUnitFor(x: x, andY: y) else { return nil }
        var regression: TrackGraphSeries?
        if xy.count() > 1 {
            if let line = xy.serie.regression()?.valueForX(in: xy.serie) {
                line.sortByX()
                regression = rows(of: line, unit: main.rows.unit, xUnit: second.rows.unit)
            }
        }
        return (xy, regression)
    }

    /// Best rolling curve and its standardized version (`GCTrackStats`, rolling best style).
    static func rollingBest(_ activity: GCActivity, _ field: GCField) -> (curve: TrackGraphSeries, standardized: TrackGraphSeries?)? {
        guard let bestField = field.correspondingBestRolling(),
              let best = activity.calculatedSerie(for: bestField, thread: nil) else {
            return nil
        }
        // Copies in the global system: legacy converted the cached serie in place.
        func global(_ serie: GCStatsDataSerieWithUnit) -> TrackGraphSeries {
            let converted: GCStatsDataSerieWithUnit? = serie.dataSerieConverted(to: serie.unit.forGlobalSystem())
            return TrackGraphSeries(serie: converted ?? serie)
        }
        let standardized = activity.standardizedBestRollingTrack(field, thread: nil).map(global)
        return (global(best), standardized)
    }

    /// Time in each zone, for the activity, and for one lap over it (`GCTrackStats` with a
    /// zone calculator). x is the zone number, from 1.
    static func zones(_ activity: GCActivity, _ field: GCField, calculator: GCHealthZoneCalculator, unit: GCUnit,
                      lapIndex: Int?) -> (total: TrackGraphSeries, lap: TrackGraphSeries?)? {
        let raw = activity.timeSerie(for: field)
        let converted: GCStatsDataSerieWithUnit? = raw.dataSerieConverted(to: unit)
        let serie = converted ?? raw
        guard let buckets = calculator.bucketSerie(with: serie.unit), let total = serie.bucket(with: buckets) else {
            return nil
        }
        func zoneRows(_ result: GCStatsDataSerieWithUnit) -> TrackGraphSeries {
            var rv = rows(of: result.serie, unit: GCUnit(forKey: "second")!, xUnit: GCUnit.dimensionless())
            rv.x = rv.x.map { $0 + 1 }
            return rv
        }
        var lap: TrackGraphSeries?
        if let lapIndex, lapIndex >= 0 {
            let highlight = activity.highlightSerie(forLap: UInt(lapIndex), timeAxis: true)
            if let part = serie.filterForNonZero(in: highlight).bucket(with: buckets) {
                lap = zoneRows(part)
            }
        }
        return (zoneRows(total), lap)
    }
}
