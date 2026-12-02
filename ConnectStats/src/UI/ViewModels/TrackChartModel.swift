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
import RZUtils

/// The detail screen's chart card: one track field over elapsed time.
///
/// **Provisional.** The track graph screens (presets, smoothing, x field, axis flip) are
/// to be designed with the owner before they are rebuilt (issue #122, second PR). This
/// card only replaces the legacy inline graph cell: one field, a field picker, the
/// compare activity behind, tap to open the (legacy) track graph.
struct TrackChartModel {

    struct Point: Identifiable, Hashable {
        /// Index in the unthinned series: two samples can share an elapsed minute.
        var id: Int = 0
        /// Elapsed minutes since the first point.
        let x: Double
        /// Value in the field's display unit.
        let y: Double
    }

    struct FieldChoice: Hashable, Identifiable {
        var id: String { key }
        let key: String
        let name: String
    }

    let activityId: String
    let fieldKey: String
    let fieldName: String
    /// Unit abbreviation for the axis, e.g. "bpm", "min/km".
    let unit: String
    /// Lower is better (pace): the y axis is reversed so "faster" is up, as in the legacy graphs.
    let reversed: Bool
    let points: [Point]
    let comparePoints: [Point]
    let fields: [FieldChoice]
}

enum TrackChartBuilder {

    /// Points kept for the card: the series is **thinned** (every n-th point), never
    /// averaged: averaging a pace series would give a wrong pace.
    static let maxPoints = 400

    /// Every n-th value, plus the last one.
    static func thinned(_ points: [TrackChartModel.Point], max: Int = maxPoints) -> [TrackChartModel.Point] {
        guard points.count > max, max > 1 else { return points }
        let step = Int((Double(points.count) / Double(max)).rounded(.up))
        var rv: [TrackChartModel.Point] = []
        rv.reserveCapacity(max + 1)
        for (i, p) in points.enumerated() where i % step == 0 {
            rv.append(p)
        }
        if let last = points.last, rv.last != last {
            rv.append(last)
        }
        return rv
    }

    /// Points of a `timeSerie` (x in seconds), finite values only. A point with no value (a
    /// stop) has y = 0 in the legacy engine: skipped, never plotted as 0. Nor is a pace of 0
    /// or below.
    static func points(of serie: GCStatsDataSerieWithUnit) -> [TrackChartModel.Point] {
        let data: GCStatsDataSerie = serie.serie
        let count = Int(data.count())
        let skipNonPositive = serie.unit.betterIsMin()
        var rv: [TrackChartModel.Point] = []
        rv.reserveCapacity(count)
        for i in 0..<count {
            guard let p = data[UInt(i)], p.hasValue, p.y_data.isFinite, p.x_data.isFinite else { continue }
            if skipNonPositive && p.y_data <= 0 { continue }
            rv.append(TrackChartModel.Point(id: i, x: p.x_data / 60, y: p.y_data))
        }
        return rv
    }

    /// The default field: speed/pace when recorded, else heart rate, else the first one.
    static func defaultField(in fields: [GCField], activityType: String) -> GCField? {
        for flag in [gcFieldFlag.weightedMeanSpeed, .weightedMeanHeartRate, .power] {
            if let field = GCField(for: flag, andActivityType: activityType),
               let match = fields.first(where: { $0.isEqual(to: field) }) {
                return match
            }
        }
        return fields.first
    }

    /// Reads the track. Loads trackpoints if needed: call off the main thread.
    static func make(activity: GCActivity, fieldKey: String?, compare: GCActivity?) -> TrackChartModel? {
        guard activity.trackpoints?.isEmpty == false else {
            return nil
        }
        let fields = ActivityMapModel.gradientFields(for: activity)
        let field = fieldKey.flatMap { key in fields.first(where: { $0.key == key }) }
            ?? defaultField(in: fields, activityType: activity.activityType)
        guard let field = field else {
            return nil
        }
        let displayUnit = activity.displayUnit(for: field).forGlobalSystem()
        // Converted copies: `timeSerie` can return the activity's cached calculated
        // serie, which converting in place would change for every other reader.
        let raw = activity.timeSerie(for: field)
        let converted: GCStatsDataSerieWithUnit? = raw.dataSerieConverted(to: displayUnit)
        let serie = converted ?? raw
        let points = thinned(TrackChartBuilder.points(of: serie))
        guard !points.isEmpty else {
            return nil
        }
        var comparePoints: [TrackChartModel.Point] = []
        if let compare = compare, compare.hasTrack(for: field) {
            let otherRaw = compare.timeSerie(for: field)
            let otherConverted: GCStatsDataSerieWithUnit? = otherRaw.dataSerieConverted(to: displayUnit)
            let other = otherConverted ?? otherRaw
            comparePoints = thinned(TrackChartBuilder.points(of: other))
        }
        return TrackChartModel(activityId: activity.activityId,
                               fieldKey: field.key,
                               fieldName: field.displayName() ?? field.key,
                               unit: serie.unit.abbr,
                               reversed: serie.unit.betterIsMin(),
                               points: points,
                               comparePoints: comparePoints,
                               fields: fields.map { .init(key: $0.key, name: $0.displayName() ?? $0.key) })
    }
}
