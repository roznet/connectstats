//  MIT License
//
//  Created on 10/12/2026 for ConnectStatsXCTests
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

/// The showcase fixture of the UI tests (issue #152, `designs/ui-testing.md`).
///
/// - `FIXTURE_RECORD=1` regenerates `ConnectStatsUITests/fixtures/showcase/` (skipped otherwise).
/// - The committed fixture must pass the leak guard, install, and load in the app's model.
class GCTestShowcaseFixture: XCTestCase {

    static var repo: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }
    static var fixture: URL {
        repo.appendingPathComponent("ConnectStatsUITests/fixtures/showcase", isDirectory: true)
    }

    /// Skips a test that reads files of the repo when it isn't there: Xcode Cloud runs the
    /// tests on a machine with only the built products. Checks for this very source file, not a
    /// folder (the golden tests create theirs), so in a checkout a missing fixture still fails.
    static func skipWithoutSourceTree() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: #filePath),
                          "No source tree on this machine (Xcode Cloud): the files of this test are only in the repo")
    }

    // MARK: - Record

    func testRecordShowcaseFixture() throws {
        guard ProcessInfo.processInfo.environment["FIXTURE_RECORD"] == "1" else {
            throw XCTSkip("Set FIXTURE_RECORD=1 to regenerate \(GCTestShowcaseFixture.fixture.path)")
        }
        let generator = try ShowcaseFixtureGenerator(output: GCTestShowcaseFixture.fixture)
        try generator.generate()
        let problems = FixtureLeakGuard(repo: GCTestShowcaseFixture.repo).problems(in: GCTestShowcaseFixture.fixture)
        if !problems.isEmpty {
            // Never leave a fixture that fails the guard where it could be committed.
            try? FileManager.default.removeItem(at: GCTestShowcaseFixture.fixture)
        }
        XCTAssertEqual(problems, [])
        print("Showcase fixture: \(generator.count) activities, \(generator.tracks) tracks in \(GCTestShowcaseFixture.fixture.path)")
    }

    // MARK: - Leak guard

    func testShowcaseFixtureIsInvented() throws {
        try GCTestShowcaseFixture.skipWithoutSourceTree()
        let guardian = FixtureLeakGuard(repo: GCTestShowcaseFixture.repo)
        XCTAssertGreaterThan(guardian.realLocations.count, 10, "the guard must have real data to compare with")
        XCTAssertFalse(guardian.realStrings.isEmpty)
        XCTAssertEqual(guardian.problems(in: GCTestShowcaseFixture.fixture), [])
    }

    func testLeakGuardCatchesARealLocation() throws {
        try GCTestShowcaseFixture.skipWithoutSourceTree()
        let guardian = FixtureLeakGuard(repo: GCTestShowcaseFixture.repo)
        let real = try XCTUnwrap(guardian.realLocations.first)
        XCTAssertTrue(guardian.isNearReal(CLLocationCoordinate2D(latitude: real.latitude + 0.1, longitude: real.longitude)))
        XCTAssertFalse(guardian.isNearReal(CLLocationCoordinate2D(latitude: -45, longitude: 170)))
    }

    // MARK: - Install and load

    func testShowcaseFixtureInstallsAndLoads() throws {
        try GCTestShowcaseFixture.skipWithoutSourceTree()
        let folder = URL(fileURLWithPath: RZFileOrganizer.writeableFilePath("showcase_fixture_test"))
        let now = Date()
        let days = try UITestFixture.install(from: GCTestShowcaseFixture.fixture, into: folder, now: now, calendar: Calendar.current)
        XCTAssertGreaterThanOrEqual(days, 0)

        let db = FMDatabase(path: folder.appendingPathComponent("activities.db").path)
        XCTAssertTrue(db.open())
        defer { db.close() }
        let organizer = GCActivitiesOrganizer(testModeWithDb: db)
        let activities: [GCActivity] = organizer.activities
        XCTAssertGreaterThan(activities.count, 300)

        let newest = try XCTUnwrap(activities.first)
        XCTAssertTrue(Calendar.current.isDate(newest.date, inSameDayAs: now)
                      || Calendar.current.isDate(newest.date, inSameDayAs: now.addingTimeInterval(-86_400)),
                      "the newest activity is moved to today (or yesterday before its time of day)")
        XCTAssertLessThanOrEqual(newest.date, now)

        let types = Set(activities.map { $0.activityTypeDetail.primary().key })
        for type in [GC_TYPE_RUNNING, GC_TYPE_CYCLING, GC_TYPE_SWIMMING, GC_TYPE_HIKING, GCActivityType(forKey: GCActivity.strengthTypeKey).primary().key] {
            XCTAssertTrue(types.contains(type), "missing \(type) in \(types)")
        }
        XCTAssertTrue(activities.contains { $0.activityTypeDetail.isSki() }, "missing ski days in \(types)")

        let withTrack = activities.filter { FileManager.default.fileExists(atPath: folder.appendingPathComponent("track_\($0.activityId).db").path) }
        XCTAssertGreaterThan(withTrack.count, 15)
        let run = try XCTUnwrap(withTrack.first { $0.activityTypeDetail.primary().key == GC_TYPE_RUNNING })
        run.trackdb = FMDatabase(path: folder.appendingPathComponent("track_\(run.activityId).db").path)
        run.trackdb.open()
        XCTAssertTrue(run.trackpointsReadyOrLoad())
        let points = try XCTUnwrap(run.trackpoints)
        XCTAssertGreaterThan(points.count, 500)
        XCTAssertTrue(points[0].validCoordinate)
        XCTAssertTrue(Calendar.current.isDate(points[0].time, inSameDayAs: run.date), "track dates moved too")
        XCTAssertGreaterThan(run.laps()?.count ?? 0, 3)

        let strength = try XCTUnwrap(withTrack.first { $0.activityTypeDetail.key == GCActivity.strengthTypeKey })
        strength.trackdb = FMDatabase(path: folder.appendingPathComponent("track_\(strength.activityId).db").path)
        strength.trackdb.open()
        XCTAssertTrue(strength.trackpointsReadyOrLoad())
        let session = try XCTUnwrap(StrengthSession(activity: strength))
        XCTAssertEqual(session.sets.count, 15)
        XCTAssertEqual(session.done.count, 14, "one is skipped")
        XCTAssertTrue(session.done.allSatisfy { $0.maxHeartRate != nil }, "set dates moved with the track")

        let settings = try XCTUnwrap(NSDictionary(contentsOf: folder.appendingPathComponent("settings.plist")))
        XCTAssertEqual(settings[CONFIG_LEGACY_UI] as? Int, 0)
        XCTAssertEqual(settings[CONFIG_LAST_USED_VERSION] as? Int, 1)
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - Date shift

    func testDaysToShiftMovesTheNewestActivityToToday() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Sydney")!
        func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int) -> Date {
            calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
        }
        let newest = date(2026, 12, 6, 8)
        XCTAssertEqual(UITestFixture.daysToShift(newest: newest, now: date(2026, 12, 6, 10), calendar: calendar), 0)
        XCTAssertEqual(UITestFixture.daysToShift(newest: newest, now: date(2026, 12, 9, 10), calendar: calendar), 3)
        XCTAssertEqual(UITestFixture.daysToShift(newest: newest, now: date(2026, 12, 9, 7), calendar: calendar), 2,
                       "never in the future: before 8:00 it goes to yesterday")
        XCTAssertEqual(UITestFixture.daysToShift(newest: newest, now: date(2027, 3, 1, 12), calendar: calendar), 85)
    }
}

/// Fails a fixture that carries anything from the owner's real data (issue #152): a
/// coordinate within `radius` of a place found in the real sample databases committed in
/// the repo, or a username, device name, activity name or place name from them.
struct FixtureLeakGuard {
    static let radius: CLLocationDistance = 50_000
    static let sampleFolders = ["ConnectStatsTests/samples", "connectstatstestapp/samples"]

    let realLocations: [CLLocationCoordinate2D]
    let realStrings: Set<String>

    init(repo: URL) {
        var cells: [String: CLLocationCoordinate2D] = [:]
        var strings: Set<String> = []
        func add(_ lat: Double, _ lon: Double) {
            guard lat != 0 || lon != 0, abs(lat) <= 90, abs(lon) <= 180 else { return }
            cells[String(format: "%.2f,%.2f", lat, lon)] = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        for db in FixtureLeakGuard.databases(under: FixtureLeakGuard.sampleFolders.map { repo.appendingPathComponent($0) }) {
            FixtureLeakGuard.rows(db, "SELECT BeginLatitude, BeginLongitude, activityName, Location FROM gc_activities") { res in
                add(res.double(forColumnIndex: 0), res.double(forColumnIndex: 1))
                for i in Int32(2)...3 { if let s = res.string(forColumnIndex: i) { strings.insert(s) } }
            }
            FixtureLeakGuard.rows(db, "SELECT display FROM gc_activities_meta WHERE field IN ('username','device')") { res in
                if let s = res.string(forColumnIndex: 0) { strings.insert(s) }
            }
            FixtureLeakGuard.rows(db, "SELECT LatitudeDegrees, LongitudeDegrees FROM gc_track WHERE rowid % 50 = 1") { res in
                add(res.double(forColumnIndex: 0), res.double(forColumnIndex: 1))
            }
        }
        realLocations = Array(cells.values)
        realStrings = Set(strings.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { $0.count >= 4 })
    }

    static func databases(under folders: [URL]) -> [URL] {
        folders.flatMap { folder -> [URL] in
            let items = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
            return items.filter { $0.pathExtension == "db" }
        }.sorted { $0.path < $1.path }
    }

    static func rows(_ url: URL, _ sql: String, _ each: (FMResultSet) -> Void) {
        let db = FMDatabase(path: url.path)
        guard db.open() else { return }
        defer { db.close() }
        guard let res = db.executeQuery(sql, withArgumentsIn: []) else { return } // table absent
        while res.next() { each(res) }
        res.close()
    }

    func isNearReal(_ coordinate: CLLocationCoordinate2D) -> Bool {
        let here = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return realLocations.contains {
            abs($0.latitude - coordinate.latitude) < 1 &&
            here.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) < FixtureLeakGuard.radius
        }
    }

    /// Everything wrong with the fixture in `folder`; empty when it is clean.
    func problems(in folder: URL) -> [String] {
        var problems: [String] = []
        let activities = folder.appendingPathComponent("activities.db")
        guard FileManager.default.fileExists(atPath: activities.path) else { return ["missing \(activities.path)"] }
        var strings: Set<String> = []
        var coordinates: [(String, CLLocationCoordinate2D)] = []
        FixtureLeakGuard.rows(activities, "SELECT activityId, BeginLatitude, BeginLongitude, activityName, Location FROM gc_activities") { res in
            let id = res.string(forColumnIndex: 0) ?? "?"
            coordinates.append((id, CLLocationCoordinate2D(latitude: res.double(forColumnIndex: 1), longitude: res.double(forColumnIndex: 2))))
            for i in Int32(3)...4 { if let s = res.string(forColumnIndex: i) { strings.insert(s) } }
        }
        FixtureLeakGuard.rows(activities, "SELECT display FROM gc_activities_meta") { res in
            if let s = res.string(forColumnIndex: 0) { strings.insert(s) }
        }
        for track in FixtureLeakGuard.databases(under: [folder]) where track.lastPathComponent.hasPrefix("track_") {
            FixtureLeakGuard.rows(track, "SELECT LatitudeDegrees, LongitudeDegrees FROM gc_track WHERE rowid % 20 = 1") { res in
                coordinates.append((track.lastPathComponent, CLLocationCoordinate2D(latitude: res.double(forColumnIndex: 0), longitude: res.double(forColumnIndex: 1))))
            }
        }
        var nearReal: Set<String> = []
        for (source, coordinate) in coordinates where coordinate.latitude != 0 || coordinate.longitude != 0 {
            if isNearReal(coordinate) { nearReal.insert(source) }
        }
        problems += nearReal.sorted().map { "\($0): within \(Int(FixtureLeakGuard.radius / 1000)) km of a real location" }
        for s in strings.sorted() {
            let text = s.lowercased()
            if realStrings.contains(text) {
                problems.append("\"\(s)\" appears in the real sample data")
            }
        }
        if let settings = NSDictionary(contentsOf: folder.appendingPathComponent("settings.plist")),
           let profiles = settings[CONFIG_PROFILES] as? [[String: Any]] {
            for profile in profiles {
                if let login = profile[PROFILE_LOGIN_NAME] as? String, !login.isEmpty {
                    problems.append("settings.plist has a login name")
                }
            }
        }
        return problems
    }
}
