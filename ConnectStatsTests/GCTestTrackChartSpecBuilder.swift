//  MIT License
//
//  Created on 02/12/2026 for ConnectStats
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

final class GCTestTrackChartSpecBuilder: XCTestCase {

    typealias Input = TrackChartSpecBuilder.Input

    func serie(_ xy: [Double], unit: String, xUnit: String = "second", noValueAt: [Double] = []) throws -> GCStatsDataSerieWithUnit {
        let serie = try XCTUnwrap(GCStatsDataSerie(arrayOfDouble: xy as [NSNumber]))
        for x in noValueAt { serie.addDataPointNoValueWith(x: x) }
        serie.sortByX()
        return try XCTUnwrap(GCStatsDataSerieWithUnit(GCUnit(forKey: unit), xUnit: GCUnit(forKey: xUnit), andSerie: serie))
    }

    func hr(_ xy: [Double] = [0, 140, 10, 150, 30, 160]) throws -> Input {
        Input(key: "WeightedMeanHeartRate", name: "HR", serie: try serie(xy, unit: "bpm", noValueAt: [20]))
    }

    func pace(_ xy: [Double] = [0, 5, 10, 5.5, 30, 6]) throws -> Input {
        Input(key: "WeightedMeanSpeed", name: "Pace", serie: try serie(xy, unit: "minperkm"))
    }

    func testFormats() throws {
        XCTAssertEqual(TrackChartSpecBuilder.format(try XCTUnwrap(GCUnit(forKey: "minperkm"))), .duration(secondsPerUnit: 60))
        XCTAssertEqual(TrackChartSpecBuilder.format(try XCTUnwrap(GCUnit(forKey: "secperkm"))), .duration(secondsPerUnit: 1))
        XCTAssertEqual(TrackChartSpecBuilder.format(try XCTUnwrap(GCUnit(forKey: "second"))), .duration(secondsPerUnit: 1))
        XCTAssertEqual(TrackChartSpecBuilder.format(try XCTUnwrap(GCUnit(forKey: "bpm"))), .number(decimals: 0))
    }

    /// Every lower-is-better unit of GCUnit: paces are m:ss in the right unit, l/100km stays a number.
    func testFormatsOfEveryLowerIsBetterUnit() throws {
        let expected: [String: AxisSpec.Format] = [
            "secperkm": .duration(secondsPerUnit: 1), "secpermile": .duration(secondsPerUnit: 1),
            "sec100m": .duration(secondsPerUnit: 1), "sec100yd": .duration(secondsPerUnit: 1),
            "minperkm": .duration(secondsPerUnit: 60), "minpermile": .duration(secondsPerUnit: 60),
            "min100m": .duration(secondsPerUnit: 60), "min100yd": .duration(secondsPerUnit: 60),
            "literper100km": .number(decimals: 1),
        ]
        for (key, format) in expected {
            let unit = try XCTUnwrap(GCUnit(forKey: key), key)
            XCTAssertTrue(unit.betterIsMin(), key)
            XCTAssertEqual(TrackChartSpecBuilder.format(unit), format, key)
        }
    }

    func testLineKeepsGaps() throws {
        let spec = TrackChartSpecBuilder.line(try hr())
        XCTAssertEqual(spec.series.count, 1)
        XCTAssertEqual(spec.series[0].y[2], nil, "the stop is missing, not 0")
        XCTAssertEqual(spec.y[0].reversed, false)
        XCTAssertEqual(spec.x.format, .duration(secondsPerUnit: 1))
    }

    func testPaceIsReversedClippedAndNeverZero() throws {
        let spec = TrackChartSpecBuilder.line(try pace([0, 5, 10, 0, 30, 6]))
        XCTAssertTrue(spec.y[0].reversed)
        XCTAssertEqual(spec.y[0].fit, .upTo(quantile: 0.98))
        XCTAssertNil(spec.series[0].y[1])
        XCTAssertEqual(TrackChartSpecBuilder.line(try pace(), clipSlowPace: false).y[0].fit, .all)
    }

    func testSecondFieldAsColour() throws {
        let spec = TrackChartSpecBuilder.line(try hr(), second: try pace(), as: .color)
        XCTAssertEqual(spec.y.count, 1)
        let color = try XCTUnwrap(spec.series[0].colorBy)
        XCTAssertEqual(color.values.count, spec.series[0].x.count, "same rows as the series")
        XCTAssertTrue(color.axis.reversed)
        XCTAssertEqual(color.values[0], 5)
    }

    func testColourIsMissingFarFromAValue() throws {
        let spec = TrackChartSpecBuilder.line(try hr([0, 140, 100, 150]), second: try pace([0, 5, 1, 5]), as: .color)
        let values = try XCTUnwrap(spec.series[0].colorBy).values
        XCTAssertEqual(values[0], 5)
        XCTAssertNil(values[values.count - 1])
    }

    func testSecondFieldAsAxis() throws {
        let spec = TrackChartSpecBuilder.line(try hr(), second: try pace(), as: .axis)
        XCTAssertEqual(spec.y.map(\.reversed), [false, true])
        XCTAssertEqual(spec.series.map(\.yAxis), [0, 1])
        XCTAssertNil(spec.series[0].colorBy)
    }

    func testScatterIsSortedByX() throws {
        let xy = try serie([160, 5, 140, 6, 150, 5.5], unit: "minperkm", xUnit: "bpm")
        let spec = TrackChartSpecBuilder.scatter(try pace(), over: try hr(), xySerie: xy)
        XCTAssertEqual(spec.series[0].mark, .point)
        XCTAssertEqual((0..<3).map { spec.series[0].x[$0] }, [140, 150, 160])
        XCTAssertEqual((0..<3).map { spec.series[0].y[$0] }, [6, 5.5, 5])
        XCTAssertEqual(spec.x.unit, .bpm)
    }

    func testScatterDropsAPaceOfZero() throws {
        let xy = try serie([160, 5, 140, 0, 150, 5.5], unit: "minperkm", xUnit: "bpm")
        let spec = TrackChartSpecBuilder.scatter(try pace(), over: try hr(), xySerie: xy)
        XCTAssertEqual(spec.series[0].x.count, 2, "the stop is missing, not the fastest pace")
        XCTAssertEqual((0..<2).map { spec.series[0].y[$0] }, [5.5, 5])
    }

    func testStepsWithAPart() throws {
        let total = Input(key: "zone", name: "Time in zone", serie: try serie([1, 60, 2, 120], unit: "second", xUnit: "dimensionless"))
        let spec = TrackChartSpecBuilder.steps(total, part: total)
        XCTAssertEqual(spec.series.map(\.mark), [.step, .step])
        XCTAssertEqual(spec.series.map(\.role), [.background, .highlight])
        XCTAssertEqual(TrackChartSpecBuilder.steps(total).series[0].role, .main)
        XCTAssertEqual((0..<3).map { spec.series[0].x[$0] }, [1, 2, 3], "closing row one bucket after the last")
    }

    func testCurveWithStandardized() throws {
        let spec = TrackChartSpecBuilder.curve(try hr(), standardized: try hr())
        XCTAssertEqual(spec.series.map(\.role), [.main, .compare])
    }

    func testLapBands() {
        let bands = TrackChartSpecBuilder.lapBands(starts: [0, 60, 60, 100], end: 150) { "Lap \($0)" }
        XCTAssertEqual(bands.map(\.start), [0, 60, 100])
        XCTAssertEqual(bands.map(\.end), [60, 100, 150])
        XCTAssertEqual(bands.map(\.name), ["Lap 1", "Lap 3", "Lap 4"])
        typealias P = TrackChartSpecBuilder.Palette
        XCTAssertEqual(bands.map(\.colorIndex), [P.band, P.band, P.clear], "every other lap, by lap index")
        let lap = TrackChartSpecBuilder.lapBands(starts: [0, 60, 100], end: 150, highlight: 1, all: false) { "Lap \($0)" }
        XCTAssertEqual(lap.map(\.colorIndex), [P.highlight])
        XCTAssertEqual(lap.map(\.start), [60])
    }

    func testCompareIsBehindTheMainLine() throws {
        let spec = TrackChartSpecBuilder.line(try hr(), compare: try hr())
        XCTAssertEqual(spec.series.map(\.role), [.compare, .main])
    }

    func testHistogramXIsNeverReversed() throws {
        let counts = Input(key: "count", name: "Pace", rows: TrackGraphSeries(x: [4, 5, 6], y: [1, 3, 2],
                           unit: try XCTUnwrap(GCUnit(forKey: "dimensionless")), xUnit: try XCTUnwrap(GCUnit(forKey: "minperkm"))))
        XCTAssertFalse(TrackChartSpecBuilder.steps(counts).x.reversed)
    }
}
