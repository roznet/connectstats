//  MIT License
//
//  Created on 28/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import XCTest
@testable import ConnectStats
import BestEfforts
import FitFileParser
import RZUtils

/// Best effort curves (#186). The calculation itself is tested in FitFileParser: here, what the app gives it and what it
/// makes of the result.
class GCTestBestEfforts: XCTestCase {

    func fitData(_ name: String) throws -> Data {
        let path = try XCTUnwrap(RZFileOrganizer.bundleFilePathIfExists(name, for: type(of: self)))
        return try Data(contentsOf: URL(fileURLWithPath: path))
    }

    func activity(_ name: String, id: String = "besteffort") throws -> GCActivity {
        try XCTUnwrap(GCActivity(withId: id, fitFile: FitFile(data: fitData(name)), startTime: nil))
    }

    func field(_ flag: gcFieldFlag, _ activity: GCActivity) throws -> GCField {
        try XCTUnwrap(GCField(for: flag, andActivityType: activity.activityType))
    }

    func points(_ serie: GCStatsDataSerieWithUnit?) -> [(x: Double, y: Double)] {
        guard let serie else { return [] }
        return (0 ..< serie.count()).map { (serie.dataPoint(at: $0).x_data, serie.dataPoint(at: $0).y_data) }
    }

    func value(_ serie: GCStatsDataSerieWithUnit?, at x: Double) -> Double? {
        points(serie).first { abs($0.x - x) < 1e-6 }?.y
    }

    /// The figures of the issue, from a script that shares nothing with this code. The app read 237, 224, 164, 124 and
    /// 310, 243, 149, 114 W.
    func testPowerOfTheSampleRidesIsExact() throws {
        let expected: [String: [Double: Double]] = [
            "activity_1382772474.fit": [30: 274, 60: 243, 300: 168, 1200: 132],
            "activity_4018408912.fit": [30: 352, 60: 260, 300: 162, 1200: 125],
        ]
        for (name, values) in expected {
            let ride = try activity(name)
            let curves = try XCTUnwrap(ride.bestEfforts(fitFile: FitFile(data: fitData(name))))
            let power = try XCTUnwrap(field(.power, ride).correspondingBestRolling())
            let serie = ride.bestEffortSeries(from: curves)[power]
            for (seconds, watts) in values {
                XCTAssertEqual(try XCTUnwrap(value(serie, at: seconds)), watts, accuracy: 0.5, "\(name) \(seconds) s")
            }
        }
    }

    /// Without the file, the track points give nearly the same: a pause between two records isn't in them
    func testTrackpointsAreCloseToTheFile() throws {
        for name in ["activity_1382772474.fit", "activity_4018408912.fit", "track_cs_834323.fit", "track_cs_857090.fit"] {
            let activity = try activity(name)
            let file = activity.bestEffortSeries(from: try XCTUnwrap(activity.bestEfforts(fitFile: FitFile(data: fitData(name)))))
            let track = activity.bestEffortSeries(from: activity.bestEffortsFromTrackpoints())
            XCTAssertEqual(Set(file.keys), Set(track.keys), name)
            for (field, serie) in file {
                let other = points(track[field])
                XCTAssertGreaterThan(other.count, 5)
                for (a, b) in zip(points(serie), other) {
                    XCTAssertEqual(a.x, b.x, accuracy: 1e-9)
                    XCTAssertEqual(a.y, b.y, accuracy: a.y * 0.02, "\(name) \(field.key) at \(a.x)")
                }
            }
        }
    }

    /// Stryd: a developer field in the file
    func testPowerOfAFootPod() throws {
        let run = try activity("track_cs_834323.fit")
        let curves = try XCTUnwrap(run.bestEfforts(fitFile: FitFile(data: fitData("track_cs_834323.fit"))))
        let best = try XCTUnwrap(curves[.power]?.points.first)
        XCTAssertEqual(best.size, 5)
        XCTAssertLessThanOrEqual(best.value, 349, "the highest record of the file")
        XCTAssertGreaterThan(best.value, 250)
    }

    /// GCDerivedOrganizer compares curves index by index
    func testEveryCurveIsTheBeginningOfTheSameList() throws {
        let sizes = GCActivity.bestEffortSizes
        XCTAssertEqual(sizes.power, sizes.power.sorted())
        XCTAssertEqual(sizes.pace, sizes.pace.sorted())
        for name in ["activity_1382772474.fit", "track_cs_834323.fit", "track_cs_728599.fit"] {
            for (field, serie) in try activity(name).bestEffortSeries() {
                let all = [0] + (field.correspondingUnderlying().fieldFlag == .weightedMeanSpeed ? sizes.pace : sizes.power)
                XCTAssertEqual(points(serie).map(\.x), Array(all.prefix(Int(serie.count()))), "\(name) \(field.key)")
            }
        }
    }

    func testSizesHaveTheStandardGridAndTheServersPoints() throws {
        let sizes = GCActivity.bestEffortSizes
        for (list, unit, server) in [(sizes.power, GCUnit.second(), BestEfforts.Sizes.standard.power),
                                     (sizes.pace, GCUnit.meter(), BestEfforts.Sizes.standard.pace)] {
            let standard = points(GCActivity.standardSerieSample(forXUnit: unit)).map(\.x).filter { $0 > 0 }
            for x in standard + server {
                XCTAssertTrue(list.contains { abs($0 - x) < 1e-7 }, "\(x)")
            }
        }
        XCTAssertLessThan(sizes.power.count, 200)
        XCTAssertLessThan(sizes.pace.count, 200)

        // 5, 15 and 45 s used to be dropped
        let ride = try activity("activity_1382772474.fit")
        let standard = points(ride.standardizedBestRollingTrack(try field(.power, ride), thread: nil)).map(\.x)
        XCTAssertEqual(Array(standard.prefix(8)), [0, 5, 10, 15, 30, 45, 60, 120])
    }

    func testNoSpeedCurveForCycling() throws {
        let ride = try activity("activity_1382772474.fit")
        XCTAssertEqual(ride.activityType, GC_TYPE_CYCLING)
        let speed = try field(.weightedMeanSpeed, ride)
        XCTAssertFalse(ride.canHaveBestEfforts(for: speed))
        XCTAssertNil(ride.calculatedSerie(for: speed.correspondingBestRolling()!, thread: nil))
        XCTAssertNotNil(ride.calculatedSerie(for: try field(.power, ride).correspondingBestRolling()!, thread: nil))

        let run = try activity("track_cs_834323.fit")
        let pace = try field(.weightedMeanSpeed, run)
        XCTAssertTrue(run.canHaveBestEfforts(for: pace))
        let serie = run.calculatedSerie(for: pace.correspondingBestRolling()!, thread: nil)
        XCTAssertEqual(serie?.unit, run.speedDisplayUnit)
        XCTAssertNotNil(value(serie, at: 1609.344))
    }

    // MARK: - Keeping the curves up to date

    /// Its own list of activities instead of the app's
    class Organizer: GCDerivedOrganizer {
        var activities: [GCActivity] = []
        override func activitiesToKeepUpToDate() -> [GCActivity] { activities }
        override var processesAutomatically: Bool { true }
    }

    func organizer(_ name: String, worker: DispatchQueue, activities: [GCActivity], empty: Bool = true) throws -> Organizer {
        if empty { RZFileOrganizer.removeEditableFile("\(name).db") }
        let db = FMDatabase(path: RZFileOrganizer.writeableFilePath("\(name).db"))
        XCTAssertTrue(db.open())
        GCDerivedOrganizer.ensureDbStructure(db)
        let rv = try XCTUnwrap(Organizer(testModeWithDb: db, thread: worker, andFilePrefix: name))
        rv.activities = activities
        return rv
    }

    func processed(_ organizer: GCDerivedOrganizer) -> Set<String> {
        var rv: Set<String> = []
        if let res = organizer.deriveddb().executeQuery("SELECT activityId FROM gc_derived_activity_processed WHERE version = 4", withArgumentsIn: []) {
            while res.next() { rv.insert(res.string(forColumn: "activityId") ?? "") }
        }
        return rv
    }

    /// More activities than one batch, one without any curve, one too old, one that can't be recorded as its track is
    /// obsolete: it goes on by itself to the end, stops, and doesn't start again after a relaunch.
    func testCatchUpGoesOnUntilAllAreDone() throws {
        let worker = DispatchQueue(label: "besteffort.test")
        let now = Date()
        var activities: [GCActivity] = []
        func add(_ id: String, _ file: String, daysAgo: Double, obsolete: Bool = false) throws {
            let activity = try activity(file, id: id)
            activity.date = now.addingTimeInterval(-daysAgo * 86_400)
            let db = FMDatabase(path: nil)
            db.open()
            if !obsolete { activity.fullSave(toDb: db) }
            activity.trackdb = db
            activities.append(activity)
        }
        try add("obsolete", "activity_1382772474.fit", daysAgo: 1, obsolete: true)
        try add("nocurve", "activity_217470507.fit", daysAgo: 2)
        activities[1].changeActivityType(GCActivityType.running())
        for n in 0 ..< 17 { try add("run\(n)", "track_cs_728599.fit", daysAgo: Double(3 + n)) }
        try add("old", "track_cs_728599.fit", daysAgo: 500)

        let first = try organizer("test_besteffort_catchup", worker: worker, activities: activities)
        worker.async { first.processSome() }
        let expected = Set((0 ..< 17).map { "run\($0)" } + ["nocurve"])
        let done = expectation(for: NSPredicate { _, _ in worker.sync { self.processed(first) } == expected }, evaluatedWith: nil)
        wait(for: [done], timeout: 60)
        XCTAssertTrue(first.activities.contains { $0.activityId == "obsolete" })

        // Nothing is left to do: a second pass ends without calculating anything
        var ends = 0
        let observer = EndObserver { ends += 1 }
        first.attach(observer)
        worker.sync { first.processSome() }
        for _ in 0 ..< 5 { worker.sync {} }
        XCTAssertEqual(ends, 1, "one answer for the caller, and no loop")
        first.detach(observer)

        let again = try organizer("test_besteffort_catchup", worker: worker, activities: activities, empty: false)
        for _ in 0 ..< 3 { worker.sync {} }
        let run = try activity("track_cs_728599.fit") // those of the list have released their track
        let hr = try field(.weightedMeanHeartRate, run)
        let all = again.derivedDataSerie(.bestRolling, field: hr, period: .all, for: nil)
        XCTAssertGreaterThan(points(all?.serieWithUnit).count, 20)
        XCTAssertEqual(points(all?.serieWithUnit).map(\.x), points(run.calculatedSerie(for: hr.correspondingBestRolling()!, thread: nil)).map(\.x),
                       "saved and loaded without resampling")
    }

    func testOnlyTheLast12MonthsByThemselves() throws {
        let calendar = GCAppGlobal.calculationCalendar()
        let start = try XCTUnwrap(GCDerivedOrganizer.automaticProcessingStart(from: Date(timeIntervalSince1970: 1_798_459_200))) // 28 Dec 2026
        let parts = calendar.dateComponents([.year, .month, .day, .hour], from: start)
        XCTAssertEqual([parts.year, parts.month, parts.day, parts.hour], [2025, 12, 1, 0], "whole months")
    }
}

class EndObserver: NSObject, RZChildObject {
    let onEnd: () -> Void
    init(onEnd: @escaping () -> Void) { self.onEnd = onEnd }
    func notifyCallBack(_ theParent: Any!, info theInfo: RZDependencyInfo!) {
        if theInfo.stringInfo == kNOTIFY_DERIVED_END { onEnd() }
    }
}
