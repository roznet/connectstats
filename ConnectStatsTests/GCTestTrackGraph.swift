//  MIT License
//
//  Created on 03/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import XCTest
import RZUtils
import RZUtilsSwift
import RZUnits
import RZColumns
import RZChartSpec
@testable import ConnectStats

/// The track graph screen's pure parts: rows, stops, smoothing, the model builder, the lap
/// summary. Every series is invented.
final class GCTestTrackGraph: XCTestCase {

    func unit(_ key: String) throws -> GCUnit { try XCTUnwrap(GCUnit(forKey: key), key) }

    func rows(_ x: [Double], _ y: [Double?], unit key: String, xUnit: String = "second") throws -> TrackGraphSeries {
        TrackGraphSeries(x: x, y: y, unit: try unit(key), xUnit: try unit(xUnit))
    }

    func assertEqual(_ a: [Double?], _ b: [Double?], accuracy: Double = 1e-9,
                     file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.count, b.count, "count", file: file, line: line)
        for (i, (u, v)) in zip(a, b).enumerated() {
            switch (u, v) {
            case (nil, nil): continue
            case let (u?, v?): XCTAssertEqual(u, v, accuracy: accuracy, "row \(i)", file: file, line: line)
            default: XCTFail("row \(i): \(String(describing: u)) != \(String(describing: v))", file: file, line: line)
            }
        }
    }

    // MARK: Rows

    func testRowsFromLegacyKeepMissing() throws {
        let serie = try XCTUnwrap(GCStatsDataSerie(arrayOfDouble: [0, 5, 10, 0, 30, 6] as [NSNumber]))
        serie.addDataPointNoValueWith(x: 20)
        serie.sortByX()
        let legacy = try XCTUnwrap(GCStatsDataSerieWithUnit(try unit("minperkm"), xUnit: try unit("second"), andSerie: serie))
        let rows = TrackGraphSeries(serie: legacy)
        XCTAssertEqual(rows.x, [0, 10, 20, 30])
        assertEqual(rows.y, [5, nil, nil, 6])
    }

    func testRoundTripToLegacy() throws {
        let original = try rows([0, 1, 2], [3, nil, 4], unit: "bpm")
        XCTAssertEqual(TrackGraphSeries(serie: original.legacySerie()), original)
    }

    func testDistanceXConverted() throws {
        let r = try rows([0, 1000, 2500], [1, 2, 3], unit: "bpm", xUnit: "meter").convertedX(to: try unit("kilometer"))
        XCTAssertEqual(r.x, [0, 1, 2.5])
        XCTAssertEqual(r.xUnit.key, "kilometer")
    }

    // MARK: Stops

    func testStopBreaksSpeedLine() throws {
        // Trackpoints at 0...4; the filter dropped the stop at 2 (speed 0).
        let speed = try rows([0, 1, 3, 4], [3, 3, 3, 3], unit: "mps")
        let broken = speed.breaking(at: [0, 1, 2, 3, 4])
        XCTAssertEqual(broken.x, [0, 1, 2, 3, 4])
        assertEqual(broken.y, [3, 3, nil, 3, 3])
    }

    func testStopBreaksPaceButNotPowerOrCadence() throws {
        let trackX: [Double] = [0, 1, 2, 3]
        let pace = try rows([0, 1, 3], [5, 5, 5], unit: "minperkm")
        XCTAssertTrue(pace.isSpeed)
        assertEqual(TrackGraphBuilder.prepared(pace, trackX: trackX, window: 0).y, [5, 5, nil, 5])
        for key in ["watt", "stepsPerMinute", "rpm"] {
            guard let u = GCUnit(forKey: key) else { continue }
            let other = TrackGraphSeries(x: [0, 1, 3], y: [100, 100, 100], unit: u, xUnit: try unit("second"))
            XCTAssertFalse(other.isSpeed, key)
            XCTAssertEqual(TrackGraphBuilder.prepared(other, trackX: trackX, window: 0).count, 3, key)
        }
    }

    // MARK: Smoothing

    /// Distance axis: x of the serie (meters through the legacy serie, then converted) and
    /// of the trackpoints (`TrackGraphSource.meters`) must match exactly, or every row
    /// would count as a stop. A stop repeats its distance: no break, it has no width.
    func testDistanceAxisBreaksOnlyAtDroppedPoints() throws {
        let km = try unit("kilometer")
        let distances: [Double] = [0, 3.7, 7.31, 7.31, 11.93, 15.257, 15.257, 19.6, 23.1111, 27.4, 31.03]
        let speeds: [Double] = [3.1, 3.2, 3.3, 0, 3.0, 0.2, 0.4, 3.4, 0.5, 3.5, 3.6]
        // The standard filter drops speeds below 1 m/s: those rows are not in the serie.
        let kept = speeds.indices.filter { speeds[$0] >= 1 }
        let meters = try rows(kept.map { distances[$0] }, kept.map { speeds[$0] }, unit: "mps", xUnit: "meter")
        let serie = TrackGraphSeries(serie: meters.legacySerie()).convertedX(to: km)
        let trackX = distances.map { TrackGraphSource.meters($0, to: km) }
        let broken = serie.breaking(at: trackX)
        // 7.31 repeats a kept distance: no break. 15.257 (two dropped points) and 23.1111
        // are dropped: one missing row each.
        XCTAssertEqual(broken.y.filter { $0 == nil }.count, 2)
        XCTAssertEqual(broken.count, kept.count + 2)
        for d in [15.257, 23.1111] {
            XCTAssertNil(broken.y[try XCTUnwrap(broken.x.firstIndex(of: TrackGraphSource.meters(d, to: km)))])
        }
        XCTAssertNotNil(broken.y[try XCTUnwrap(broken.x.firstIndex(of: TrackGraphSource.meters(7.31, to: km)))])
    }

    func testSmoothingPaceIsDoneOnSpeed() throws {
        // 4:00 and 6:00 /km: the mean speed is 4.8 min/km, not the mean pace 5:00.
        let pace = try rows([0, 1], [4, 6], unit: "minperkm")
        let smoothed = pace.smoothed(window: 2)
        XCTAssertEqual(smoothed.unit.key, "minperkm")
        XCTAssertEqual(try XCTUnwrap(smoothed.y[1]), 4.8, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(smoothed.y[0]), 4, accuracy: 1e-9)
    }

    func testSmoothingIsTrailingAndRestartsAtAGap() throws {
        let hr = try rows([0, 1, 2, 3, 4, 5], [100, 110, 120, nil, 200, 210], unit: "bpm")
        assertEqual(hr.smoothed(window: 2).y, [100, 105, 115, nil, 200, 205])
        assertEqual(hr.smoothed(window: 3).y, [100, 105, 110, nil, 200, 205])
        XCTAssertEqual(hr.smoothed(window: 1), hr)
    }

    func testSmoothingNeverTurnsAStopIntoAValue() throws {
        let pace = try rows([0, 1, 2], [5, nil, 5], unit: "minperkm")
        XCTAssertNil(pace.smoothed(window: 10).y[1])
    }

    /// The legacy estimate, `GCStatsDataSerie countByXInterval:10 xMax:120` averaged.
    func legacyWindow(_ x: [Double]) throws -> Int {
        let legacy = try XCTUnwrap(GCStatsDataSerie(arrayOfDouble: x.flatMap { [$0, 1] } as [NSNumber]))
        let counts = try XCTUnwrap(legacy.count(byXInterval: 10, xMax: 120))
        guard counts.count() >= 2 else { return 0 }
        return Int(try XCTUnwrap(counts.average()?.dataPoint(at: 0)).y_data.rounded(.up))
    }

    func testEstimatedWindowMatchesLegacy() throws {
        let everySecond = (0..<300).map(Double.init)
        let smart = stride(from: 0.0, to: 600, by: 4).map { $0 }
        let irregular: [Double] = (0..<200).map { (i: Int) -> Double in
            let offset: Double = i % 3 == 0 ? 0.5 : 0
            return Double(i) * 1.7 + offset
        }
        let cases: [[Double]] = [everySecond, smart, irregular, [0, 1], [0, 30, 60]]
        for x in cases {
            XCTAssertEqual(TrackGraphSeries.estimatedWindow(x: x), try legacyWindow(x), "\(x.prefix(4))")
        }
        // A point every second: 11 per interval, as the legacy count (x > next starts the next one).
        XCTAssertEqual(TrackGraphSeries.estimatedWindow(x: everySecond), 11)
        XCTAssertEqual(TrackGraphSeries.estimatedWindow(x: [0, 1]), 0, "a single interval")
    }

    // MARK: Lap starts

    func testLapStartsEmptyLapTakesNextStart() {
        // Laps 0, 1 (no trackpoint), 2, 3 (no trackpoint, trailing).
        let starts = TrackGraphSource.lapStarts(lapIndices: [0, 0, 2, 2], trackX: [0, 10, 20, 30], lapCount: 4, end: 30)
        XCTAssertEqual(starts, [0, 20, 20, 30])
        let bands = TrackChartSpecBuilder.lapBands(starts: starts, end: 30) { "Lap \($0)" }
        XCTAssertEqual(bands.map(\.id), ["lap0", "lap2"], "the empty laps have no band")
        XCTAssertEqual(bands.first?.start, 0)
        XCTAssertEqual(bands.first?.end, 20, "lap 0 keeps its whole range")
    }

    func testLapStartsIgnoresOutOfRangeIndices() {
        let starts = TrackGraphSource.lapStarts(lapIndices: [0, 5, 1], trackX: [0, 5, 10], lapCount: 2, end: 10)
        XCTAssertEqual(starts, [0, 10])
    }

    // MARK: Builder

    func data(main: TrackGraphSeries, noisy: Bool = false, second: TrackGraphSeries? = nil,
              trackX: [Double]? = nil, lengths: [TrackChartSpecBuilder.Length] = [],
              views: [TrackGraphConfig.View] = [.line]) -> TrackGraphData {
        TrackGraphData(activityId: "1",
                       fields: [.init(key: "WeightedMeanSpeed", name: "Pace"), .init(key: "WeightedMeanHeartRate", name: "HR")],
                       main: .init(key: "WeightedMeanSpeed", name: "Pace", isNoisy: noisy, rows: main),
                       second: second.map { .init(key: "WeightedMeanHeartRate", name: "HR", isNoisy: false, rows: $0) },
                       compare: nil, trackX: trackX ?? main.x, lapStarts: [0, 2], end: main.x.last ?? 0,
                       lengths: lengths, autoWindow: 2, views: views)
    }

    var builder: TrackGraphBuilder { TrackGraphBuilder(locale: Locale(identifier: "en_GB")) }

    func testModelDefaultsAreLineWithoutBands() throws {
        let model = builder.model(data(main: try rows([0, 1, 2, 3], [5, 5, 5, 5], unit: "minperkm")), config: .init())
        XCTAssertEqual(model.config.view, .line)
        XCTAssertEqual(model.config.fieldKey, "WeightedMeanSpeed")
        let spec = try XCTUnwrap(model.spec)
        XCTAssertTrue(spec.bands.isEmpty, "lap bands are off by default")
        XCTAssertEqual(spec.y[0].fit, .upTo(quantile: 0.98), "pace clips its slowest 2%")
        XCTAssertTrue(spec.y[0].reversed)
    }

    func testModelBreaksTheLineAtAStop() throws {
        let model = builder.model(data(main: try rows([0, 1, 3], [5, 5, 5], unit: "minperkm"), trackX: [0, 1, 2, 3]),
                                  config: .init())
        let series = try XCTUnwrap(model.spec?.series.first)
        XCTAssertEqual(series.x.count, 4)
        XCTAssertNil(series.y[2], "a stop is a gap, never 0")
    }

    func testAutoSmoothingOnlyForNoisyFields() throws {
        let pace = try rows([0, 1], [4, 6], unit: "minperkm")
        let quiet = try XCTUnwrap(builder.model(data(main: pace), config: .init()).spec?.series.first)
        XCTAssertEqual(try XCTUnwrap(quiet.y[1]), 6, accuracy: 1e-9)
        let noisy = try XCTUnwrap(builder.model(data(main: pace, noisy: true), config: .init()).spec?.series.first)
        XCTAssertEqual(try XCTUnwrap(noisy.y[1]), 4.8, accuracy: 1e-9)
        var off = TrackGraphConfig()
        off.smoothing = .off
        let none = try XCTUnwrap(builder.model(data(main: pace, noisy: true), config: off).spec?.series.first)
        XCTAssertEqual(try XCTUnwrap(none.y[1]), 6, accuracy: 1e-9)
    }

    func testLapScreenHighlightsItsLapOnly() throws {
        var config = TrackGraphConfig()
        config.lapIndex = 1
        let spec = try XCTUnwrap(builder.model(data(main: try rows([0, 1, 2, 3], [5, 5, 5, 5], unit: "minperkm")),
                                               config: config).spec)
        XCTAssertEqual(spec.bands.map(\.colorIndex), [TrackChartSpecBuilder.Palette.highlight])
        XCTAssertEqual(spec.bands.map(\.start), [2])
        config.showLaps = true
        let all = try XCTUnwrap(builder.model(data(main: try rows([0, 1, 2, 3], [5, 5, 5, 5], unit: "minperkm")),
                                              config: config).spec)
        XCTAssertEqual(all.bands.map(\.colorIndex), [TrackChartSpecBuilder.Palette.band, TrackChartSpecBuilder.Palette.highlight])
    }

    func testSecondFieldAsColourHasALegend() throws {
        var config = TrackGraphConfig()
        config.secondKey = "WeightedMeanHeartRate"
        let model = builder.model(data(main: try rows([0, 1], [5, 5], unit: "minperkm"),
                                       second: try rows([0, 1], [140, 150], unit: "bpm")), config: config)
        XCTAssertNotNil(model.spec?.series.first?.colorBy)
        XCTAssertEqual(model.legend, .scale(name: "HR", low: "low", high: "high"))
    }

    func testUnavailableViewFallsBackToLine() throws {
        var config = TrackGraphConfig()
        config.view = .zones
        let model = builder.model(data(main: try rows([0, 1], [5, 5], unit: "minperkm")), config: config)
        XCTAssertEqual(model.config.view, .line)
    }

    func testZonesAndHistogramAreSteps() throws {
        var d = data(main: try rows([0, 1], [5, 5], unit: "minperkm"), views: [.line, .zones, .histogram])
        d.zones = (try rows([1, 2, 3], [60, 120, 30], unit: "second", xUnit: "dimensionless"),
                   try rows([1, 2, 3], [10, 20, 0], unit: "second", xUnit: "dimensionless"))
        var config = TrackGraphConfig()
        config.view = .zones
        let spec = try XCTUnwrap(builder.model(d, config: config).spec)
        XCTAssertEqual(spec.series.map(\.role), [.background, .highlight])
        XCTAssertEqual(spec.series[0].x.count, 4, "a closing row for the last step")
        XCTAssertEqual(spec.series[0].x[3], 4)
        XCTAssertFalse(spec.y[0].reversed)
    }

    func testNothingToDrawIsNoSpec() throws {
        let model = builder.model(data(main: try rows([0, 1], [nil, nil], unit: "bpm")), config: .init())
        XCTAssertNil(model.spec)
    }

    func testSwimStrokesAreBandsAndALegend() throws {
        let lengths: [TrackChartSpecBuilder.Length] = [.init(start: 0, end: 30, stroke: 0),
                                                       .init(start: 30, end: 60, stroke: nil),
                                                       .init(start: 60, end: 100, stroke: 2)]
        let model = builder.model(data(main: try rows([0, 30, 60], [2, nil, 2.5], unit: "min100m"), lengths: lengths),
                                  config: .init())
        let spec = try XCTUnwrap(model.spec)
        XCTAssertEqual(spec.bands.map(\.colorIndex), [TrackChartSpecBuilder.Palette.stroke(0), TrackChartSpecBuilder.Palette.stroke(2)])
        XCTAssertEqual(spec.series.last?.mark, .step)
        guard case .strokes(let strokes)? = model.legend else { return XCTFail("stroke legend") }
        XCTAssertEqual(strokes.map(\.colorIndex), [TrackChartSpecBuilder.Palette.stroke(0), TrackChartSpecBuilder.Palette.stroke(2)])
    }

    // MARK: Lap summary

    func testLapSummary() throws {
        func n(_ v: Double, _ u: String) -> GCNumberWithUnit { GCNumberWithUnit(unit: GCUnit(forKey: u)!, andValue: v) }
        let laps = [LapRowInput(label: nil, distance: n(1, "kilometer"), duration: n(300, "second"), speed: n(5, "minperkm"),
                                secondary: n(150, "bpm"), tertiary: nil),
                    LapRowInput(label: "Cool down", distance: n(0.5, "kilometer"), duration: n(200, "second"),
                                speed: n(6.66, "minperkm"), secondary: nil, tertiary: nil)]
        let input = LapDetailInput(lapIndex: 1, lapCount: 2, rows: laps, isSki: false, isSwim: true,
                                   groups: [("Heart Rate", [("Max", n(160, "bpm"), "MaxHeartRate")]), ("Empty", [])],
                                   lengths: [.init(isActive: true, stroke: "Free", lengthCount: nil, distance: n(25, "meter"),
                                                   duration: n(30, "second"), speed: n(2, "min100m"), cadence: n(15, "strokesPerMinute")),
                                             .init(isActive: false, stroke: "Free", lengthCount: nil, distance: nil,
                                                   duration: n(20, "second"), speed: nil, cadence: nil)])
        let model = LapDetailBuilder(system: .metric, locale: Locale(identifier: "en_GB")).model(for: input)
        XCTAssertEqual(model.row?.title, "Cool down")
        XCTAssertEqual(model.groups.map(\.title), ["Heart Rate"])
        XCTAssertEqual(model.lengths.map(\.title), ["Len 1", "Len 2"])
        XCTAssertEqual(model.lengths.map(\.isRest), [false, true])
        XCTAssertNil(model.lengths[1].stroke, "a rest has no stroke")
        XCTAssertNil(model.lengths[1].pace)
    }
}
