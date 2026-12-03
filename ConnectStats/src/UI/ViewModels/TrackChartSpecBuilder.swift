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
/// conversion, no statistic (those happen before, in `TrackGraphSeries`). The line is drawn
/// through recorded values only.
enum TrackChartSpecBuilder {

    /// A series with what it measures. `key` is the field key.
    struct Input {
        let key: String
        let name: String
        let rows: TrackGraphSeries

        init(key: String, name: String, rows: TrackGraphSeries) {
            self.key = key
            self.name = name
            self.rows = rows
        }

        init(key: String, name: String, serie: GCStatsDataSerieWithUnit) {
            self.init(key: key, name: name, rows: TrackGraphSeries(serie: serie))
        }

        var unit: GCUnit { rows.unit }
        var xUnit: GCUnit { rows.xUnit }
    }

    /// How a second field is shown on a line.
    enum Second {
        case color
        case axis
    }

    /// Indices in the screen's `ChartStyle.palette` (`TrackGraphStyle`).
    enum Palette {
        static let main = 0
        static let second = 1
        /// The lap of a lap screen.
        static let highlight = 2
        /// Every other lap band; the others use `clear`.
        static let band = 3
        static let clear = 4
        /// Swim stroke `n` (`gcSwimStrokeType`).
        static func stroke(_ n: Int) -> Int { 5 + n }
        static let strokeCount = 6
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
    /// Never reversed: a pace histogram reads slow to fast, left to right.
    static func xAxis(_ input: Input, label: String) -> AxisSpec {
        var rv = axis(input.xUnit, label: label)
        rv.reversed = false
        return rv
    }

    static func columns(_ input: Input) -> (x: NumericColumn, y: NumericColumn) {
        let rows = input.rows
        return (NumericColumn(spec: FieldSpec(key: "x", unit: rows.xUnit.unitKey), values: rows.x.map { Optional($0) }),
                // 0 of a lower-is-better unit (pace, l/100km) is a stop or missing, never a value.
                NumericColumn(spec: FieldSpec(key: input.key, unit: rows.unit.unitKey, zeroIsMissing: rows.unit.betterIsMin()),
                              values: rows.y))
    }

    // MARK: Specs

    /// One field over time or distance, with a second field as colour or as a second axis,
    /// and another activity's same field behind.
    static func line(_ main: Input, second: Input? = nil, as role: Second = .color,
                     compare: Input? = nil, mark: SeriesSpec.Mark = .line,
                     xLabel: String = "", clipSlowPace: Bool = true, bands: [BandSpec] = []) -> ChartSpec {
        let data = columns(main)
        var first = SeriesSpec(id: "main", name: main.name, mark: mark, x: data.x, y: data.y, colorIndex: Palette.main)
        var y = [axis(main.unit, label: main.name, clipSlowPace: clipSlowPace)]
        var behind: [SeriesSpec] = []
        var series: [SeriesSpec] = []
        if let compare {
            let other = columns(compare)
            behind.append(SeriesSpec(id: "compare", name: compare.name, mark: mark, x: other.x, y: other.y, role: .compare))
        }
        if let second {
            let other = columns(second)
            let otherAxis = axis(second.unit, label: second.name, clipSlowPace: clipSlowPace)
            switch role {
            case .color:
                first.colorBy = .init(values: aligned(other, to: data.x), axis: otherAxis)
            case .axis:
                y.append(otherAxis)
                series.append(SeriesSpec(id: "second", name: second.name, mark: mark, x: other.x, y: other.y,
                                         yAxis: 1, colorIndex: Palette.second))
            }
        }
        // The compare activity is drawn behind; the main series comes first in the ruler.
        return ChartSpec(title: main.name, x: xAxis(main, label: xLabel), y: y,
                         series: behind + [first] + series, bands: bands)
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
    /// `regression` is the legacy least-squares line over the points, as the legacy graph.
    static func scatter(_ y: Input, over x: Input, xySerie: GCStatsDataSerieWithUnit,
                        regression: TrackGraphSeries? = nil) -> ChartSpec {
        // As in `columns(_:)`, on either axis: 0 of a lower-is-better unit is missing.
        let data = xySerie.columns(x: FieldSpec(key: x.key, unit: x.unit.unitKey,
                                                zeroIsMissing: x.unit.betterIsMin()),
                                   y: FieldSpec(key: y.key, unit: y.unit.unitKey,
                                                zeroIsMissing: y.unit.betterIsMin()))
        let order = (0..<data.x.count).filter { data.y[$0] != nil && data.x[$0] != nil }
            .sorted { data.x.storage[$0] < data.x.storage[$1] }
        let sorted = (x: NumericColumn(spec: data.x.spec, values: order.map { data.x[$0] }),
                      y: NumericColumn(spec: data.y.spec, values: order.map { data.y[$0] }))
        var series = [SeriesSpec(id: "main", name: y.name, mark: .point, x: sorted.x, y: sorted.y)]
        if let regression, regression.count > 1 {
            series.append(SeriesSpec(id: "regression", name: y.name,
                                     x: NumericColumn(spec: data.x.spec, values: regression.x.map { Optional($0) }),
                                     y: NumericColumn(spec: data.y.spec, values: regression.y),
                                     colorIndex: Palette.second, role: .highlight))
        }
        var xAxis = axis(x.unit, label: x.name)
        xAxis.reversed = false
        return ChartSpec(title: "\(y.name) x \(x.name)", x: xAxis, y: [axis(y.unit, label: y.name)], series: series)
    }

    /// Histogram or time in zones, with a lap over the total when given. A step holds
    /// its value up to the next x, so a closing row is added one bucket after the last.
    static func steps(_ total: Input, part: Input? = nil, xLabel: String = "") -> ChartSpec {
        let all = columns(closed(total))
        var series = [SeriesSpec(id: "total", name: total.name, mark: .step, x: all.x, y: all.y,
                                 role: part == nil ? .main : .background)]
        if let part {
            let some = columns(closed(part))
            series.append(SeriesSpec(id: "part", name: part.name, mark: .step, x: some.x, y: some.y,
                                     colorIndex: Palette.highlight, role: .highlight))
        }
        var y = axis(total.unit, label: total.name)
        y.reversed = false
        return ChartSpec(title: total.name, x: xAxis(total, label: xLabel), y: [y], series: series)
    }

    static func closed(_ input: Input) -> Input {
        var rows = input.rows
        if rows.count > 1, let last = rows.x.last {
            rows.x.append(last + (last - rows.x[rows.count - 2]))
            rows.y.append(rows.y.last ?? nil)
        }
        return Input(key: input.key, name: input.name, rows: rows)
    }

    /// Rolling best with its standardized curve, or a compare curve alone.
    static func curve(_ main: Input, standardized: Input? = nil, xLabel: String = "") -> ChartSpec {
        let data = columns(main)
        var series = [SeriesSpec(id: "main", name: main.name, x: data.x, y: data.y)]
        if let standardized {
            let other = columns(standardized)
            series.append(SeriesSpec(id: "standardized", name: standardized.name, x: other.x, y: other.y, role: .compare))
        }
        return ChartSpec(title: main.name, x: xAxis(main, label: xLabel),
                         y: [axis(main.unit, label: main.name)], series: series)
    }

    // MARK: Bands

    /// Shaded laps from their start x, every other one when `all`. `end` closes the last
    /// one. `highlight` is the lap of a lap screen, in its own colour.
    static func lapBands(starts: [Double], end: Double, highlight: Int? = nil, all: Bool = true,
                         name: (Int) -> String) -> [BandSpec] {
        starts.indices.compactMap { i in
            let stop = i + 1 < starts.count ? starts[i + 1] : end
            guard stop > starts[i] else { return nil }
            let color: Int
            if i == highlight {
                color = Palette.highlight
            } else if all {
                color = i % 2 == 0 ? Palette.band : Palette.clear
            } else {
                return nil
            }
            return BandSpec(id: "lap\(i)", name: name(i + 1), start: starts[i], end: stop, colorIndex: color)
        }
    }

    /// One swim length, for a band coloured by stroke.
    struct Length: Equatable {
        let start: Double
        let end: Double
        /// `gcSwimStrokeType` raw value, `nil` for a rest.
        let stroke: Int?
    }

    /// One band per swim length, coloured by stroke. Rests have no band.
    static func strokeBands(_ lengths: [Length], name: (Int) -> String) -> [BandSpec] {
        lengths.enumerated().compactMap { i, length in
            guard let stroke = length.stroke, length.end > length.start,
                  (0..<Palette.strokeCount).contains(stroke) else { return nil }
            return BandSpec(id: "length\(i)", name: name(stroke), start: length.start, end: length.end,
                            colorIndex: Palette.stroke(stroke))
        }
    }
}
