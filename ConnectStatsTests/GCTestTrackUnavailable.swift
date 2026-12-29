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
/// asked again at each opening, and a file that comes later still loads. Activities are invented.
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

    var db: FMDatabase!
    let activityId = "__connectstats__176176"

    override func setUp() async throws {
        try await super.setUp()
        RZFileOrganizer.removeEditableFile("test_track_unavailable.db")
        RZFileOrganizer.removeEditableFile("track_\(activityId).db")
        db = FMDatabase(path: RZFileOrganizer.writeableFilePath("test_track_unavailable.db"))
        db.open()
        GCActivitiesOrganizer.ensureDbStructure(db)
    }

    override func tearDown() async throws {
        db.close()
        db = nil
        RZFileOrganizer.removeEditableFile("track_\(activityId).db")
        try await super.tearDown()
    }

    /// No `settings`, so no worker: changes are saved on the calling thread.
    func activity(age: TimeInterval = 30 * 86_400) -> GCActivity {
        let act = GCActivity()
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
        let act = activity()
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

    // MARK: - Screens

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
