//  MIT License
//
//  Created on 19/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

import Foundation
import CoreLocation
import RZUtils
import RZUtilsSwift

// The full map's tap-a-point and fastest km/mile (`designs/ui-modern-foundation.md`, "Full
// map: tap a point, fastest km/mile"; issue #169). The legacy equivalents are
// `GCMapViewController.tapPoint:`, `GCMapLapInfoView` and `gcLapDisplayFastestDistanceUnit`.
//
// Pure parts (lookup, smoothing, window extraction, card text) are unit tested; the
// `make` functions at the bottom read the activity and must run off the main thread.

/// A trackpoint the full map can select.
struct MapTrackPoint {
    /// Position in `activity.trackpoints`.
    let index: Int
    let coordinate: CLLocationCoordinate2D
    /// Seconds since the first trackpoint: the x of the activity's time series.
    let elapsed: TimeInterval
    /// Distance recorded at this point, `nil` when the device recorded none.
    let distanceMeters: Double?
}

/// Every trackpoint with a valid coordinate, for the nearest-point lookup.
struct MapPointIndex {
    let points: [MapTrackPoint]

    /// Metres per degree of latitude (mean Earth radius).
    static let metersPerDegree = 6_371_008.8 * Double.pi / 180

    /// The point closest to `target`, or `nil` when the closest is further than
    /// `maxMeters` (a tap off the track clears the selection).
    ///
    /// Equirectangular distance around the target: exact enough at the scale of a tap.
    /// Where the track passes the same place twice (out and back), the closest of the two
    /// passages wins, and the first one when they are exactly as close.
    func nearest(to target: CLLocationCoordinate2D, within maxMeters: Double) -> MapTrackPoint? {
        guard !points.isEmpty, CLLocationCoordinate2DIsValid(target) else { return nil }
        let cosLat = cos(target.latitude * .pi / 180)
        var best = 0
        var bestSquared = Double.infinity
        for (i, point) in points.enumerated() {
            let dy = point.coordinate.latitude - target.latitude
            var dLon = point.coordinate.longitude - target.longitude
            if dLon > 180 {
                dLon -= 360
            } else if dLon < -180 {
                dLon += 360
            }
            let dx = dLon * cosLat
            let squared = dx * dx + dy * dy
            if squared < bestSquared {
                bestSquared = squared
                best = i
            }
        }
        let meters = bestSquared.squareRoot() * MapPointIndex.metersPerDegree
        return meters <= maxMeters ? points[best] : nil
    }

    /// The first point at or after `elapsed` (the last point when past the end).
    func point(atElapsed elapsed: TimeInterval) -> MapTrackPoint? {
        guard !points.isEmpty else { return nil }
        var low = 0
        var high = points.count - 1
        while low < high {
            let mid = (low + high) / 2
            if points[mid].elapsed < elapsed {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return points[low]
    }

    /// The track between two elapsed times, both ends included.
    func coordinates(from start: TimeInterval, to end: TimeInterval) -> [CLLocationCoordinate2D] {
        points.filter { $0.elapsed >= start && $0.elapsed <= end }.map(\.coordinate)
    }
}

/// One track field's values, ready for the lookup at a point.
struct PointValueSeries {
    let key: String
    let name: String
    let unit: GCUnit
    /// Lower is better (pace): averaged as its inverse (speed).
    let betterIsMin: Bool
    /// Seconds since the first trackpoint, increasing.
    let x: [Double]
    /// Values in `unit`. Only present values: no missing, no non-finite, no pace of 0.
    let y: [Double]

    init(key: String, name: String, unit: GCUnit, betterIsMin: Bool, x: [Double], y: [Double?]) {
        self.key = key
        self.name = name
        self.unit = unit
        self.betterIsMin = betterIsMin
        var xs: [Double] = []
        var ys: [Double] = []
        xs.reserveCapacity(x.count)
        ys.reserveCapacity(x.count)
        for (i, value) in y.enumerated() where i < x.count {
            guard let value = value, value.isFinite, x[i].isFinite, !(betterIsMin && value <= 0) else { continue }
            xs.append(x[i])
            ys.append(value)
        }
        self.x = xs
        self.y = ys
    }

    /// The mean of the values within `window / 2` either side of `elapsed`, `nil` when
    /// there is none (a pause): missing is never zero.
    ///
    /// For a lower-is-better unit (pace) the mean is taken on the inverse and inverted
    /// back, so paces average as the pace of their mean speed. A mean over samples, not
    /// time weighted: fine at one sample per second, approximate for a device that
    /// records at irregular intervals.
    func average(at elapsed: TimeInterval, window: TimeInterval) -> Double? {
        guard !x.isEmpty else { return nil }
        let from = elapsed - window / 2
        let to = elapsed + window / 2
        var low = 0
        var high = x.count
        while low < high {
            let mid = (low + high) / 2
            if x[mid] < from {
                low = mid + 1
            } else {
                high = mid
            }
        }
        var sum = 0.0
        var count = 0
        var i = low
        while i < x.count, x[i] <= to {
            sum += betterIsMin ? 1 / y[i] : y[i]
            count += 1
            i += 1
        }
        guard count > 0 else { return nil }
        let mean = sum / Double(count)
        return betterIsMin ? 1 / mean : mean
    }
}

/// What the full map's bottom card shows for a tapped point.
struct MapPointCard {
    /// "14:05 · 3.21 km": elapsed time and distance at the point.
    let title: String
    let values: [ActivityDetailModel.MetricRow]
    /// "10 s average".
    let footnote: String
    let coordinate: CLLocationCoordinate2D
}

/// The fastest km or mile of the activity, outlined on the full map.
struct FastestWindow {
    /// "Fastest km".
    let title: String
    /// Time over the distance, which is also the pace per km or mile.
    let time: String
    /// "From 3.20 km · 14:05": where the window starts.
    let subtitle: String
    let track: [CLLocationCoordinate2D]
    let start: CLLocationCoordinate2D
    let end: CLLocationCoordinate2D
}

/// Everything the full map needs to answer a tap. Built once per activity.
struct MapSelectionData {
    static let window: TimeInterval = 10

    let index: MapPointIndex
    let series: [PointValueSeries]
    /// Display unit for distances (km or mile, in the global system).
    let distanceUnit: GCUnit?
    let strings: Strings

    struct Strings {
        let average: String
        let fastestKm: String
        let fastestMile: String
        let fastestNone: String
        let from: String

        static func forLocale(_ locale: Locale) -> Strings {
            let bundle = L10n.bundle(for: locale)
            return Strings(average: L10n.string("ui.map.point.average", bundle: bundle),
                           fastestKm: L10n.string("ui.map.fastest.km", bundle: bundle),
                           fastestMile: L10n.string("ui.map.fastest.mile", bundle: bundle),
                           fastestNone: L10n.string("ui.map.fastest.none", bundle: bundle),
                           from: L10n.string("ui.map.fastest.from", bundle: bundle))
        }
    }

    /// The card for a tapped point: the gradient field first, then the others in the
    /// activity's order; fields with no value near the point are left out.
    func card(for point: MapTrackPoint, firstKey: String?, formatter: MetricFormatter) -> MapPointCard {
        let ordered = series.filter { $0.key == firstKey } + series.filter { $0.key != firstKey }
        let values = ordered.compactMap { serie -> ActivityDetailModel.MetricRow? in
            guard let value = serie.average(at: point.elapsed, window: MapSelectionData.window),
                  let text = formatter.format(GCNumberWithUnit(unit: serie.unit, andValue: value)) else { return nil }
            return ActivityDetailModel.MetricRow(label: serie.name, value: text)
        }
        return MapPointCard(title: position(elapsed: point.elapsed, meters: point.distanceMeters, formatter: formatter),
                            values: values,
                            footnote: strings.average,
                            coordinate: point.coordinate)
    }

    /// "14:05 · 3.21 km", or just the time when there is no distance.
    func position(elapsed: TimeInterval, meters: Double?, formatter: MetricFormatter) -> String {
        var parts: [String] = []
        if let second = GCUnit(forKey: "second"),
           let time = formatter.format(GCNumberWithUnit(unit: second, andValue: elapsed)) {
            parts.append(time.text)
        }
        if let meters = meters, meters > 0, let meter = GCUnit(forKey: "meter"), let unit = distanceUnit,
           let distance = formatter.format(GCNumberWithUnit(unit: meter, andValue: meters).convert(to: unit)) {
            parts.append(distance.text)
        }
        return parts.joined(separator: " · ")
    }

    /// Whether the fastest window is over a mile (else a km), from the distance unit.
    var fastestIsMile: Bool { distanceUnit?.key == "mile" }

    /// "Fastest km" or "Fastest mile".
    var fastestTitle: String { fastestIsMile ? strings.fastestMile : strings.fastestKm }

    /// Length of the fastest window in metres: 1 km or 1 mile.
    var fastestMeters: Double {
        guard fastestIsMile, let meter = GCUnit(forKey: "meter"), let mile = GCUnit(forKey: "mile") else { return 1_000 }
        return GCNumberWithUnit(unit: mile, andValue: 1).convert(to: meter).value
    }

    /// The fastest window from its start and end (seconds since the first trackpoint)
    /// and the time it took. `nil` when the window is empty.
    func fastest(start: TimeInterval, end: TimeInterval, duration: TimeInterval,
                 formatter: MetricFormatter) -> FastestWindow? {
        guard end > start, duration > 0,
              let first = index.point(atElapsed: start) else { return nil }
        let track = index.coordinates(from: start, to: end)
        guard track.count > 1, let second = GCUnit(forKey: "second"),
              let time = formatter.format(GCNumberWithUnit(unit: second, andValue: duration)) else { return nil }
        let subtitle = String(format: strings.from, position(elapsed: start, meters: first.distanceMeters, formatter: formatter))
        return FastestWindow(title: fastestTitle,
                             time: time.text,
                             subtitle: subtitle,
                             track: track,
                             start: track[0],
                             end: track[track.count - 1])
    }
}

// MARK: - Reading the activity

extension MapSelectionData {

    /// Reads the trackpoints and every graphable track field. Loads the trackpoints if
    /// needed, so call it off the main thread.
    static func make(activity: GCActivity, locale: Locale) -> MapSelectionData? {
        guard let trackpoints = activity.trackpoints, let start = trackpoints.first?.time else { return nil }
        var points: [MapTrackPoint] = []
        points.reserveCapacity(trackpoints.count)
        var anyDistance = false
        for (i, point) in trackpoints.enumerated() where point.validCoordinate {
            let coordinate = point.coordinate2D
            guard CLLocationCoordinate2DIsValid(coordinate), !(coordinate.latitude == 0 && coordinate.longitude == 0) else { continue }
            let distance = point.distanceMeters
            anyDistance = anyDistance || distance > 0
            points.append(MapTrackPoint(index: i, coordinate: coordinate,
                                        elapsed: point.time.timeIntervalSince(start),
                                        distanceMeters: distance > 0 ? distance : nil))
        }
        guard !points.isEmpty else { return nil }

        let series = ActivityMapModel.gradientFields(for: activity).compactMap { field -> PointValueSeries? in
            guard activity.hasTrack(for: field) else { return nil }
            let displayUnit = activity.displayUnit(for: field).forGlobalSystem()
            // Converted copy, as `ActivityMapModel.make`: never convert the cached serie in place.
            let raw = activity.timeSerie(for: field)
            let converted: GCStatsDataSerieWithUnit? = raw.dataSerieConverted(to: displayUnit)
            let serie = converted ?? raw
            let data: GCStatsDataSerie = serie.serie
            let count = Int(data.count())
            guard count > 0 else { return nil }
            var xs: [Double] = []
            var ys: [Double?] = []
            xs.reserveCapacity(count)
            ys.reserveCapacity(count)
            for i in 0..<count {
                // A point with no value (a stop) is missing, not 0 (as `TrackChartBuilder.points`).
                guard let p = data[UInt(i)] else { continue }
                xs.append(p.x_data)
                ys.append(p.hasValue ? p.y_data : nil)
            }
            let rv = PointValueSeries(key: field.key, name: field.displayName() ?? field.key, unit: serie.unit,
                                      betterIsMin: serie.unit.betterIsMin(), x: xs, y: ys)
            return rv.x.isEmpty ? nil : rv
        }

        return MapSelectionData(index: MapPointIndex(points: points),
                                series: series,
                                distanceUnit: anyDistance ? activity.distanceDisplayUnit.forGlobalSystem() : nil,
                                strings: .forLocale(locale))
    }

    /// The fastest km or mile, with the legacy calculation
    /// (`calculatedRollingLapFor:match:compare:`). Off the main thread.
    func makeFastest(activity: GCActivity, formatter: MetricFormatter) -> FastestWindow? {
        guard distanceUnit != nil, let start = activity.trackpoints?.first?.time else { return nil }
        // Usually [before the window, the window, after the window]; one legacy error path
        // returns only [the window, after the window]. Either way the window is the
        // second to last lap, starting at its time, and the last one starts where it ends.
        let laps: [GCLap]? = activity.calculatedRollingLap(for: fastestMeters,
                                                           match: activity.matchDistanceBlockEqual(),
                                                           compare: activity.compareSpeedBlock())
        guard let laps = laps, laps.count >= 2,
              let windowStart = laps[laps.count - 2].time, let windowEnd = laps[laps.count - 1].time else {
            RZSLog.info("no fastest \(fastestMeters) m window for \(activity.activityId)")
            return nil
        }
        let window = fastest(start: windowStart.timeIntervalSince(start),
                             end: windowEnd.timeIntervalSince(start),
                             duration: laps[laps.count - 2].elapsed,
                             formatter: formatter)
        if window == nil {
            RZSLog.info("empty fastest \(fastestMeters) m window for \(activity.activityId)")
        }
        return window
    }
}
