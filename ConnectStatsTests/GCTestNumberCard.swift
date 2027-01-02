//  MIT License
//
//  Created on 01/01/2027 for ConnectStats
//
//  Copyright (c) 2027 Brice Rosenzweig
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

/// The number card (issue #238): which ways it offers, what its history has, and that it agrees
/// with the field's stats screen. Every activity is invented.
@MainActor
final class GCTestNumberCard: XCTestCase {

    private var helper: GCTestsHelper?
    private var organizer: GCActivitiesOrganizer!
    private var db: FMDatabase!

    private let heartRate = "WeightedMeanHeartRate"
    /// A running speed is stored under the key of its pace.
    private let speed = GCField(for: .weightedMeanSpeed, andActivityType: GC_TYPE_RUNNING)!.key!
    private let gain = "GainElevation"

    override func setUp() async throws {
        try await super.setUp()
        let helper = GCTestsHelper()
        helper.setUp()
        self.helper = helper
        RZFileOrganizer.removeEditableFile("test_number_card.db")
        db = FMDatabase(path: RZFileOrganizer.writeableFilePath("test_number_card.db"))
        db.open()
        GCActivitiesOrganizer.ensureDbStructure(db)
        organizer = GCActivitiesOrganizer(testModeWithDb: db)
    }

    override func tearDown() async throws {
        organizer = nil
        db.close()
        db = nil
        helper?.tearDown()
        helper = nil
        try await super.tearDown()
    }

    // MARK: - Invented activities

    /// Monday 30 Nov 2026 plus `day` days.
    private func date(_ day: Int) -> Date { Date(timeIntervalSince1970: 1_796_023_800 + Double(day) * 86_400) }

    @discardableResult
    private func add(_ id: String, day: Int, type: GCActivityType = GCActivityType.running(), hr: Double? = 150,
                     mps: Double = 3, gain: Double? = nil, maxMps: Double? = nil, track: Bool = false) -> GCActivity {
        let act = GCActivity()
        act.activityId = id
        act.activityName = id
        act.location = ""
        act.date = date(day)
        act.changeActivityType(type)
        func field(_ key: String) -> GCField { GCField(forKey: key, andActivityType: act.activityType)! }
        var values: [GCField: GCActivitySummaryValue] = [:]
        func set(_ key: String, _ unit: GCUnit, _ value: Double) {
            values[field(key)] = GCActivitySummaryValue(for: field(key), value: GCNumberWithUnit(unit: unit, andValue: value))
        }
        set("SumDistance", GCUnit.meter(), 10_000)
        set("SumDuration", GCUnit.second(), 10_000 / mps)
        set(GCField(for: .weightedMeanSpeed, andActivityType: act.activityType)!.key, GCUnit.mps(), mps)
        if let hr { set(heartRate, GCUnit.bpm(), hr); set("MaxHeartRate", GCUnit.bpm(), hr + 20) }
        if let maxMps { set("MaxPace", GCUnit.mps(), maxMps) }
        if let gain { set(self.gain, GCUnit(forKey: "meterelevation")!, gain) }
        act.updateSummaryData(values)
        if track {
            addTrack(to: act)
        }
        organizer.registerTemporaryActivity(act, forActivityId: id)
        return act
    }

    /// 400 points at 100 m of altitude, two laps.
    private func addTrack(to act: GCActivity) {
        func field(_ flag: gcFieldFlag) -> GCField { GCField(for: flag, andActivityType: act.activityType)! }
        func value(_ flag: gcFieldFlag, _ unit: GCUnit, _ v: Double) -> GCActivitySummaryValue {
            GCActivitySummaryValue(for: field(flag), value: GCNumberWithUnit(unit: unit, andValue: v))
        }
        let start = act.date
        let coordinate = CLLocationCoordinate2D(latitude: 51.5, longitude: -0.1)
        var points: [GCTrackPoint] = []
        for i in 0..<400 {
            let values = [
                field(.weightedMeanHeartRate): value(.weightedMeanHeartRate, GCUnit.bpm(), i < 200 ? 140 : 160),
                field(.weightedMeanSpeed): value(.weightedMeanSpeed, GCUnit.mps(), 3),
                field(.sumDistance): value(.sumDistance, GCUnit.meter(), Double(i) * 3),
                field(.altitudeMeters): value(.altitudeMeters, GCUnit.meter(), 100),
            ]
            let place = CLLocationCoordinate2D(latitude: 51.5 + Double(i) * 2.7e-5, longitude: -0.1)
            if let point = GCTrackPoint(coordinate2D: place, at: start.addingTimeInterval(Double(i)), for: values, in: act) {
                points.append(point)
            }
        }
        let laps = [(0.0, 140.0, 12.0), (200.0, 160.0, 0.0)].compactMap { offset, hr, gain in
            GCLap(summaryValues: [
                field(.sumDistance): value(.sumDistance, GCUnit.meter(), 600),
                field(.sumDuration): value(.sumDuration, GCUnit.second(), 200),
                field(.weightedMeanSpeed): value(.weightedMeanSpeed, GCUnit.mps(), 3),
                field(.weightedMeanHeartRate): value(.weightedMeanHeartRate, GCUnit.bpm(), hr),
                field(.altitudeMeters): value(.altitudeMeters, GCUnit.meter(), gain),
            ], starting: start.addingTimeInterval(offset), at: coordinate, for: act)
        }
        act.update(withTrackpoints: points, andLaps: laps)
    }

    private func ref(_ key: String, _ id: String, type: String = GC_TYPE_RUNNING) -> NumberRef {
        NumberRef(fieldKey: key, typeKey: type, place: .activity(id: id))
    }

    private func history(_ ref: NumberRef) throws -> NumberHistoryInput {
        let input = try XCTUnwrap(NumberCardSource.input(ref, organizer: organizer, health: nil))
        let request = try XCTUnwrap(NumberCardSource.HistoryRequest(ref, unit: input.value.unit, organizer: organizer, health: nil))
        return NumberCardSource.history(request)
    }

    private func builder(_ locale: String = "en_GB") -> NumberCardBuilder {
        NumberCardBuilder(system: .metric, locale: Locale(identifier: locale), calendar: GCAppGlobal.calculationCalendar())
    }

    // MARK: - Ways

    func testOnlyTheWaysThatShowSomething() {
        XCTAssertEqual(NumberWay.available(graphFieldKey: "a", lapValues: 5, statsValues: 2), [.graph(fieldKey: "a"), .laps, .overTime])
        XCTAssertEqual(NumberWay.available(graphFieldKey: nil, lapValues: 0, statsValues: 9), [.overTime], "calories")
        XCTAssertEqual(NumberWay.available(graphFieldKey: nil, lapValues: 1, statsValues: 1), [], "one lap, one activity: the number itself")
    }

    func testWaysOfAnActivityWithATrack() throws {
        add("track", day: 1, gain: 12, track: true)
        func input(_ key: String) throws -> NumberCardInput {
            try XCTUnwrap(NumberCardSource.input(ref(key, "track"), organizer: organizer, health: nil))
        }
        XCTAssertEqual(try input(heartRate).graphFieldKey, heartRate)
        XCTAssertEqual(try input("MaxHeartRate").graphFieldKey, heartRate, "a maximum is on the graph of its average")
        XCTAssertEqual(try input("SumDistance").graphFieldKey, gain, "the distance has the elevation profile")
        XCTAssertNil(try input("SumDuration").graphFieldKey)
        XCTAssertEqual(try input(heartRate).lapValues, 2)
        XCTAssertEqual(try input(gain).lapValues, 2, "a flat lap has a gain of 0, which is a value")
        XCTAssertEqual(try input(heartRate).related.map(\.ref?.fieldKey), ["MaxHeartRate", "MinHeartRate"])
        XCTAssertEqual(try input("MaxHeartRate").related.map(\.ref?.fieldKey), [heartRate, "MinHeartRate"], "and back")
    }

    func testNoTrackNoGraphNorLaps() throws {
        add("plain", day: 1)
        let input = try XCTUnwrap(NumberCardSource.input(ref(heartRate, "plain"), organizer: organizer, health: nil))
        XCTAssertNil(input.graphFieldKey)
        XCTAssertEqual(input.lapValues, 0)
        XCTAssertNil(NumberCardSource.input(ref(gain, "plain"), organizer: organizer, health: nil), "no value, no card")
        XCTAssertNil(NumberCardSource.input(ref(heartRate, "gone"), organizer: organizer, health: nil))
    }

    // MARK: - History

    func testTheLastTwelveEndWithThisActivity() throws {
        for day in 0..<20 { add("run\(day)", day: day, hr: 140 + Double(day)) }
        let points = try history(ref(heartRate, "run14")).points
        XCTAssertEqual(points.map(\.activityId), (3...14).map { "run\($0)" }, "oldest first, not the 12 latest")
        XCTAssertEqual(points.filter(\.isCurrent).map(\.activityId), ["run14"])
        XCTAssertEqual(points.last?.value?.value, 154)
        XCTAssertEqual(try history(ref(heartRate, "run1")).points.count, 2, "an old one has fewer before it")
    }

    func testOrderOfImportDoesNotMatter() throws {
        for day in [3, 0, 4, 1, 2] { add("run\(day)", day: day) }
        XCTAssertEqual(try history(ref(heartRate, "run4")).points.map(\.activityId), (0...4).map { "run\($0)" })
    }

    func testAMissingValueIsAGapAndNeverZero() throws {
        add("a", day: 1, hr: 140)
        add("none", day: 2, hr: nil)
        add("zero", day: 3, hr: 0)
        add("b", day: 4, hr: 160)
        let input = try history(ref(heartRate, "b"))
        XCTAssertEqual(input.points.map { $0.value?.value }, [140, nil, nil, 160])
        let card = try XCTUnwrap(NumberCardSource.input(ref(heartRate, "b"), organizer: organizer, health: nil))
        let drawn = try XCTUnwrap(builder().model(card, history: input)?.history)
        XCTAssertEqual(drawn.points.map(\.position), [0, nil, nil, 1])
        XCTAssertEqual(drawn.bottom, "140 bpm")
        XCTAssertTrue(drawn.points[1].accessibilityLabel.hasSuffix("no value"))
        XCTAssertTrue(drawn.points[3].accessibilityLabel.hasSuffix("160 bpm, this one"))
    }

    func testAFlatRunIsAZeroNotAGap() throws {
        add("flat", day: 1, gain: 0)
        add("unknown", day: 2)
        add("hill", day: 3, gain: 200)
        let input = try history(ref(gain, "hill"))
        XCTAssertEqual(input.points.map { $0.value?.value }, [0, nil, 200])
        XCTAssertTrue(input.isTotal)
    }

    /// Trail running is with running, as on the field's screen; another sport and an ignored activity aren't.
    func testSameActivitiesAsTheStats() throws {
        let trail = try XCTUnwrap(GCActivityType(forKey: "trail_running"))
        add("run", day: 1, hr: 141)
        add("trail", day: 2, type: trail, hr: 142)
        add("ride", day: 3, type: GCActivityType.cycling(), hr: 143)
        add("ignored", day: 4, hr: 144).skipAlways = true
        add("last", day: 5, hr: 145)
        let ref = ref(heartRate, "last")
        let card = try history(ref)
        XCTAssertEqual(card.points.map(\.activityId), ["run", "trail", "last"])
        XCTAssertEqual(try history(self.ref(heartRate, "trail")).points.map(\.activityId), ["run", "trail"])

        let stats = GCModernOneFieldBridge.history(field: try XCTUnwrap(ref.field), config: StatsControls().config(from: nil),
                                                   organizer: organizer)
        let serie = try XCTUnwrap(stats.dataSerie(0))
        XCTAssertEqual((0..<Int(serie.count())).compactMap { serie[UInt($0)]?.y_data }.sorted(),
                       card.points.compactMap { $0.value?.value }.sorted())
    }

    /// A speed the stats leave out as not plausible is a gap, but this activity's own number shows.
    func testImplausibleValuesAreLeftOutAsInTheStats() throws {
        add("a", day: 1, mps: 3)
        add("stopped", day: 2, mps: 0.3)
        add("b", day: 3, mps: 4)
        XCTAssertNil(try history(ref(speed, "b")).points[1].value)
        XCTAssertNotNil(try history(ref(speed, "stopped")).points[1].value)
    }

    func testAFasterPaceIsHigher() throws {
        add("slow", day: 1, mps: 1000 / 360.0)   // 6:00
        add("fast", day: 2, mps: 1000 / 240.0)   // 4:00
        add("mid", day: 3, mps: 1000 / 300.0)    // 5:00
        let card = try XCTUnwrap(NumberCardSource.input(ref(speed, "mid"), organizer: organizer, health: nil))
        let model = try XCTUnwrap(builder().model(card, history: try history(ref(speed, "mid"))))
        XCTAssertEqual(model.value.text, "05:00 min/km")
        let drawn = try XCTUnwrap(model.history)
        XCTAssertEqual(drawn.top, "04:00 min/km")
        XCTAssertEqual(drawn.bottom, "06:00 min/km")
        for (found, expected) in zip(drawn.points.compactMap(\.position), [0, 1, 0.5]) {
            XCTAssertEqual(found, expected, accuracy: 1e-6)
        }
    }

    /// The fastest speed of a run reads as a pace in the activity, so in its card and the history too.
    func testMaximumInTheUnitOfItsAverage() throws {
        add("a", day: 1, mps: 3, maxMps: 4)
        add("b", day: 2, mps: 3, maxMps: 5)
        let card = try XCTUnwrap(NumberCardSource.input(ref("MaxPace", "b"), organizer: organizer, health: nil))
        XCTAssertEqual(card.value.unit.key, "minperkm")
        XCTAssertEqual(card.value.value, 1000 / 5 / 60, accuracy: 1e-6)
        XCTAssertEqual(try history(ref("MaxPace", "b")).points.compactMap { $0.value?.unit.key }, ["minperkm", "minperkm"])
    }

    func testAValueInAnotherKindOfUnitIsAGap() throws {
        add("a", day: 1)
        let request = try XCTUnwrap(NumberCardSource.HistoryRequest(ref(heartRate, "a"), unit: GCUnit.bpm(),
                                                                    organizer: organizer, health: nil))
        XCTAssertNil(NumberCardSource.comparable(GCNumberWithUnit(name: "kilometer", andValue: 10), request))
        XCTAssertEqual(NumberCardSource.comparable(GCNumberWithUnit(name: "bpm", andValue: 150), request)?.value, 150)
    }

    func testNothingEarlierSaysSo() throws {
        add("only", day: 1)
        let card = try XCTUnwrap(NumberCardSource.input(ref(heartRate, "only"), organizer: organizer, health: nil))
        let loading = try XCTUnwrap(builder().model(card, history: nil))
        XCTAssertTrue(loading.isLoadingHistory)
        XCTAssertNil(loading.note)
        let model = try XCTUnwrap(builder("fr_FR").model(card, history: try history(ref(heartRate, "only"))))
        XCTAssertNil(model.history)
        XCTAssertEqual(model.note, "Aucune activité précédente n’a cette valeur.")
        XCTAssertEqual(model.ways, [])
    }

    /// The first activity has nothing before it, but the stats have the later ones.
    func testTheFirstActivityStillHasItsStats() throws {
        add("first", day: 1)
        add("second", day: 2)
        XCTAssertEqual(try history(ref(heartRate, "first")).statsValues, 2)
    }

    // MARK: - The same number everywhere

    /// On every activity of the showcase fixture (run, ride, swim, hike, ski, strength): each number
    /// that can be tapped has a card with the very text it shows, and its history ends with it.
    /// Then the history against what the field's stats screen is made of.
    func testCardsAgreeWithTheActivityAndTheStats() throws {
        try GCTestShowcaseFixture.skipWithoutSourceTree()
        let folder = URL(fileURLWithPath: RZFileOrganizer.writeableFilePath("number_card_fixture"))
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try UITestFixture.install(from: GCTestShowcaseFixture.fixture, into: folder, now: Date(), calendar: Calendar.current)
        let db = try XCTUnwrap(FMDatabase(path: folder.appendingPathComponent("activities.db").path))
        XCTAssertTrue(db.open())
        defer { db.close() }
        organizer = GCActivitiesOrganizer(testModeWithDb: db)
        let activities: [GCActivity] = organizer.activities
        XCTAssertGreaterThan(activities.count, 300)

        var numbers = 0
        var slowest = 0.0
        for activity in activities {
            let model = ActivityDetailStore.builder().model(for: ActivityDetailInput(activity: activity, autoLapChoices: nil))
            var shown = model.header.kpis.compactMap { kpi in kpi.fieldKey.map { ($0, kpi.value?.text) } }
            shown += model.groups.map { ($0.id, $0.value.text) }
            for (key, text) in shown {
                let ref = model.number(key)
                let store = NumberCardStore(organizer: organizer, health: nil)
                let input = try XCTUnwrap(NumberCardSource.input(ref, organizer: organizer, health: nil),
                                          "\(activity.activityType) \(key) has no card")
                let start = Date()
                let history = try self.history(ref)
                slowest = max(slowest, Date().timeIntervalSince(start))
                store.publish(history, for: input, generation: store.generation)
                XCTAssertEqual(store.model?.value.text, text, "\(activity.activityId) \(key)")
                XCTAssertEqual(history.points.last?.activityId, activity.activityId)
                XCTAssertLessThanOrEqual(history.points.count, NumberCardSource.historyCount)
                numbers += 1
            }
        }
        print("number cards: \(numbers) numbers of \(activities.count) activities, slowest history \(slowest * 1000) ms")
        XCTAssertGreaterThan(numbers, 2_000)

        for (type, flag) in [(GC_TYPE_RUNNING, gcFieldFlag.weightedMeanSpeed), (GC_TYPE_RUNNING, .weightedMeanHeartRate),
                             (GC_TYPE_RUNNING, .sumDistance), (GC_TYPE_CYCLING, .altitudeMeters), (GC_TYPE_SWIMMING, .weightedMeanSpeed)] {
            let field = try XCTUnwrap(GCField(for: flag, andActivityType: type))
            let newest = try XCTUnwrap(activities.first { $0.activityType == type && $0.numberWithUnit(for: field) != nil })
            let card = try history(ref(field.key, newest.activityId, type: type))
            let stats = GCModernOneFieldBridge.history(field: field, config: StatsControls().config(from: nil), organizer: organizer)
            let unit = try XCTUnwrap(stats.yUnit(0))
            let serie = try XCTUnwrap(stats.dataSerie(0))
            var byDate: [Int: Double] = [:]
            for index in 0..<serie.count() {
                if let point = serie[index] { byDate[Int(point.x_data)] = point.y_data }
            }
            let values = card.points.compactMap { point in point.value.map { (point.date, $0.convert(to: unit).value) } }
            XCTAssertEqual(values.count, NumberCardSource.historyCount, "\(type) \(field.key)")
            for (date, value) in values {
                let inStats = try XCTUnwrap(byDate[Int(date.timeIntervalSinceReferenceDate)], "\(type) \(field.key) \(date)")
                XCTAssertEqual(value, inStats, accuracy: abs(inStats) * 1e-9, "\(type) \(field.key) \(date)")
            }
        }
    }

    // MARK: - Weight

    private func weight(_ kg: Double, day: Int) -> GCHealthMeasure {
        let rv = GCHealthMeasure()
        rv.field = GCHealthMeasure.weight()
        rv.date = date(day)
        rv.value = GCNumberWithUnit(name: "kilogram", andValue: kg)
        rv.measureId = "w\(day)"
        return rv
    }

    func testWeightHasItsMeasures() throws {
        GCHealthOrganizer.ensureDbStructure(db)
        let health = try XCTUnwrap(GCHealthOrganizer(testModeWithDb: db, andThread: nil))
        health.measures = [weight(72, day: 9), weight(71, day: 5), weight(70, day: 1)]
        let field = try XCTUnwrap(GCHealthMeasure.weight())
        let ref = NumberRef(fieldKey: field.key, typeKey: field.activityType, place: .measure(date: date(5)))
        let card = try XCTUnwrap(NumberCardSource.input(ref, organizer: organizer, health: health))
        XCTAssertEqual(card.value.value, 71)
        let request = try XCTUnwrap(NumberCardSource.HistoryRequest(ref, unit: card.value.unit, organizer: organizer, health: health))
        let history = NumberCardSource.history(request)
        XCTAssertEqual(history.points.map { $0.value?.value }, [70, 71])
        XCTAssertEqual(builder().model(card, history: history)?.ways, [.overTime])
        XCTAssertEqual(history.points.compactMap(\.activityId), [], "a measure opens nothing")
    }

    // MARK: - Laps

    func testLapByLap() throws {
        add("track", day: 1, track: true)
        let input = try XCTUnwrap(NumberCardSource.laps(ref(speed, "track"), organizer: organizer))
        let model = builder().laps(input)
        XCTAssertEqual(model.rows.map(\.title), ["Lap 1", "Lap 2"])
        let hr = builder().laps(try XCTUnwrap(NumberCardSource.laps(ref(heartRate, "track"), organizer: organizer)))
        XCTAssertEqual(hr.rows.map { $0.value?.text }, ["140 bpm", "160 bpm"])
        XCTAssertEqual(hr.rows[0].relative ?? 0, 140 / 160, accuracy: 1e-9)
    }

    func testLapBarsOfAPaceAreARatioOfSpeeds() {
        func pace(_ value: Double) -> GCNumberWithUnit { GCNumberWithUnit(name: "minperkm", andValue: value) }
        let rows = builder().laps(NumberLapsInput(title: "", rows: [("1", pace(4)), ("2", pace(5)), ("3", nil)])).rows
        XCTAssertEqual(rows[0].relative ?? 0, 1, accuracy: 1e-6)
        XCTAssertEqual(rows[1].relative ?? 0, 0.8, accuracy: 1e-6)
        XCTAssertNil(rows[2].relative)
        XCTAssertNil(rows[2].value, "missing, not 0")
    }

    /// A lap the app works out adds up the altitude of its points as "elevation gain": never shown.
    func testNoTotalsOfCalculatedLaps() throws {
        let act = add("track", day: 1, gain: 12, track: true)
        let gainField = try XCTUnwrap(GCField(forKey: gain, andActivityType: GC_TYPE_RUNNING))
        let hrField = try XCTUnwrap(GCField(forKey: heartRate, andActivityType: GC_TYPE_RUNNING))
        XCTAssertTrue(NumberCardSource.lapsHave(gainField, in: act))
        act.calculatedLapName = GC_LAPS_SPLIT_DISTHALF
        XCTAssertFalse(NumberCardSource.lapsHave(gainField, in: act))
        XCTAssertTrue(NumberCardSource.lapsHave(hrField, in: act))
        XCTAssertEqual(NumberCardSource.input(ref(gain, "track"), organizer: organizer, health: nil)?.lapValues, 0)
        act.calculatedLapName = GC_LAPS_RECORDED
        XCTAssertTrue(NumberCardSource.lapsHave(gainField, in: act))
    }

    func testNumberOfALap() throws {
        add("track", day: 1, hr: 150, track: true)
        let lap = NumberRef(fieldKey: heartRate, typeKey: GC_TYPE_RUNNING, place: .lap(activityId: "track", index: 1))
        let card = try XCTUnwrap(NumberCardSource.input(lap, organizer: organizer, health: nil))
        XCTAssertEqual(card.value.value, 160)
        XCTAssertEqual(card.place, "Lap 2")
        XCTAssertEqual(card.related.map(\.value.value), [150], "the whole activity")
        XCTAssertEqual(card.related.first?.ref, ref(heartRate, "track"))
        XCTAssertNil(NumberCardSource.input(lap.at(.lap(activityId: "track", index: 7)), organizer: organizer, health: nil))
    }

    // MARK: - Store

    private func settle() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            GCAppGlobal.worker().async {
                Task { @MainActor in continuation.resume() }
            }
        }
    }

    func testTheNumberShowsAtOnceThenItsHistory() async {
        add("a", day: 1)
        add("b", day: 2)
        let store = NumberCardStore(organizer: organizer, health: nil)
        store.open(ref(heartRate, "b"))
        XCTAssertEqual(store.model?.value.text, "150 bpm")
        XCTAssertEqual(store.model?.isLoadingHistory, true)
        await settle()
        XCTAssertEqual(store.model?.history?.points.count, 2)
        XCTAssertEqual(store.model?.ways, [.overTime])
        store.rebuild()
        XCTAssertNotNil(store.model?.history, "the same number keeps its history while it is read again")
    }

    func testTheCardFollowsTheActivity() async {
        add("a", day: 1, hr: 140)
        add("none", day: 2, hr: nil)
        let store = NumberCardStore(organizer: organizer, health: nil)
        store.move(to: .activity(id: "a"))
        XCTAssertNil(store.model, "nothing open, nothing to follow")
        add("b", day: 3)
        store.open(ref(heartRate, "b"))
        store.move(to: .activity(id: "a"))
        XCTAssertEqual(store.model?.value.text, "140 bpm")
        store.move(to: .activity(id: "none"))
        XCTAssertNil(store.model, "no heart rate there")
        await settle()
        XCTAssertNil(store.model, "a history that comes late doesn't open it again")
    }

    // MARK: - Over time

    func testTheStatsOfAFieldFromAnywhere() async throws {
        for day in 0..<5 { add("run\(day)", day: day, hr: 140 + Double(day)) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "test_number_card"))
        defaults.removePersistentDomain(forName: "test_number_card")
        StatsControls.store(period: .month, in: defaults)
        let field = try XCTUnwrap(ref(heartRate, "run1").field)
        let store = OneFieldStore(field: field, organizer: organizer, defaults: defaults)
        XCTAssertEqual(store.config.controls.typeKey, GC_TYPE_RUNNING)
        XCTAssertEqual(store.config.controls.period, .month)
        store.start()
        await settle()
        XCTAssertNotNil(store.config.xFieldKey, "the other field of the scatter, as from the Fields view")
        await settle()
        let model = try XCTUnwrap(store.model)
        XCTAssertFalse(model.xChoices.isEmpty)
        XCTAssertFalse(model.periods.isEmpty)
    }

    func testTheStatsOfTheWeight() async throws {
        for day in 0..<5 { add("run\(day)", day: day) }
        GCHealthOrganizer.ensureDbStructure(db)
        let health = try XCTUnwrap(GCHealthOrganizer(testModeWithDb: db, andThread: nil))
        health.measures = [weight(72, day: 4), weight(71, day: 2), weight(70, day: 1)]
        organizer.health = health
        let store = OneFieldStore(field: try XCTUnwrap(GCHealthMeasure.weight()), organizer: organizer)
        store.start()
        await settle()
        await settle()
        XCTAssertNotNil(store.model?.second, "the weight over time")
    }

    // MARK: - Layout

    func testBesideOnlyWithRoomForThePhoneScreen() {
        XCTAssertFalse(NumberCardLayout.isBeside(width: 440), "the widest iPhone in portrait")
        XCTAssertFalse(NumberCardLayout.isBeside(width: 514), "the activity of an 11-inch iPad in portrait")
        XCTAssertTrue(NumberCardLayout.isBeside(width: 800))
    }
}
