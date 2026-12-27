//  MIT License
//
//  Created on 01/12/2026 for ConnectStats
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

/// What a map provider draws for one activity (`designs/ui-modernization.md` §4.6).
///
/// All the map logic lives here and in `ActivityMapBuilder` (gradient buckets, lap
/// markers, bounds), so a provider (`AppleActivityMap` today, maybe Google later) only
/// draws.
struct ActivityMapModel {

    /// A stretch of the track drawn in one colour.
    struct Segment: Identifiable {
        let id: Int
        let coordinates: [CLLocationCoordinate2D]
        /// Gradient bucket, `0 ..< bucketCount`, slow/low to fast/high (already inverted
        /// for units where lower is better, e.g. pace). `nil` when there is no gradient
        /// field: drawn in the plain track colour.
        let bucket: Int?
    }

    struct LapMarker: Identifiable {
        /// Lap index.
        let id: Int
        let title: String
        let coordinate: CLLocationCoordinate2D
    }

    enum MapType: Int, CaseIterable {
        case standard, satellite, hybrid
    }

    let activityId: String
    let segments: [Segment]
    let bucketCount: Int
    let laps: [LapMarker]
    /// The compare activity's track, drawn behind in a neutral colour.
    let compareTrack: [CLLocationCoordinate2D]?
    /// Field the gradient shows, e.g. "Heart Rate". `nil` for a plain track.
    let gradientFieldName: String?
    /// Legend: the value at the low and high end of the gradient, formatted.
    let legend: (low: String, high: String)?
    let southWest: CLLocationCoordinate2D
    let northEast: CLLocationCoordinate2D

    var isEmpty: Bool { segments.isEmpty }

    /// A map without a track, to show where a photo of an indoor activity was taken.
    static func empty(activityId: String) -> ActivityMapModel {
        let zero = CLLocationCoordinate2D(latitude: 0, longitude: 0)
        return ActivityMapModel(activityId: activityId, segments: [], bucketCount: 0, laps: [], compareTrack: nil,
                                gradientFieldName: nil, legend: nil, southWest: zero, northEast: zero)
    }

    var center: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: (southWest.latitude + northEast.latitude) / 2,
                               longitude: (southWest.longitude + northEast.longitude) / 2)
    }
}

extension GCTrackPoint {
    /// Index of the point's lap, `nil` when it is in no lap. Read this, never
    /// `Int(lapIndex)`: `remapLapIndex:` stores -1 in the unsigned `lapIndex` for a point
    /// outside every compound lap (zones, best rolling), which traps in `Int(_:)`.
    var lapNumber: Int? {
        let index = Int(bitPattern: lapIndex)
        return index >= 0 ? index : nil
    }
}

/// One track point as the map builder sees it.
struct TrackSample {
    let coordinate: CLLocationCoordinate2D
    /// `nil` when the point is in no lap.
    let lapIndex: Int?
    /// Gradient field value in its display unit, `nil` when missing.
    let value: Double?
}

/// Pure builder: samples → segments, lap markers and bounds.
struct ActivityMapBuilder {
    /// Colours along the gradient. The provider maps each bucket to a theme token.
    var bucketCount = 4
    /// Above this many valid points the track is thinned (every n-th point), as the
    /// legacy map does with `CONFIG_FASTER_MAPS`.
    var maxPoints = 2_000
    /// The field is noisy (`GCField.isNoisy`): smooth over this many samples before
    /// bucketing, as the legacy map (10).
    var movingAverage = 0
    /// Lower is better (pace): invert the buckets so "fast" keeps the same colour.
    var betterIsMin = false

    struct Output {
        let segments: [ActivityMapModel.Segment]
        let laps: [(index: Int, coordinate: CLLocationCoordinate2D)]
        let thresholds: (low: Double, high: Double)?
        let southWest: CLLocationCoordinate2D
        let northEast: CLLocationCoordinate2D
    }

    func build(_ samples: [TrackSample]) -> Output {
        let valid = samples.filter { CLLocationCoordinate2DIsValid($0.coordinate) && !($0.coordinate.latitude == 0 && $0.coordinate.longitude == 0) }
        guard !valid.isEmpty else {
            let zero = CLLocationCoordinate2D(latitude: 0, longitude: 0)
            return Output(segments: [], laps: [], thresholds: nil, southWest: zero, northEast: zero)
        }
        // Smooth over every valid point first (as the legacy map), then thin. A pace of 0
        // or below (a stop) is missing, smoothed or not: never the "fastest" colour.
        let allValues = smoothed(valid.map { value in
            guard let v = value.value, v.isFinite, !(betterIsMin && v <= 0) else { return nil }
            return v
        })
        let step = valid.count > maxPoints ? Int((Double(valid.count) / Double(maxPoints)).rounded(.up)) : 1
        var points: [TrackSample] = []
        var values: [Double?] = []
        points.reserveCapacity(valid.count / step + 2)
        values.reserveCapacity(valid.count / step + 2)
        // Keep the first point of each lap too, so every lap gets its marker.
        for (i, sample) in valid.enumerated()
        where i % step == 0 || i == valid.count - 1 || (i > 0 && valid[i - 1].lapIndex != sample.lapIndex) {
            points.append(sample)
            values.append(allValues[i])
        }

        // Bounds over the whole track.
        var sw = points[0].coordinate
        var ne = points[0].coordinate
        for p in points {
            sw.latitude = min(sw.latitude, p.coordinate.latitude)
            sw.longitude = min(sw.longitude, p.coordinate.longitude)
            ne.latitude = max(ne.latitude, p.coordinate.latitude)
            ne.longitude = max(ne.longitude, p.coordinate.longitude)
        }

        // Lap markers at the first point of each lap. A zone is entered many times, but is
        // one lap: one marker.
        var laps: [(index: Int, coordinate: CLLocationCoordinate2D)] = []
        var marked: Set<Int> = []
        for p in points {
            if let lap = p.lapIndex, marked.insert(lap).inserted {
                laps.append((lap, p.coordinate))
            }
        }

        // Gradient: smoothed values, quantile thresholds, one bucket per point.
        let present = values.compactMap { $0 }.sorted()
        var thresholds: [Double] = []
        if present.count >= bucketCount, bucketCount > 1 {
            for k in 1..<bucketCount {
                let index = min(present.count - 1, (present.count * k) / bucketCount)
                thresholds.append(present[index])
            }
        }
        func bucket(_ value: Double?) -> Int? {
            guard !thresholds.isEmpty, let value = value else { return nil }
            var b = thresholds.firstIndex(where: { value < $0 }) ?? thresholds.count
            if betterIsMin {
                b = bucketCount - 1 - b
            }
            return b
        }

        // Consecutive points with the same bucket form one segment. Each new segment
        // starts at the previous segment's last point so the line has no gap.
        var segments: [ActivityMapModel.Segment] = []
        var current: [CLLocationCoordinate2D] = []
        var currentBucket: Int?? = .none
        for (i, p) in points.enumerated() {
            let b = bucket(values[i])
            if let cb = currentBucket, cb != b {
                segments.append(.init(id: segments.count, coordinates: current, bucket: cb))
                current = [current.last ?? p.coordinate]
            }
            currentBucket = .some(b)
            current.append(p.coordinate)
        }
        if let cb = currentBucket, current.count > 1 {
            segments.append(.init(id: segments.count, coordinates: current, bucket: cb))
        }

        let range: (low: Double, high: Double)? = present.isEmpty ? nil : (present.first!, present.last!)
        return Output(segments: segments, laps: laps, thresholds: range, southWest: sw, northEast: ne)
    }

    /// Trailing moving average over `movingAverage` present values; missing stays missing.
    /// For a lower-is-better unit (pace) the average is taken on the inverse (speed) and
    /// inverted back, so 10 paces smooth to the pace of their mean speed, never to the
    /// mean of the paces. A pace of 0 or below is treated as missing.
    ///
    /// Same window as legacy `GCMapRouteLogic` on purpose: a number of samples, not a
    /// time, and not reset across gaps. It only drives colours and the legend range; do
    /// not use it as a time-weighted mean.
    func smoothed(_ values: [Double?]) -> [Double?] {
        guard movingAverage > 1 else { return values }
        var window: [Double] = []
        var sum = 0.0
        return values.map { value in
            guard let value = value, value.isFinite else { return nil }
            let x: Double
            if betterIsMin {
                guard value > 0 else { return nil }
                x = 1 / value
            } else {
                x = value
            }
            window.append(x)
            sum += x
            if window.count > movingAverage {
                sum -= window.removeFirst()
            }
            let mean = sum / Double(window.count)
            return betterIsMin ? 1 / mean : mean
        }
    }
}

// MARK: - Reading the activity

extension ActivityMapModel {

    /// The track fields the full map can colour by, in the activity's order.
    static func gradientFields(for activity: GCActivity) -> [GCField] {
        activity.availableTrackFields().filter { $0.validForGraph }
    }

    /// Reads the trackpoints and builds the model. Loads the trackpoints if needed, so
    /// call it off the main thread (the store uses `GCAppGlobal.worker()`).
    ///
    /// - Parameters:
    ///   - field: gradient field; `nil` draws a plain track.
    ///   - compare: compare activity, drawn behind.
    static func make(activity: GCActivity, field: GCField?, compare: GCActivity?,
                     system: gcUnitSystem, locale: Locale) -> ActivityMapModel? {
        guard let points = activity.trackpoints, !points.isEmpty else {
            return nil
        }
        var builder = ActivityMapBuilder()
        var values: [Double?] = Array(repeating: nil, count: points.count)
        var unit: GCUnit?
        if let field = field, activity.hasTrack(for: field) {
            let displayUnit = activity.displayUnit(for: field).forGlobalSystem()
            // Converted copy: `timeSerie` can return the activity's cached calculated
            // serie, which converting in place would change for every other reader.
            let raw = activity.timeSerie(for: field)
            let converted: GCStatsDataSerieWithUnit? = raw.dataSerieConverted(to: displayUnit)
            let serie = converted ?? raw
            unit = serie.unit
            builder.betterIsMin = serie.unit.betterIsMin()
            builder.movingAverage = field.isNoisy ? 10 : 0
            // Same lookup as GCMapRouteLogic: the serie is indexed by seconds since the
            // first trackpoint; take the first serie point at or after each trackpoint.
            let data: GCStatsDataSerie = serie.serie
            let count = Int(data.count())
            if count > 0, let start = points.first?.time {
                var index = 0
                for (i, point) in points.enumerated() {
                    let x = point.time.timeIntervalSince(start)
                    while index < count - 1, let p = data[UInt(index)], p.x_data < x {
                        index += 1
                    }
                    // A stop has a point with no value (its y is 0): missing, not 0.
                    if let p = data[UInt(index)], p.hasValue, p.y_data.isFinite {
                        values[i] = p.y_data
                    }
                }
            }
        }
        let samples = points.enumerated().compactMap { i, point -> TrackSample? in
            guard point.validCoordinate else { return nil }
            return TrackSample(coordinate: point.coordinate2D, lapIndex: point.lapNumber, value: values[i])
        }
        let output = builder.build(samples)
        guard !output.segments.isEmpty else {
            return nil
        }

        var compareTrack: [CLLocationCoordinate2D]?
        if let compare = compare, let comparePoints = compare.trackpoints {
            let coords = comparePoints.filter { $0.validCoordinate }.map { $0.coordinate2D }
            let step = coords.count > builder.maxPoints
                ? Int((Double(coords.count) / Double(builder.maxPoints)).rounded(.up)) : 1
            compareTrack = stride(from: 0, to: coords.count, by: step).map { coords[$0] }
        }

        let bundle = L10n.bundle(for: locale)
        let lapFormat = L10n.string(activity.isSki() ? "ui.detail.lap.run" : "ui.detail.lap.lap", bundle: bundle)
        let laps = output.laps.map { LapMarker(id: $0.index, title: String(format: lapFormat, $0.index + 1), coordinate: $0.coordinate) }

        var legend: (low: String, high: String)?
        if let range = output.thresholds, let unit = unit {
            let formatter = MetricFormatter(system: system, locale: locale)
            if let low = formatter.format(GCNumberWithUnit(unit: unit, andValue: range.low)),
               let high = formatter.format(GCNumberWithUnit(unit: unit, andValue: range.high)) {
                legend = builder.betterIsMin ? (high.text, low.text) : (low.text, high.text)
            }
        }

        return ActivityMapModel(activityId: activity.activityId,
                                segments: output.segments,
                                bucketCount: builder.bucketCount,
                                laps: laps.count > 1 ? laps : [],
                                compareTrack: compareTrack,
                                gradientFieldName: unit == nil ? nil : field?.displayName(),
                                legend: legend,
                                southWest: output.southWest,
                                northEast: output.northEast)
    }
}
