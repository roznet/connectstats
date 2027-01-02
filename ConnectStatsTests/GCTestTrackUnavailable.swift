//  MIT License
//
//  Created on 29/12/2026 for ConnectStats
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

/// The server has no track file for an activity (issue #176): the empty answer is remembered, not
/// asked again at each opening, and a file that comes later still loads. And an activity whose source
/// can't send a track waits for none (issue #234). Activities are invented.
@MainActor
class GCTestTrackUnavailable: XCTestCase {

    /// The web connection a request answers to.
    final class FakeWeb: NSObject, GCWebRequestDelegate {
        var statusCode = 200
        var done: (() -> Void)?

        func processDone(_ req: Any?) { done?() }
        func processNewStage() {}
        func loginSuccess(_ service: gcWebService) {}
        func requireLogin(_ service: gcWebService) {}
        func lastStatusCode() -> Int { statusCode }
    }

    /// Can download, without a real request.
    final class DownloadableActivity: GCActivity {
        override func trackCanBeDownloaded() -> Bool { true }
    }

    private static let switches: [(String, Bool)] = [
        (CONFIG_CONNECTSTATS_ENABLE, false), (CONFIG_GARMIN_ENABLE, false), (CONFIG_STRAVA_ENABLE, false),
        (CONFIG_GARMIN_KILL_SWITCH, true),
    ]
    private static let services: [gcService] = [.connectStats, .garmin, .strava]
    private var savedSwitches: [String: Bool] = [:]
    private var savedSuccess: [Bool] = []

    private var profile: GCAppProfiles { GCAppGlobal.profile() }

    var db: FMDatabase!
    let activityId = "__connectstats__176176"

    override func setUp() async throws {
        try await super.setUp()
        RZFileOrganizer.removeEditableFile("test_track_unavailable.db")
        RZFileOrganizer.removeEditableFile("track_\(activityId).db")
        db = FMDatabase(path: RZFileOrganizer.writeableFilePath("test_track_unavailable.db"))
        db.open()
        GCActivitiesOrganizer.ensureDbStructure(db)
        for (key, value) in Self.switches {
            savedSwitches[key] = profile.configGetBool(key, defaultValue: value)
        }
        savedSuccess = Self.services.map { profile.serviceSuccess($0) }
        // Every service off and signed out, but for the one the activities come from
        for (key, value) in Self.switches { profile.configSet(key, boolVal: value) }
        for service in Self.services { profile.serviceSuccess(service, set: false) }
        profile.configSet(CONFIG_CONNECTSTATS_ENABLE, boolVal: true)
    }

    override func tearDown() async throws {
        for (key, value) in savedSwitches { profile.configSet(key, boolVal: value) }
        for (service, success) in zip(Self.services, savedSuccess) { profile.serviceSuccess(service, set: success) }
        db.close()
        db = nil
        RZFileOrganizer.removeEditableFile("track_\(activityId).db")
        try await super.tearDown()
    }

    /// No `settings`, so no worker: changes are saved on the calling thread.
    func activity(_ act: GCActivity = GCActivity(), age: TimeInterval = 30 * 86_400) -> GCActivity {
        act.activityId = activityId
        act.activityName = "Invented"
        act.location = ""
        act.date = Date().addingTimeInterval(-age)
        act.changeActivityType(GCActivityType.running())
        act.downloadMethod = .methodConnectStats
        // With no summary value saved, loading it back sends a read of the database to the app's worker (loadSummaryData)
        // while this thread still uses it: SQLite then stops the app.
        let distance = GCField(for: .sumDistance, andActivityType: act.activityType)!
        act.updateSummaryData([
            distance: GCActivitySummaryValue(for: distance, value: GCNumberWithUnit(unit: .meter(), andValue: 5_000)),
        ])
        act.save(toDb: db)
        return act
    }

    /// As the next launch reads it.
    func saved() throws -> GCActivity {
        try XCTUnwrap(GCActivitiesOrganizer(testModeWithDb: db).activity(forId: activityId))
    }

    func request(_ act: GCActivity) -> GCConnectStatsRequestFitFile {
        GCConnectStatsRequestFitFile(activity: act)
    }

    /// Runs the text version of `process`, the one an empty answer of the server comes through.
    func answer(_ text: String, status: Int, to act: GCActivity) async {
        let web = FakeWeb()
        web.statusCode = status
        let req = request(act)
        let done = expectation(description: "request done")
        web.done = { done.fulfill() }
        req.process(text, encoding: String.Encoding.utf8.rawValue, andDelegate: web)
        await fulfillment(of: [done], timeout: 10)
        withExtendedLifetime(web) {} // the request holds it weakly
    }

    // MARK: - What is recorded

    func testEmptyDataIsRememberedAndNotAskedAgain() throws {
        let act = activity()
        XCTAssertTrue(act.trackPointsShouldDownload())
        request(act).processParseData(Data(), filePath: "none.fit")
        XCTAssertNotNil(act.trackEmptyDate)
        XCTAssertTrue(act.trackDownloadOnHold())
        XCTAssertFalse(act.trackPointsShouldDownload())
        XCTAssertTrue(act.trackPointsRequireDownload(), "the track still isn't there: nothing is calculated from it")
        XCTAssertFalse(act.trackpointsReadyOrLoad())
        XCTAssertFalse(act.pendingUpdate, "opening it queues no request")
        XCTAssertTrue(try saved().trackDownloadOnHold(), "also after a new launch")
    }

    func testEmptyTextAnswerIsRemembered() async {
        let act = activity()
        await answer("", status: 200, to: act)
        XCTAssertTrue(act.trackDownloadOnHold())
    }

    func testErrorsAreNotAMissingTrack() async {
        let act = activity()
        await answer("", status: 500, to: act)
        await answer("", status: 401, to: act)
        await answer("a page", status: 200, to: act)
        XCTAssertNil(act.trackEmptyDate)

        let web = FakeWeb()
        web.statusCode = 503
        let req = request(act)
        req.delegate = web
        withExtendedLifetime(web) {
            req.processParseData(Data(), filePath: "none.fit")
        }
        XCTAssertNil(act.trackEmptyDate)
        XCTAssertTrue(act.trackPointsShouldDownload())
    }

    func testFileThatComesLaterLoads() throws {
        let act = activity()
        request(act).processParseData(Data(), filePath: "none.fit")
        XCTAssertTrue(act.trackDownloadOnHold())
        let path: String = RZFileOrganizer.bundleFilePath("track_cs_834323.fit", for: type(of: self))
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        request(act).processParseData(data, filePath: path)
        XCTAssertNil(act.trackEmptyDate)
        XCTAssertFalse(act.trackPointsRequireDownload())
        XCTAssertNil(try saved().trackEmptyDate)
    }

    func testRefreshAsksAgain() throws {
        let act = activity()
        act.markTrackEmpty(at: Date())
        act.clearTrackdb() // what pull to refresh does
        XCTAssertFalse(act.trackDownloadOnHold())
        XCTAssertTrue(act.trackPointsShouldDownload())
        XCTAssertNil(try saved().trackEmptyDate)
    }

    // MARK: - When it is asked again

    func testOlderActivityWaitsADay() {
        let act = activity()
        act.markTrackEmpty(at: Date().addingTimeInterval(-23 * 3_600))
        XCTAssertTrue(act.trackDownloadOnHold())
        act.markTrackEmpty(at: Date().addingTimeInterval(-25 * 3_600))
        XCTAssertFalse(act.trackDownloadOnHold())
    }

    func testRecentActivityWaitsAFewMinutes() {
        let act = activity(age: 2 * 3_600)
        act.markTrackEmpty(at: Date().addingTimeInterval(-60))
        XCTAssertTrue(act.trackDownloadOnHold())
        act.markTrackEmpty(at: Date().addingTimeInterval(-6 * 60))
        XCTAssertFalse(act.trackDownloadOnHold())
    }

    /// Opening the activity is what asks again: there is no timer.
    func testOpeningAfterTheWaitAsksAgain() {
        let act = activity(DownloadableActivity())
        act.downloadMethod = .methodSportTracks // the same path, without a real request
        act.markTrackEmpty(at: Date().addingTimeInterval(-3_600))
        XCTAssertFalse(act.trackpointsReadyOrLoad())
        XCTAssertFalse(act.pendingUpdate)
        act.markTrackEmpty(at: Date().addingTimeInterval(-25 * 3_600))
        XCTAssertFalse(act.trackpointsReadyOrLoad())
        XCTAssertTrue(act.pendingUpdate)
    }

    func testClockSetBackAsksAgain() {
        let act = activity()
        act.markTrackEmpty(at: Date().addingTimeInterval(3_600))
        XCTAssertFalse(act.trackDownloadOnHold())
    }

    // MARK: - Database

    func testSavingTheActivityKeepsTheDate() throws {
        let act = activity()
        let asked = Date().addingTimeInterval(-600)
        act.markTrackEmpty(at: asked)
        act.save(toDb: db)
        let date = try XCTUnwrap(try saved().trackEmptyDate)
        XCTAssertEqual(date.timeIntervalSince(asked), 0, accuracy: 0.01)
    }

    func testDatabaseOfAnEarlierVersionGetsTheColumn() throws {
        _ = activity()
        XCTAssertTrue(db.executeUpdate("ALTER TABLE gc_activities DROP COLUMN trackEmptyDate", withArgumentsIn: []))
        XCTAssertTrue(db.executeUpdate("DELETE FROM gc_version WHERE version > 14", withArgumentsIn: []))
        GCActivitiesOrganizer.ensureDbStructure(db)
        XCTAssertTrue(db.columnExists("trackEmptyDate", inTableWithName: "gc_activities"))
        let act = try saved()
        XCTAssertEqual(act.activityName, "Invented")
        XCTAssertNil(act.trackEmptyDate)
    }

    // MARK: - Sources without a track to download (#234)

    func testSourcesThatNeverSendATrack() {
        let act = activity()
        for method in [gcDownloadMethod.methodFitFile, .methodTennis, .methodWithings, .methodSportTracks] {
            act.downloadMethod = method
            XCTAssertFalse(act.trackCanBeDownloaded(), "\(method.rawValue)")
            XCTAssertFalse(act.trackPointsShouldDownload(), "\(method.rawValue)")
            XCTAssertFalse(act.trackpointsReadyOrLoad(), "\(method.rawValue)")
            XCTAssertFalse(act.pendingUpdate, "\(method.rawValue)")
        }
    }

    func testHealthKitSendsOnlyDays() {
        let act = activity()
        act.downloadMethod = .methodHealthKit
        XCTAssertFalse(act.trackCanBeDownloaded(), "a workout is saved with its track")
        act.changeActivityType(GCActivityType.day())
#if targetEnvironment(simulator)
        XCTAssertFalse(act.trackCanBeDownloaded(), "nothing is asked on the simulator")
#else
        XCTAssertTrue(act.trackCanBeDownloaded())
#endif
    }

    func testConnectStatsSendsWhenOnOrSignedIn() {
        let act = activity()
        XCTAssertTrue(act.trackCanBeDownloaded())
        profile.configSet(CONFIG_CONNECTSTATS_ENABLE, boolVal: false)
        XCTAssertFalse(act.trackCanBeDownloaded())
        profile.serviceSuccess(.connectStats, set: true)
        XCTAssertTrue(act.trackCanBeDownloaded(), "switched off, still signed in")
    }

    func testStravaSendsWhenOn() {
        let act = activity()
        act.downloadMethod = .methodStrava
        XCTAssertFalse(act.trackCanBeDownloaded())
        profile.serviceSuccess(.strava, set: true)
        XCTAssertFalse(act.trackCanBeDownloaded(), "switched off: nothing is asked, even signed in")
        profile.configSet(CONFIG_STRAVA_ENABLE, boolVal: true)
        XCTAssertTrue(act.trackCanBeDownloaded())
    }

    func testGarminSendsWhenOnAndNotStopped() {
        let act = activity()
        for method in [gcDownloadMethod.methodDefault, .methodDetails, .methodSwim, .methodModern, .method13] {
            act.downloadMethod = method
            profile.configSet(CONFIG_GARMIN_KILL_SWITCH, boolVal: true)
            profile.configSet(CONFIG_GARMIN_ENABLE, boolVal: true)
            XCTAssertFalse(act.trackCanBeDownloaded(), "\(method.rawValue): stopped for everyone")
            profile.configSet(CONFIG_GARMIN_KILL_SWITCH, boolVal: false)
            XCTAssertTrue(act.trackCanBeDownloaded(), "\(method.rawValue)")
            profile.configSet(CONFIG_GARMIN_ENABLE, boolVal: false)
            XCTAssertFalse(act.trackCanBeDownloaded(), "\(method.rawValue): switched off")
            profile.serviceSuccess(.garmin, set: true)
            XCTAssertTrue(act.trackCanBeDownloaded(), "\(method.rawValue): switched off, still signed in")
            profile.serviceSuccess(.garmin, set: false)
        }
    }

    /// Opened while its service was off, it isn't marked as asked: switching the service on is enough.
    func testServiceSwitchedOnLaterIsAsked() {
        let act = activity()
        act.downloadMethod = .methodStrava
        XCTAssertFalse(act.trackpointsReadyOrLoad())
        XCTAssertFalse(act.pendingUpdate)
        XCTAssertFalse(act.trackPointsShouldDownload())
        profile.configSet(CONFIG_STRAVA_ENABLE, boolVal: true)
        XCTAssertTrue(act.trackPointsShouldDownload())
    }

    func testOpenedFitFileIsNotAskedFromGarmin() {
        let act = activity()
        act.downloadMethod = .methodDefault // what opening a file gives
        profile.configSet(CONFIG_GARMIN_KILL_SWITCH, boolVal: false)
        profile.configSet(CONFIG_GARMIN_ENABLE, boolVal: true)
        XCTAssertTrue(act.trackCanBeDownloaded(), "an old Garmin activity")
        for name in ["Morning Run.fit", "1234567890.FIT"] {
            act.activityId = name
            XCTAssertFalse(act.trackCanBeDownloaded(), name)
        }
    }

    // MARK: - Pull to refresh (#222)

    /// Saves an invented track of 50 points in the track file of the activity.
    func saveTrack(_ act: GCActivity) {
        let heartRate = GCField(for: .weightedMeanHeartRate, andActivityType: act.activityType)!
        var points: [GCTrackPoint] = []
        for i in 0..<50 {
            let coordinate = CLLocationCoordinate2D(latitude: 51.5 + Double(i) * 1e-5, longitude: -0.1)
            let value = GCActivitySummaryValue(for: heartRate, value: GCNumberWithUnit(unit: .bpm(), andValue: 130))!
            if let point = GCTrackPoint(coordinate2D: coordinate, at: act.date.addingTimeInterval(Double(i)),
                                        for: [heartRate: value], in: act) {
                points.append(point)
            }
        }
        act.saveTrackpoints(points, andLaps: [])
        XCTAssertEqual(act.trackpoints?.count, 50)
    }

    var trackFileExists: Bool {
        FileManager.default.fileExists(atPath: RZFileOrganizer.writeableFilePath("track_\(activityId).db"))
    }

    func testRefreshKeepsATrackThatCannotComeBack() {
        let act = activity()
        for method in [gcDownloadMethod.methodFitFile, .methodTennis, .methodHealthKit, .methodStrava, .methodDefault] {
            act.downloadMethod = method // Strava and Garmin (default) are off here
            act.weather = GCWeather()
            saveTrack(act)
            act.forceReloadTrackPoints()
            XCTAssertEqual(act.trackpoints?.count, 50, "\(method.rawValue)")
            XCTAssertNotNil(act.weather, "\(method.rawValue)")
            XCTAssertTrue(trackFileExists, "\(method.rawValue)")

            // As another launch reads the file
            let again = GCActivity()
            again.activityId = activityId
            again.changeActivityType(GCActivityType.running())
            again.downloadMethod = method
            XCTAssertTrue(again.trackpointsReadyOrLoad(), "\(method.rawValue)")
            XCTAssertEqual(again.trackpoints?.count, 50, "\(method.rawValue)")
            again.clearTrackdb()
            act.clearTrackdb()
            XCTAssertFalse(trackFileExists)
        }
    }

    func testRefreshStillClearsATrackThatCanBeAskedAgain() {
        let act = activity(DownloadableActivity())
        act.downloadMethod = .methodSportTracks // no real request
        saveTrack(act)
        act.forceReloadTrackPoints()
        XCTAssertFalse(act.trackpointsReadyNoLoad())
        XCTAssertFalse(trackFileExists)
        XCTAssertFalse(act.pendingUpdate, "the next load asks for it")
    }

    /// Refreshed while its service is off, the earlier "no file" answer is forgotten all the same.
    func testRefreshWithServiceOffForgetsTheEmptyAnswer() {
        let act = activity()
        act.markTrackEmpty(at: Date())
        profile.configSet(CONFIG_CONNECTSTATS_ENABLE, boolVal: false)
        act.forceReloadTrackPoints()
        XCTAssertNil(act.trackEmptyDate)
        profile.configSet(CONFIG_CONNECTSTATS_ENABLE, boolVal: true)
        XCTAssertTrue(act.trackPointsShouldDownload())
    }

    // MARK: - Screens

    func testDetailWaitsForNoTrackWhenNoneWillCome() {
        let act = activity()
        func input() -> ActivityDetailInput { ActivityDetailInput(activity: act, autoLapChoices: nil) }
        XCTAssertFalse(input().hasNoTrack, "its service can send it")

        act.downloadMethod = .methodFitFile
        let model = ActivityDetailStore.builder().model(for: input())
        XCTAssertTrue(model.hasNoTrack)
        XCTAssertFalse(model.isLoadingTrack)
        XCTAssertFalse(model.isTrackUnavailable, "that text is about the server")
        XCTAssertNil(model.laps)

        act.trackdb = db
        XCTAssertTrue(input().isLoadingTrack, "on the phone, not read yet")
        XCTAssertFalse(input().hasNoTrack)
    }

    func testDetailSaysUnavailableInsteadOfLoading() {
        let act = activity()
        func model() -> ActivityDetailModel {
            ActivityDetailStore.builder().model(for: ActivityDetailInput(activity: act, autoLapChoices: nil))
        }
        XCTAssertTrue(model().isLoadingTrack)
        XCTAssertFalse(model().isTrackUnavailable)
        act.markTrackEmpty(at: Date())
        XCTAssertFalse(model().isLoadingTrack)
        XCTAssertTrue(model().isTrackUnavailable)
    }
}
