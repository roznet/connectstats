//  MIT License
//
//  Created on 02/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils
import RZUtilsSwift
import RZUnits
import RZColumns
import RZChartSpec

/// The track graphs of `GCSimpleGraphCachedDataSource+Templates.m` (`trackFieldFrom:`) as
/// `ChartSpec`s, from series of the legacy engine. Pure functions: no smoothing, no
/// conversion, no statistic. The line is drawn through recorded values only.
enum TrackChartSpecBuilder {

    /// A legacy serie with what it measures. `key` is the field key.
    struct Input {
        let key: String
        let name: String
        let serie: GCStatsDataSerieWithUnit
    }

    /// How a second field is shown on a line.
    enum Second {
        case color
        case axis
    }

    /// x distance within which a value of the second field colours a point.
    static let colorTolerance: Double = 15

    // MARK: Axes

    /// Pace is written as m:ss. Explicit keys: lower-is-better is not enough (l/100km is too).
    static func format(_ unit: GCUnit) -> AxisSpec.Format {
        switch unit.key {
        case "second", "secperkm", "secpermile", "sec100m", "sec100yd": return .duration(secondsPerUnit: 1)
        case "minute", "minperkm", "minpermile", "min100m", "min100yd": return .duration(secondsPerUnit: 60)
        case "kph", "mph", "mps", "kilometer", "mile", "literper100km": return .number(decimals: 1)
        default: return .number(decimals: 0)
        }
    }

    static func axis(_ unit: GCUnit, label: String, clipSlowPace: Bool = false) -> AxisSpec {
        let reversed = unit.betterIsMin()
        return AxisSpec(label: label, unit: unit.unitKey, unitLabel: unit.abbr, format: format(unit),
                        reversed: reversed, fit: reversed && clipSlowPace ? .upTo(quantile: 0.98) : .all)
    }

    /// Axis of x: elapsed seconds, or the serie's own unit (distance, zones, values).
    static func xAxis(_ serie: GCStatsDataSerieWithUnit, label: String) -> AxisSpec {
        axis(serie.xUnit, label: label)
    }

    private static func columns(_ input: Input) -> (x: NumericColumn, y: NumericColumn) {
        input.serie.columns(
            x: FieldSpec(key: "x", unit: input.serie.xUnit.unitKey),
            y: FieldSpec(key: input.key, unit: input.serie.unit.unitKey,
                         // 0 of a lower-is-better unit (pace, l/100km) is a stop or missing, never a value.
                         zeroIsMissing: input.serie.unit.betterIsMin()))
    }

    // MARK: Specs

    /// One field over time or distance, with a second field as colour or as a second axis.
    static func line(_ main: Input, second: Input? = nil, as role: Second = .color,
                     xLabel: String = "", clipSlowPace: Bool = true, bands: [BandSpec] = []) -> ChartSpec {
        let data = columns(main)
        var first = SeriesSpec(id: "main", name: main.name, x: data.x, y: data.y)
        var y = [axis(main.serie.unit, label: main.name, clipSlowPace: clipSlowPace)]
        var series: [SeriesSpec] = []
        if let second {
            let other = columns(second)
            let otherAxis = axis(second.serie.unit, label: second.name, clipSlowPace: clipSlowPace)
            switch role {
            case .color:
                first.colorBy = .init(values: aligned(other, to: data.x), axis: otherAxis)
            case .axis:
                y.append(otherAxis)
                series = [SeriesSpec(id: "second", name: second.name, x: other.x, y: other.y, yAxis: 1, colorIndex: 1)]
            }
        }
        series.insert(first, at: 0)
        return ChartSpec(title: main.name, x: xAxis(main.serie, label: xLabel), y: y, series: series, bands: bands)
    }

    /// Values of a serie at the rows of another: the nearest recorded one, or missing.
    static func aligned(_ other: (x: NumericColumn, y: NumericColumn), to x: NumericColumn) -> NumericColumn {
        let probe = SeriesSpec(id: "probe", name: "", x: other.x, y: other.y)
        return NumericColumn(spec: other.y.spec, values: (0..<x.count).map { row -> Double? in
            guard let at = x[row],
                  let found = ChartLayout.nearest(probe, to: at, tolerance: colorTolerance) else { return nil }
            return other.y[found]
        })
    }

    /// One field against another. Rows are sorted by x: the spec wants increasing x.
    static func scatter(_ y: Input, over x: Input, xySerie: GCStatsDataSerieWithUnit) -> ChartSpec {
        // As in `columns(_:)`, on either axis: 0 of a lower-is-better unit is missing.
        let data = xySerie.columns(x: FieldSpec(key: x.key, unit: x.serie.unit.unitKey,
                                                zeroIsMissing: x.serie.unit.betterIsMin()),
                                   y: FieldSpec(key: y.key, unit: y.serie.unit.unitKey,
                                                zeroIsMissing: y.serie.unit.betterIsMin()))
        let order = (0..<data.x.count).filter { data.y[$0] != nil && data.x[$0] != nil }
            .sorted { data.x.storage[$0] < data.x.storage[$1] }
        let sorted = (x: NumericColumn(spec: data.x.spec, values: order.map { data.x[$0] }),
                      y: NumericColumn(spec: data.y.spec, values: order.map { data.y[$0] }))
        return ChartSpec(title: "\(y.name) x \(x.name)",
                         x: axis(x.serie.unit, label: x.name),
                         y: [axis(y.serie.unit, label: y.name)],
                         series: [SeriesSpec(id: "main", name: y.name, mark: .point, x: sorted.x, y: sorted.y)])
    }

    /// Histogram, buckets, time in zones, with a lap over the total when given.
    static func steps(_ total: Input, part: Input? = nil, xLabel: String = "") -> ChartSpec {
        let all = columns(total)
        var series = [SeriesSpec(id: "total", name: total.name, mark: .step, x: all.x, y: all.y,
                                 role: part == nil ? .main : .background)]
        if let part {
            let some = columns(part)
            series.append(SeriesSpec(id: "part", name: part.name, mark: .step, x: some.x, y: some.y,
                                     colorIndex: 1, role: .highlight))
        }
        return ChartSpec(title: total.name, x: xAxis(total.serie, label: xLabel),
                         y: [axis(total.serie.unit, label: total.name)], series: series)
    }

    /// Rolling best with its standardized curve, or a compare/cumulative curve alone.
    static func curve(_ main: Input, standardized: Input? = nil, xLabel: String = "") -> ChartSpec {
        let data = columns(main)
        var series = [SeriesSpec(id: "main", name: main.name, x: data.x, y: data.y)]
        if let standardized {
            let other = columns(standardized)
            series.append(SeriesSpec(id: "standardized", name: standardized.name, x: other.x, y: other.y, role: .compare))
        }
        return ChartSpec(title: main.name, x: xAxis(main.serie, label: xLabel),
                         y: [axis(main.serie.unit, label: main.name)], series: series)
    }

    /// Shaded laps from their start x, alternating colours. `end` closes the last one.
    static func lapBands(starts: [Double], end: Double, name: (Int) -> String) -> [BandSpec] {
        starts.indices.compactMap { i in
            let stop = i + 1 < starts.count ? starts[i + 1] : end
            guard stop > starts[i] else { return nil }
            return BandSpec(id: "lap\(i)", name: name(i + 1), start: starts[i], end: stop, colorIndex: i % 2)
        }
    }
}
