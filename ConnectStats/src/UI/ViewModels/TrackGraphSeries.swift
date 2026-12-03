//  MIT License
//
//  Created on 03/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils

/// One field over time or distance, as plain rows: the track graph screens work on these
/// before they become a `ChartSpec` (`designs/ui-modernization.md` §5.2).
///
/// Rows are sorted by x. `nil` is missing: a stop, a gap, a value the standard filter
/// dropped. Missing is never 0.
struct TrackGraphSeries: Equatable {
    var x: [Double]
    var y: [Double?]
    /// Unit of y.
    let unit: GCUnit
    /// Unit of x: elapsed seconds, or distance.
    let xUnit: GCUnit

    var count: Int { x.count }

    init(x: [Double], y: [Double?], unit: GCUnit, xUnit: GCUnit) {
        self.x = x
        self.y = y
        self.unit = unit
        self.xUnit = xUnit
    }

    static func == (a: TrackGraphSeries, b: TrackGraphSeries) -> Bool {
        a.x == b.x && a.y == b.y && a.unit.key == b.unit.key && a.xUnit.key == b.xUnit.key
    }

    /// The rows of a legacy serie. A point with no value, a non-finite value, and 0 or
    /// less of a lower-is-better unit (a pace of 0 is a stop) are missing.
    init(serie: GCStatsDataSerieWithUnit) {
        let data: GCStatsDataSerie = serie.serie
        let lowerIsBetter = serie.unit.betterIsMin()
        var xs: [Double] = []
        var ys: [Double?] = []
        xs.reserveCapacity(Int(data.count()))
        ys.reserveCapacity(Int(data.count()))
        for i in 0..<Int(data.count()) {
            guard let p = data[UInt(i)], p.x_data.isFinite else { continue }
            let missing = !p.hasValue || !p.y_data.isFinite || (lowerIsBetter && p.y_data <= 0)
            xs.append(p.x_data)
            ys.append(missing ? nil : p.y_data)
        }
        self.init(x: xs, y: ys, unit: serie.unit, xUnit: serie.xUnit ?? GCUnit(forKey: "second")!)
        sortByX()
    }

    /// Stable sort, so rows sharing an x keep their order.
    mutating func sortByX() {
        guard zip(x, x.dropFirst()).contains(where: { $0 > $1 }) else { return }
        let order = x.indices.sorted { x[$0] < x[$1] || (x[$0] == x[$1] && $0 < $1) }
        x = order.map { x[$0] }
        y = order.map { y[$0] }
    }

    // MARK: Units

    /// y in another unit. A value that does not convert to a finite number is missing.
    func converted(to other: GCUnit) -> TrackGraphSeries {
        guard other.key != unit.key, unit.canConvert(to: other) else { return self }
        let ys = y.map { value -> Double? in
            guard let value else { return nil }
            let rv = unit.convert(value, to: other)
            return rv.isFinite ? rv : nil
        }
        return TrackGraphSeries(x: x, y: ys, unit: other, xUnit: xUnit)
    }

    /// x in another unit (distance in km or miles instead of meters).
    func convertedX(to other: GCUnit) -> TrackGraphSeries {
        guard other.key != xUnit.key, xUnit.canConvert(to: other) else { return self }
        return TrackGraphSeries(x: x.map { xUnit.convert($0, to: other) }, y: y, unit: unit, xUnit: other)
    }

    /// The unit to smooth in: m/s for a speed or a pace, else the serie's own.
    /// Averaging paces gives a wrong pace (`stats-graphs-modernization.md` §3.4).
    var smoothingUnit: GCUnit {
        if let mps = GCUnit(forKey: "mps"), unit.canConvert(to: mps) {
            return mps
        }
        return unit
    }

    /// The field is a speed or a pace.
    var isSpeed: Bool { smoothingUnit.key == "mps" }

    // MARK: Stops

    /// A missing row at each x where the track has a point and the serie has none.
    ///
    /// The standard filter drops speeds below a threshold (`CONFIG_FILTER_SPEED_BELOW`),
    /// so a stop recorded as speed 0 leaves no row and the line would be drawn straight
    /// across it. Only for speed and pace: a power or cadence of 0 is a value.
    ///
    /// x must be computed the same way on both sides (exact match). On the distance axis a
    /// stop repeats the previous distance, which the serie already has: no break there,
    /// and none is needed, a stop takes no width on that axis. A slow point the filter
    /// dropped while still moving has its own x, so it breaks the line on both axes.
    func breaking(at trackX: [Double]) -> TrackGraphSeries {
        guard !trackX.isEmpty else { return self }
        var present = Set(x)
        // One missing row per x, even when several trackpoints share it.
        let missing = trackX.filter { present.insert($0).inserted }
        guard !missing.isEmpty else { return self }
        var rv = TrackGraphSeries(x: x + missing, y: y + missing.map { _ in nil }, unit: unit, xUnit: xUnit)
        rv.sortByX()
        return rv
    }

    // MARK: Smoothing

    /// The automatic window of `GCTrackStats.estimateMovingAverageFor:` (legacy): the
    /// average number of samples per 10 s over the first 2 minutes, rounded up. 0 when
    /// there are fewer than two 10 s intervals.
    static func estimatedWindow(x: [Double]) -> Int {
        // Port of `GCStatsDataSerie countByXInterval:10 xMax:120`, then the average.
        let interval = 10.0, xMax = 120.0
        var counts: [Double] = []
        var started = false
        var next = 0.0
        var count = 0
        for value in x {
            if !started {
                started = true
                next = value + interval
            } else if value > next {
                counts.append(Double(count))
                let k = Int((value - next) / interval)
                next += interval * Double(k + 1)
                count = 0
            }
            if next > xMax {
                break
            }
            count += 1
        }
        if count > 0 {
            counts.append(Double(count))
        }
        guard counts.count >= 2 else { return 0 }
        return Int((counts.reduce(0, +) / Double(counts.count)).rounded(.up))
    }

    /// Trailing mean over `window` recorded values, in `smoothingUnit`, converted back.
    ///
    /// Same window as the legacy `movingAverage:` (samples, the value drawn at the last
    /// one), with two differences listed in the design doc: a pace is averaged as a
    /// speed, and a missing row ends the window instead of counting as 0, so the line
    /// still breaks at a stop. The first rows of a segment average what is there.
    func smoothed(window: Int) -> TrackGraphSeries {
        guard window > 1 else { return self }
        let base = smoothingUnit
        let source = converted(to: base)
        var out: [Double?] = []
        out.reserveCapacity(count)
        var samples: [Double] = []
        samples.reserveCapacity(window)
        var head = 0
        var sum = 0.0
        for value in source.y {
            guard let value else {
                samples.removeAll(keepingCapacity: true)
                head = 0
                sum = 0
                out.append(nil)
                continue
            }
            if samples.count < window {
                samples.append(value)
                sum += value
            } else {
                sum -= samples[head]
                samples[head] = value
                sum += value
                head = (head + 1) % window
                // Once per window, so the running sum never drifts on a long segment.
                if head == 0 {
                    sum = samples.reduce(0, +)
                }
            }
            out.append(sum / Double(samples.count))
        }
        return TrackGraphSeries(x: x, y: out, unit: base, xUnit: xUnit).converted(to: unit)
    }

    // MARK: Ranges

    /// Recorded values only.
    var values: [Double] { y.compactMap { $0 } }

    /// The rows with x in `range`.
    func restricted(to range: ClosedRange<Double>) -> TrackGraphSeries {
        let rows = x.indices.filter { range.contains(x[$0]) }
        return TrackGraphSeries(x: rows.map { x[$0] }, y: rows.map { y[$0] }, unit: unit, xUnit: xUnit)
    }

    /// Back to the legacy engine, for its analyses (scatter pairing, regression).
    func legacySerie() -> GCStatsDataSerieWithUnit {
        let serie = GCStatsDataSerie()!
        for (x, y) in zip(x, y) {
            if let y {
                serie.addDataPointWith(x: x, andY: y)
            } else {
                serie.addDataPointNoValueWith(x: x)
            }
        }
        return GCStatsDataSerieWithUnit(unit, xUnit: xUnit, andSerie: serie)
    }
}
