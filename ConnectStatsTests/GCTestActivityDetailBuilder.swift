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

import XCTest
import CoreLocation
@testable import ConnectStats
import RZUtils

/// Modern activity detail (issue #122): detail, lap, map and chart builders. Inputs are
/// invented values, no database: the builders are pure functions of their inputs.
class GCTestActivityDetailBuilder: XCTestCase {

    let en = Locale(identifier: "en_GB")
    let fr = Locale(identifier: "fr_FR")
    var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    /// Monday 30 Nov 2026, 07:30 UTC.
    let date = Date(timeIntervalSince1970: 1_796_023_800)

    func nu(_ unit: String, _ value: Double) -> GCNumberWithUnit {
        GCNumberWithUnit(name: unit, andValue: value)
    }

    func input(name: String = "Morning Run",
               pace: Bool = true,
               distance: GCNumberWithUnit? = GCNumberWithUnit(name: "kilometer", andValue: 10.2),
               duration: GCNumberWithUnit? = GCNumberWithUnit(name: "second", andValue: 3_000),
               speed: GCNumberWithUnit? = GCNumberWithUnit(name: "minperkm", andValue: 4.9),
               heartRate: GCNumberWithUnit? = GCNumberWithUnit(name: "bpm", andValue: 150),
               elevation: GCNumberWithUnit? = GCNumberWithUnit(name: "meterelevation", andValue: 85),
               power: GCNumberWithUnit? = nil,
               calories: GCNumberWithUnit? = nil,
               groups: [ActivityDetailInput.Group] = [],
               health: [ActivityDetailModel.HealthItem.Input] = [],
               laps: [LapRowInput]? = nil,
               isSwim: Bool = false) -> ActivityDetailInput {
        ActivityDetailInput(id: "a1", date: date, name: name, location: "Richmond Park",
                            typeKey: GC_TYPE_RUNNING, primaryTypeKey: GC_TYPE_RUNNING, typeDisplayName: "Running",
                            isDay: false, isPacePreferred: pace, isSki: false, isSwim: isSwim,
                            isLoadingTrack: laps == nil, hasMap: true,
                            distance: distance, duration: duration, speed: speed, heartRate: heartRate,
                            elevationGain: elevation, power: power, calories: calories,
                            groups: groups, info: [], weather: nil, health: health,
                            laps: laps, lapChoiceName: "As Recorded", lapChoices: [], lapChoiceSelected: 0)
    }

    func builder(_ locale: Locale? = nil) -> ActivityDetailBuilder {
        ActivityDetailBuilder(system: .metric, locale: locale ?? en, calendar: utc)
    }

    // MARK: - Header and KPIs

    func testKpisAreTheFirstFourPresentValues() {
        let model = builder().model(for: input())
        XCTAssertEqual(model.header.kpis.map { $0.caption }, ["Distance", "Duration", "Pace", "Heart Rate"])
        XCTAssertEqual(model.header.kpis.first?.value?.text, "10.20 km")
        XCTAssertEqual(model.header.title, "Morning Run")
        XCTAssertEqual(model.header.location, "Richmond Park")
    }

    func testMissingKpisAreSkippedNotShownAsZero() {
        // No distance (treadmill without footpod), heart rate 0 (no strap): never a 0 tile.
        let model = builder().model(for: input(distance: nu("kilometer", 0), heartRate: nil,
                                               power: nu("watt", 260)))
        XCTAssertEqual(model.header.kpis.map { $0.caption }, ["Duration", "Pace", "Elevation Gain", "Power"])
        XCTAssertFalse(model.header.kpis.contains { $0.value == nil })
    }

    func testSpeedCaptionFollowsPacePreference() {
        let model = builder().model(for: input(pace: false, speed: nu("kph", 28.4)))
        XCTAssertEqual(model.header.kpis[2].caption, "Speed")
        XCTAssertEqual(model.header.kpis[2].value?.value, "28.4")
    }

    func testEmptyNameFallsBackToType() {
        XCTAssertEqual(builder().model(for: input(name: "  ")).header.title, "Running")
    }

    func testFrenchLocale() {
        let model = builder(fr).model(for: input())
        XCTAssertEqual(model.header.kpis.first?.caption, "Distance")
        XCTAssertEqual(model.header.kpis.first?.value?.value, "10,20")
        XCTAssertEqual(model.header.kpis[3].caption, "Fréquence cardiaque")
    }

    // MARK: - Groups

    func testGroupsKeepTheirRelatedValues() {
        let group = ActivityDetailInput.Group(key: "WeightedMeanHeartRate", title: "Heart Rate",
                                              value: nu("bpm", 150),
                                              related: [(label: "Max", value: nu("bpm", 178))],
                                              graphFieldKey: "WeightedMeanHeartRate")
        let model = builder().model(for: input(groups: [group]))
        XCTAssertEqual(model.groups.count, 1)
        XCTAssertEqual(model.groups[0].value.text, "150 bpm")
        XCTAssertEqual(model.groups[0].rows, [ActivityDetailModel.MetricRow(label: "Max", value: FormattedMetric(value: "178", unit: "bpm"))])
        XCTAssertEqual(model.groups[0].graphFieldKey, "WeightedMeanHeartRate")
    }

    // MARK: - Health extension point

    func testHealthItemsComeFromTheirSource() {
        let sameDay = ActivityDetailModel.HealthItem.Input(id: "weight", label: "Weight",
                                                           value: nu("kilogram", 71.5), date: date)
        let earlier = ActivityDetailModel.HealthItem.Input(id: "rhr", label: "Resting HR",
                                                           value: nu("bpm", 48), date: date.addingTimeInterval(-3 * 86_400))
        let model = builder().model(for: input(health: [sameDay, earlier]))
        XCTAssertEqual(model.health.map { $0.id }, ["weight", "rhr"])
        XCTAssertNil(model.health[0].detail, "measured the day of the activity: no date shown")
        XCTAssertNotNil(model.health[1].detail, "measured another day: its date is shown")
        XCTAssertTrue(builder().model(for: input()).health.isEmpty)
    }

    // MARK: - Laps

    func lap(_ km: Double, _ seconds: Double, pace: Double?, label: String? = nil) -> LapRowInput {
        LapRowInput(label: label, distance: nu("kilometer", km), duration: nu("second", seconds),
                    speed: pace.map { nu("minperkm", $0) }, secondary: nu("bpm", 150), tertiary: nil)
    }

    func testLapsRelativeSpeedIsARatioOfSpeeds() {
        // 4:00/km is the fastest; 5:00/km is 4/5 of its speed, not 5/4 or a pace ratio.
        let rows = LapRowBuilder(system: .metric, locale: en, isSki: false, isSwim: false)
            .rows(for: [lap(1, 240, pace: 4.0), lap(1, 300, pace: 5.0), lap(0.4, 120, pace: nil)])
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0].relativeSpeed ?? 0, 1.0, accuracy: 1e-9)
        XCTAssertEqual(rows[1].relativeSpeed ?? 0, 0.8, accuracy: 1e-6)
        XCTAssertNil(rows[2].relativeSpeed, "no speed: no bar, not an empty bar")
        XCTAssertEqual(rows.map { $0.title }, ["Lap 1", "Lap 2", "Lap 3"])
    }

    func testLapTitlesLabelsAndRest() {
        let swim = LapRowBuilder(system: .metric, locale: fr, isSki: false, isSwim: true)
            .rows(for: [lap(0.1, 95, pace: 1.6, label: "Warm up"), lap(0, 30, pace: nil)])
        XCTAssertEqual(swim[0].title, "Warm up")
        XCTAssertEqual(swim[1].title, "Tour 2")
        XCTAssertTrue(swim[1].isRest)
        XCTAssertEqual(swim[1].distance?.value, "Repos")
        XCTAssertNil(swim[1].speed)

        let ski = LapRowBuilder(system: .metric, locale: en, isSki: true, isSwim: false).rows(for: [lap(2, 300, pace: 2.5)])
        XCTAssertEqual(ski[0].title, "Run 1")
    }

    func testSwimLapShowsStrokeAndLengthCount() {
        func swimLap(_ km: Double, stroke: String?, lengths: Double?) -> LapRowInput {
            var input = lap(km, 60, pace: km > 0 ? 2.0 : nil)
            input.stroke = stroke
            input.lengthCount = lengths
            return input
        }
        let rows = LapRowBuilder(system: .metric, locale: en, isSki: false, isSwim: true)
            .rows(for: [swimLap(0.075, stroke: "Freestyle", lengths: 3),
                        swimLap(0, stroke: "Freestyle", lengths: 1),
                        swimLap(0.025, stroke: nil, lengths: nil)])
        XCTAssertEqual(rows[0].title, "Int 1 · 3 len")
        XCTAssertEqual(rows[0].stroke, "Freestyle")
        XCTAssertEqual(rows[1].title, "Lap 2", "a rest keeps the plain title")
        XCTAssertNil(rows[1].stroke, "no stroke on a rest")
        XCTAssertEqual(rows[2].title, "Lap 3", "no count: no interval title")
        XCTAssertNil(rows[2].stroke, "missing stroke is not shown")

        let run = LapRowBuilder(system: .metric, locale: en, isSki: false, isSwim: false)
            .rows(for: [swimLap(1, stroke: "Freestyle", lengths: 3)])
        XCTAssertEqual(run[0].title, "Lap 1")
        XCTAssertNil(run[0].stroke)
    }

    func testLapsSectionTitle() {
        let model = builder().model(for: input(laps: [lap(1, 240, pace: 4), lap(1, 250, pace: 4.2)]))
        XCTAssertEqual(model.laps?.title, "2 Laps")
        XCTAssertEqual(model.laps?.rows.count, 2)
        XCTAssertFalse(model.isLoadingTrack)
        // While the track loads, no lap section rather than an empty one.
        XCTAssertNil(builder().model(for: input(laps: nil)).laps)
    }

    // MARK: - Map builder

    func samples(_ values: [Double?], lapEvery: Int = 1_000) -> [TrackSample] {
        values.enumerated().map { i, v in
            TrackSample(coordinate: CLLocationCoordinate2D(latitude: 51.44 + Double(i) * 0.0001, longitude: -0.27),
                        lapIndex: i / lapEvery, value: v)
        }
    }

    func testMapBucketsFollowQuantilesAndSegmentsJoin() {
        let values: [Double?] = (0..<100).map { Double($0) }
        let out = ActivityMapBuilder(bucketCount: 4).build(samples(values))
        XCTAssertEqual(out.segments.map { $0.bucket }, [0, 1, 2, 3])
        // No gap: each segment starts where the previous one ended.
        for (a, b) in zip(out.segments, out.segments.dropFirst()) {
            XCTAssertEqual(a.coordinates.last?.latitude, b.coordinates.first?.latitude)
        }
        XCTAssertEqual(out.thresholds?.low, 0)
        XCTAssertEqual(out.thresholds?.high, 99)
        XCTAssertEqual(out.southWest.latitude, 51.44, accuracy: 1e-9)
    }

    func testMapBucketsInvertedWhenLowerIsBetter() {
        // Pace: low value = fast = top colour.
        let values: [Double?] = (1...100).map { Double($0) }
        let out = ActivityMapBuilder(bucketCount: 4, betterIsMin: true).build(samples(values))
        XCTAssertEqual(out.segments.map { $0.bucket }, [3, 2, 1, 0])
    }

    func testMapZeroPaceIsMissingWithoutSmoothing() {
        // A stop (pace 0) must not become the fastest colour or the legend's low end.
        let values: [Double?] = [0] + (1...100).map { Double($0) }
        let out = ActivityMapBuilder(bucketCount: 4, betterIsMin: true).build(samples(values))
        XCTAssertNil(out.segments.first?.bucket)
        XCTAssertEqual(out.thresholds?.low, 1)
    }

    func testMapThinningKeepsEveryLapMarker() {
        // 10 000 points thinned by 10; lap 1 is 3 points long, between kept points.
        let laps = (0..<10_000).map { i -> TrackSample in
            TrackSample(coordinate: CLLocationCoordinate2D(latitude: 51.44 + Double(i) * 0.0001, longitude: -0.27),
                        lapIndex: i < 5_001 ? 0 : (i < 5_004 ? 1 : 2), value: 1)
        }
        let out = ActivityMapBuilder(maxPoints: 1_000).build(laps)
        XCTAssertEqual(out.laps.map { $0.index }, [0, 1, 2])
        XCTAssertEqual(out.laps[1].coordinate.latitude, 51.44 + 5_001 * 0.0001, accuracy: 1e-9)
    }

    func testMapMissingValuesAndPlainTrack() {
        let out = ActivityMapBuilder().build(samples(Array(repeating: nil, count: 50)))
        XCTAssertEqual(out.segments.count, 1)
        XCTAssertNil(out.segments[0].bucket, "no gradient value: plain track colour")
        XCTAssertNil(out.thresholds)
    }

    func testMapThinsAndMarksLaps() {
        let values: [Double?] = Array(repeating: 1.0, count: 10_000)
        let out = ActivityMapBuilder(maxPoints: 1_000).build(samples(values, lapEvery: 2_500))
        let points = out.segments.reduce(0) { $0 + $1.coordinates.count }
        XCTAssertLessThanOrEqual(points, 1_002)
        XCTAssertEqual(out.laps.map { $0.index }, [0, 1, 2, 3])
        XCTAssertTrue(ActivityMapBuilder().build([]).segments.isEmpty)
    }

    func testMapSmoothsPaceAsSpeed() {
        // Paces 4 and 6 min/km: the mean speed is 1/4+1/6 over 2, pace 4.8, not 5.
        let builder = ActivityMapBuilder(movingAverage: 2, betterIsMin: true)
        let out = builder.smoothed([4, 6, nil, 0])
        XCTAssertEqual(out[0] ?? 0, 4, accuracy: 1e-9)
        XCTAssertEqual(out[1] ?? 0, 4.8, accuracy: 1e-9)
        XCTAssertNil(out[2], "missing stays missing")
        XCTAssertNil(out[3], "a pace of 0 is not a value")
        // Higher is better: plain mean.
        XCTAssertEqual(ActivityMapBuilder(movingAverage: 2).smoothed([4, 6])[1] ?? 0, 5, accuracy: 1e-9)
    }

    func testMapSmoothsBeforeThinning() {
        // Alternating 0 / 10: smoothed over the raw points every value is near 5, so the
        // range is narrow; smoothing after thinning (every 2nd point) would keep only 0s.
        let values: [Double?] = (0..<4_000).map { $0 % 2 == 0 ? 0 : 10 }
        let out = ActivityMapBuilder(maxPoints: 2_000, movingAverage: 10).build(samples(values))
        XCTAssertEqual(out.thresholds?.high ?? 0, 5, accuracy: 1e-9)
        XCTAssertEqual(out.thresholds?.low ?? 0, 0, accuracy: 1e-9, "first point has a window of one")
    }

    // MARK: - Chart

    func testChartIsThinnedNotAveraged() {
        let points = (0..<1_000).map { TrackChartModel.Point(x: Double($0), y: Double($0 % 7)) }
        let thinned = TrackChartBuilder.thinned(points, max: 100)
        XCTAssertLessThanOrEqual(thinned.count, 101)
        XCTAssertEqual(thinned.last, points.last)
        // Every kept point is an original point: no averaged (wrong) pace.
        let original = Set(points)
        XCTAssertTrue(thinned.allSatisfy { original.contains($0) })
        XCTAssertEqual(TrackChartBuilder.thinned(Array(points.prefix(50)), max: 100).count, 50)
    }

    func testChartSkipsZeroPace() throws {
        let xy: [Double] = [0, 5, 60, 0, 120, 5.5]
        let pace = try XCTUnwrap(GCStatsDataSerieWithUnit(GCUnit(forKey: "minperkm"), xUnit: GCUnit(forKey: "second"),
                                                          andSerie: GCStatsDataSerie(arrayOfDouble: xy as [NSNumber])))
        XCTAssertEqual(TrackChartBuilder.points(of: pace).map { $0.y }, [5.0, 5.5])
    }

    /// A stop is a point with no value (its y is 0), in any unit.
    func testChartSkipsNoValuePoints() throws {
        let serie = try XCTUnwrap(GCStatsDataSerie(arrayOfDouble: [0, 150] as [NSNumber]))
        serie.addDataPointNoValueWith(x: 60)
        serie.addDataPointWith(x: 120, andY: 152)
        let hr = try XCTUnwrap(GCStatsDataSerieWithUnit(GCUnit(forKey: "bpm"), xUnit: GCUnit(forKey: "second"),
                                                        andSerie: serie))
        XCTAssertEqual(TrackChartBuilder.points(of: hr).map { $0.y }, [150, 152])
    }

    // MARK: - Full map: tap a point, fastest km/mile (#169)

    /// A track going north, one point per second, ~11 m apart, 10 m of distance each.
    func mapPoints(_ count: Int) -> [MapTrackPoint] {
        (0..<count).map { i in
            MapTrackPoint(index: i, coordinate: CLLocationCoordinate2D(latitude: 51.44 + Double(i) * 0.0001, longitude: -0.27),
                          elapsed: Double(i), distanceMeters: Double(i) * 10)
        }
    }

    func selectionData(_ series: [PointValueSeries], points: Int = 100, unit: String = "kilometer") -> MapSelectionData {
        MapSelectionData(index: MapPointIndex(points: mapPoints(points)), series: series,
                         distanceUnit: GCUnit(forKey: unit), strings: .forLocale(en))
    }

    func testMapNearestPointWithinTolerance() throws {
        let index = MapPointIndex(points: mapPoints(100))
        // 3 m east of point 40.
        let near = CLLocationCoordinate2D(latitude: 51.44 + 40 * 0.0001, longitude: -0.27 + 3 / (MapPointIndex.metersPerDegree * cos(51.444 * .pi / 180)))
        XCTAssertEqual(try XCTUnwrap(index.nearest(to: near, within: 30)).index, 40)
        XCTAssertNil(index.nearest(to: near, within: 1), "further than the tolerance: no selection")
        XCTAssertNil(MapPointIndex(points: []).nearest(to: near, within: 30))
    }

    func testMapNearestPointFirstPassageWinsTie() throws {
        // Out and back over the same coordinates: the first passage is selected.
        let out = mapPoints(10)
        let back = out.reversed().enumerated().map { i, p in
            MapTrackPoint(index: 10 + i, coordinate: p.coordinate, elapsed: Double(10 + i), distanceMeters: Double(10 + i) * 10)
        }
        let index = MapPointIndex(points: out + back)
        XCTAssertEqual(try XCTUnwrap(index.nearest(to: out[3].coordinate, within: 5)).index, 3)
    }

    func testMapPointAtElapsedAndWindowTrack() throws {
        let index = MapPointIndex(points: mapPoints(100))
        XCTAssertEqual(try XCTUnwrap(index.point(atElapsed: 12.5)).index, 13)
        XCTAssertEqual(try XCTUnwrap(index.point(atElapsed: 500)).index, 99)
        XCTAssertEqual(index.coordinates(from: 10, to: 20).count, 11)
    }

    func testMapPointValueSmoothsPaceAsSpeed() throws {
        // Paces 4 and 6 min/km either side of t = 10: the 10 s mean is the pace of the
        // mean speed, 4.8, not 5. A pace of 0 (a stop) and missing values are not values.
        let pace = PointValueSeries(key: "pace", name: "Pace", unit: try XCTUnwrap(GCUnit(forKey: "minperkm")), betterIsMin: true,
                                    x: [0, 8, 9, 11, 30], y: [100, 4, 0, 6, nil])
        XCTAssertEqual(pace.x, [0, 8, 11])
        XCTAssertEqual(try XCTUnwrap(pace.average(at: 10, window: 10)), 4.8, accuracy: 1e-9)
        XCTAssertNil(pace.average(at: 30, window: 10), "only missing values near: no value, never 0")
        let hr = PointValueSeries(key: "hr", name: "HR", unit: try XCTUnwrap(GCUnit(forKey: "bpm")), betterIsMin: false,
                                  x: [4, 5, 15, 16], y: [140, 150, 160, 170])
        XCTAssertEqual(try XCTUnwrap(hr.average(at: 10, window: 10)), 155, accuracy: 1e-9, "both ends included")
        XCTAssertEqual(try XCTUnwrap(hr.average(at: 4, window: 2)), 145, accuracy: 1e-9)
    }

    func testMapPointCardColourFieldFirstAndMissingLeftOut() throws {
        let hr = PointValueSeries(key: "hr", name: "Heart Rate", unit: try XCTUnwrap(GCUnit(forKey: "bpm")), betterIsMin: false,
                                  x: [48, 50, 52], y: [148, 150, 152])
        let pace = PointValueSeries(key: "pace", name: "Pace", unit: try XCTUnwrap(GCUnit(forKey: "minperkm")), betterIsMin: true,
                                    x: [50], y: [5])
        let cadence = PointValueSeries(key: "cad", name: "Cadence", unit: try XCTUnwrap(GCUnit(forKey: "stepsPerMinute")), betterIsMin: false,
                                       x: [0], y: [170])
        let data = selectionData([hr, pace, cadence])
        let formatter = MetricFormatter(system: .metric, locale: en)
        let point = try XCTUnwrap(data.index.point(atElapsed: 50))
        let card = data.card(for: point, firstKey: "pace", formatter: formatter)
        XCTAssertEqual(card.values.map { $0.label }, ["Pace", "Heart Rate"], "colour field first; cadence has no value near")
        XCTAssertEqual(card.values.last?.value.value.hasPrefix("150"), true, "mean of 148, 150, 152")
        XCTAssertTrue(card.title.contains(" · ") && card.title.contains("km"), "time and distance at the point: \(card.title)")
        XCTAssertEqual(card.footnote, "10 s average")
    }

    func testMapFastestWindowKmAndMile() throws {
        let formatter = MetricFormatter(system: .metric, locale: en)
        let km = try XCTUnwrap(selectionData([]).fastest(start: 20, end: 30, duration: 252, formatter: formatter))
        XCTAssertEqual(km.title, "Fastest km")
        XCTAssertEqual(km.track.count, 11)
        XCTAssertEqual(km.start.latitude, 51.44 + 20 * 0.0001, accuracy: 1e-9)
        XCTAssertEqual(km.end.latitude, 51.44 + 30 * 0.0001, accuracy: 1e-9)
        XCTAssertTrue(km.subtitle.hasPrefix("From "), km.subtitle)
        XCTAssertEqual(selectionData([]).fastestMeters, 1_000)

        let mile = selectionData([], unit: "mile")
        XCTAssertTrue(mile.fastestIsMile)
        XCTAssertEqual(mile.fastestMeters, 1_609.344, accuracy: 1e-3)
        XCTAssertEqual(mile.fastest(start: 20, end: 30, duration: 400, formatter: formatter)?.title, "Fastest mile")
        XCTAssertNil(mile.fastest(start: 30, end: 20, duration: 400, formatter: formatter), "empty window")
    }

    /// An invented run read through `GCActivity`: 300 s at 3 m/s, 300 s at 5 m/s, 300 s at
    /// 3 m/s. Heart rate is 100 + seconds / 10, missing for the first 5 s, with a stop at
    /// 700 s. The first trackpoint is 7 s after the activity's date.
    func recordedRun(seconds: Int = 900) -> GCActivity {
        let act = GCActivity()
        act.activityId = "map_selection_run"
        act.date = date
        act.changeActivityType(GCActivityType.running())
        func field(_ flag: gcFieldFlag) -> GCField { GCField(for: flag, andActivityType: act.activityType)! }
        func value(_ f: GCField, _ unit: GCUnit, _ v: Double) -> GCActivitySummaryValue {
            GCActivitySummaryValue(for: f, value: GCNumberWithUnit(unit: unit, andValue: v))
        }
        let hr = field(.weightedMeanHeartRate), speed = field(.weightedMeanSpeed), distance = field(.sumDistance)
        var points: [GCTrackPoint] = []
        var meters = 0.0
        for i in 0..<seconds {
            let mps = (300..<600).contains(i) ? 5.0 : 3.0
            var values = [speed: value(speed, GCUnit.mps(), mps), distance: value(distance, GCUnit.meter(), meters)]
            if i >= 5 {
                values[hr] = value(hr, GCUnit.bpm(), 100 + Double(i) / 10)
            }
            let coordinate = CLLocationCoordinate2D(latitude: 51.44 + meters / MapPointIndex.metersPerDegree, longitude: -0.27)
            if let point = GCTrackPoint(coordinate2D: coordinate, at: date.addingTimeInterval(7 + Double(i)), for: values, in: act) {
                if i == 700 {
                    point.recordTrackEventType(.stop, in: act)
                }
                points.append(point)
                act.trackFlags |= point.trackFlags
            }
            meters += mps
        }
        act.trackpoints = points
        return act
    }

    /// Laps by heart rate zone: a point on a lap boundary, as the first one, belongs to no
    /// lap (`lapIndex` -1). Reading it crashed the map and the track graph.
    func testZoneLapsWithPointsInNoLap() throws {
        let act = recordedRun()
        let hr = try XCTUnwrap(GCField(for: .weightedMeanHeartRate, andActivityType: act.activityType))
        let calculator = try XCTUnwrap(GCHealthZoneCalculator(forValues: [100, 130, 160, 200], in: GCUnit.bpm(),
                                                              withNames: [], field: hr, for: .manual))
        act.registerLaps(act.compoundLap(for: calculator), forName: "zones")
        XCTAssertTrue(act.useLaps("zones"))
        let points = try XCTUnwrap(act.trackpoints)
        XCTAssertNil(points[0].lapNumber, "the first point is on the boundary")
        XCTAssertEqual(points[100].lapNumber, 0)
        XCTAssertEqual(points[850].lapNumber, 2)

        let map = try XCTUnwrap(ActivityMapModel.make(activity: act, field: hr, compare: nil, system: .metric, locale: en))
        XCTAssertEqual(map.laps.map { $0.id }, [0, 1, 2], "one marker per zone, none for no lap")

        var config = TrackGraphConfig(fieldKey: hr.key)
        config.showLaps = true
        XCTAssertNotNil(TrackGraphSource.data(activity: act, config: config, compare: nil))
        XCTAssertNotNil(LapDetailInput(activity: act, lapIndex: 1))
    }

    func testMapMarksALapOnceAndSkipsPointsInNoLap() {
        // Zones 0, 1, then 0 again, with boundary points in no lap.
        let indices: [Int?] = [nil, 0, 0, nil, 1, 1, nil, 0, 0]
        let laps = indices.enumerated().map { i, lap in
            TrackSample(coordinate: CLLocationCoordinate2D(latitude: 51.44 + Double(i) * 0.0001, longitude: -0.27),
                        lapIndex: lap, value: 1)
        }
        let out = ActivityMapBuilder().build(laps)
        XCTAssertEqual(out.laps.map { $0.index }, [0, 1])
        XCTAssertEqual(out.laps.first?.coordinate.latitude ?? 0, 51.4401, accuracy: 1e-9)
    }

    func testMapSelectionSeriesAndPointsShareTheirTimeOrigin() throws {
        let act = recordedRun()
        let data = try XCTUnwrap(MapSelectionData.make(activity: act, locale: en))
        let key = try XCTUnwrap(GCField(for: .weightedMeanHeartRate, andActivityType: act.activityType)).key
        let hr = try XCTUnwrap(data.series.first { $0.key == key })
        XCTAssertEqual(data.index.points.first?.elapsed, 0)
        for elapsed in [50.0, 400, 800] {
            let point = try XCTUnwrap(data.index.point(atElapsed: elapsed))
            XCTAssertEqual(point.elapsed, elapsed)
            XCTAssertEqual(try XCTUnwrap(hr.average(at: point.elapsed, window: 10)), 100 + elapsed / 10, accuracy: 0.01)
        }
        XCTAssertNil(hr.average(at: 2, window: 2), "no heart rate yet: missing, not 0")
        XCTAssertNil(hr.average(at: 700, window: 1), "a stop: missing, not 0")
    }

    func testMapFastestWindowFromActivity() throws {
        let formatter = MetricFormatter(system: .metric, locale: en)
        let act = recordedRun()
        let data = try XCTUnwrap(MapSelectionData.make(activity: act, locale: en))
        let fastest = try XCTUnwrap(data.makeFastest(activity: act, formatter: formatter))
        // 1 km at 5 m/s is 200 s, somewhere in the 5 m/s section (900 m to 2400 m).
        XCTAssertEqual(Double(fastest.track.count), 201, accuracy: 4)
        let from = (fastest.start.latitude - 51.44) * MapPointIndex.metersPerDegree
        let to = (fastest.end.latitude - 51.44) * MapPointIndex.metersPerDegree
        XCTAssertGreaterThan(from, 880)
        XCTAssertLessThan(to, 2_420)
        XCTAssertEqual(to - from, 1_000, accuracy: 20)

        let short = recordedRun(seconds: 100)
        XCTAssertNil(try XCTUnwrap(MapSelectionData.make(activity: short, locale: en)).makeFastest(activity: short, formatter: formatter),
                     "300 m: no fastest km")
    }

    func testMapGradientLeavesOutAStop() throws {
        let act = recordedRun()
        let field = try XCTUnwrap(GCField(for: .weightedMeanHeartRate, andActivityType: act.activityType))
        let model = try XCTUnwrap(ActivityMapModel.make(activity: act, field: field, compare: nil, system: .metric, locale: en))
        let low = try XCTUnwrap(model.legend).low
        XCTAssertTrue(low.hasPrefix("10"), "lowest heart rate is about 100, the stop is not 0: \(low)")
    }
}
