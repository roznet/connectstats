//  MIT License
//
//  Created on 02/12/2026 for ConnectStats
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
import Photos
import CoreLocation
@testable import ConnectStats
import RZUtils

/// The detail store (issue #122): when the map and chart are rebuilt, when they are kept,
/// and that a slow build can't replace a newer one. Activities and tracks are invented.
@MainActor
class GCTestActivityDetailStore: XCTestCase {

    var organizer: GCActivitiesOrganizer!
    var db: FMDatabase!
    var store: ActivityDetailStore!

    override func setUp() async throws {
        try await super.setUp()
        RZFileOrganizer.removeEditableFile("test_detail_store.db")
        db = FMDatabase(path: RZFileOrganizer.writeableFilePath("test_detail_store.db"))
        db.open()
        GCActivitiesOrganizer.ensureDbStructure(db)
        organizer = GCActivitiesOrganizer(testModeWithDb: db)
        // Newest first: index 0 is "new", 1 is "old".
        for (id, day) in [("detail_store_new", 2), ("detail_store_old", 1)] {
            organizer.registerTemporaryActivity(activity(id, day: day), forActivityId: id)
        }
        organizer.currentActivityIndex = 0
        store = ActivityDetailStore(organizer: organizer)
    }

    override func tearDown() async throws {
        store = nil
        organizer = nil
        db.close()
        db = nil
        try await super.tearDown()
    }

    // MARK: - Invented activities

    func activity(_ id: String, day: Int) -> GCActivity {
        let act = GCActivity()
        act.activityId = id
        act.activityName = id
        act.location = ""   // the organizer refuses an activity with none
        let start = Date(timeIntervalSince1970: 1_796_000_000 + Double(day) * 86_400)
        act.date = start
        act.changeActivityType(GCActivityType.running())
        func value(_ field: GCField, _ unit: GCUnit, _ v: Double) -> GCActivitySummaryValue {
            GCActivitySummaryValue(for: field, value: GCNumberWithUnit(unit: unit, andValue: v))
        }
        func field(_ flag: gcFieldFlag) -> GCField {
            GCField(for: flag, andActivityType: act.activityType)!
        }
        act.updateSummaryData([
            field(.sumDistance): value(field(.sumDistance), GCUnit.meter(), 600),
            field(.sumDuration): value(field(.sumDuration), GCUnit.second(), 200),
            field(.weightedMeanSpeed): value(field(.weightedMeanSpeed), GCUnit.mps(), 3),
        ])
        var points: [GCTrackPoint] = []
        for i in 0..<200 {
            let values = [
                field(.weightedMeanHeartRate): value(field(.weightedMeanHeartRate), GCUnit.bpm(), 130 + Double(i % 20)),
                field(.weightedMeanSpeed): value(field(.weightedMeanSpeed), GCUnit.mps(), 3),
                field(.sumDistance): value(field(.sumDistance), GCUnit.meter(), Double(i) * 3),
            ]
            let coordinate = CLLocationCoordinate2D(latitude: 51.5 + Double(i) * 1e-5, longitude: -0.1)
            if let point = GCTrackPoint(coordinate2D: coordinate, at: start.addingTimeInterval(Double(i)), for: values, in: act) {
                points.append(point)
                act.trackFlags |= point.trackFlags
            }
        }
        act.trackpoints = points
        act.beginCoordinate = CLLocationCoordinate2D(latitude: 51.5, longitude: -0.1)
        return act
    }

    var heartRateKey: String {
        GCField(for: .weightedMeanHeartRate, andActivityType: GC_TYPE_RUNNING)!.key
    }
    var speedKey: String {
        GCField(for: .weightedMeanSpeed, andActivityType: GC_TYPE_RUNNING)!.key
    }

    /// Wait until every build queued so far has been published or dropped: the worker is
    /// serial, so a block queued now runs after them, and the publishes they left on main
    /// run before this one resumes.
    func settle() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            GCAppGlobal.worker().async {
                Task { @MainActor in continuation.resume() }
            }
        }
    }

    // MARK: - When the track is built

    func testFirstShowBuildsSummaryMapAndChart() async {
        store.showCurrentActivity()
        XCTAssertEqual(store.activity?.activityId, "detail_store_new")
        XCTAssertNotNil(store.model, "the summary is built at once")
        XCTAssertNil(store.chart, "the track is built on the worker")
        await settle()
        XCTAssertEqual(store.chart?.activityId, "detail_store_new")
        XCTAssertEqual(store.map?.activityId, "detail_store_new")
        XCTAssertEqual(store.chart?.points.isEmpty, false)
    }

    /// Pull to refresh on an imported activity: its track can't be downloaded again (#222).
    func testRefreshKeepsTheTrackOfAnImportedActivity() async {
        organizer.currentActivity()?.downloadMethod = .methodFitFile
        store.showCurrentActivity()
        await settle()
        await store.refresh()
        XCTAssertFalse(store.isRefreshing)
        XCTAssertEqual(store.chart?.points.isEmpty, false)
        XCTAssertNotNil(store.map)
        XCTAssertEqual(store.model?.hasNoTrack, false)
    }

    func testComingBackKeepsTheTrack() async {
        store.showCurrentActivity()
        await settle()
        let builds = store.generation
        store.showCurrentActivity()
        store.showCurrentActivity()
        XCTAssertEqual(store.generation, builds, "same activity: no track build queued")
        XCTAssertNotNil(store.map)
        XCTAssertNotNil(store.chart)
    }

    func testListAndSettingsChangesRebuildTheTrack() async {
        store.showCurrentActivity()
        await settle()
        let builds = store.generation
        store.handle(.activitiesChanged)
        XCTAssertEqual(store.generation, builds + 1)
        store.handle(.settingsChanged)
        XCTAssertEqual(store.generation, builds + 2)
    }

    func testOnlyUpdatesOfTheShownActivityRebuild() async {
        store.showCurrentActivity()
        await settle()
        let builds = store.generation
        store.handle(.activityUpdated("detail_store_old"))
        XCTAssertEqual(store.generation, builds)
        store.handle(.activityUpdated("detail_store_new"))
        XCTAssertEqual(store.generation, builds + 1)
    }

    func testCompareActivityRebuildsTheTrackOnReturn() async {
        store.showCurrentActivity()
        await settle()
        XCTAssertEqual(store.chart?.comparePoints.isEmpty, true)
        let builds = store.generation
        organizer.hasCompareActivity = true
        organizer.selectedCompareActivityIndex = 1
        store.showCurrentActivity()
        XCTAssertEqual(store.generation, builds + 1, "the compare activity changed while away")
        await settle()
        XCTAssertEqual(store.chart?.comparePoints.isEmpty, false)
    }

    func testSwitchingActivityClearsAndRebuilds() async {
        store.showCurrentActivity()
        await settle()
        store.selectChartField(heartRateKey)
        await settle()
        organizer.currentActivityIndex = 1
        store.showCurrentActivity()
        XCTAssertNil(store.chart, "the previous activity's chart is never shown for the new one")
        XCTAssertNil(store.map)
        XCTAssertNil(store.chartFieldKey, "back to the default field")
        await settle()
        XCTAssertEqual(store.chart?.activityId, "detail_store_old")
    }

    func testBuildQueuedBeforeASwitchIsDropped() async {
        store.showCurrentActivity()
        organizer.currentActivityIndex = 1
        store.showCurrentActivity()
        await settle()
        XCTAssertEqual(store.chart?.activityId, "detail_store_old")
        XCTAssertEqual(store.map?.activityId, "detail_store_old")
    }

    func testNoActivityClearsEverything() async {
        store.showCurrentActivity()
        await settle()
        organizer.currentActivityIndex = 99
        store.showCurrentActivity()
        XCTAssertNil(store.model)
        XCTAssertNil(store.map)
        XCTAssertNil(store.chart)
    }

    // MARK: - Field selection

    func testSelectFieldQueuesANewGeneration() async {
        store.showCurrentActivity()
        await settle()
        let builds = store.generation
        store.selectChartField(heartRateKey)
        XCTAssertEqual(store.generation, builds + 1)
        store.selectChartField(heartRateKey)
        XCTAssertEqual(store.generation, builds + 1, "same field: nothing to do")
        await settle()
        XCTAssertEqual(store.chart?.fieldKey, heartRateKey)
    }

    /// The PR 131 bug: a slow build of the previous field passed the guard and won.
    func testStaleFieldBuildIsNotPublished() async throws {
        store.showCurrentActivity()
        store.selectChartField(speedKey)
        await settle()
        let stale = try XCTUnwrap(store.chart)
        XCTAssertEqual(stale.fieldKey, speedKey)
        let staleMap = store.map
        let staleGeneration = store.generation
        store.selectChartField(heartRateKey)
        await settle()
        // The slow build arrives late.
        store.publishTrack(map: staleMap, chart: stale, generation: staleGeneration,
                           activity: try XCTUnwrap(store.activity), becameReady: false)
        XCTAssertEqual(store.chart?.fieldKey, heartRateKey)
    }

    // MARK: - Photos

    /// An invented library.
    final class FakePhotos: ActivityPhotoSource {
        var readableAccess: ActivityPhotoAccess?
        var library: [PhotoCandidate] = []
        private(set) var lookups = 0

        func photos(in period: ClosedRange<Date>) -> [PhotoCandidate] {
            lookups += 1
            return library.filter { period.contains($0.date) }
        }

        func images(id: String, pixelSize: CGSize, contentMode: PHImageContentMode) -> AsyncStream<UIImage> {
            AsyncStream { $0.finish() }
        }

        func original(id: String) -> AsyncThrowingStream<PhotoOriginalStep, Error> {
            AsyncThrowingStream { $0.finish() }
        }
    }

    func testPhotosAreReadOnlyWhenTurnedOn() async throws {
        let source = FakePhotos()
        let start = try XCTUnwrap(organizer.currentActivity()?.date)
        source.library = [PhotoCandidate(id: "p", date: start.addingTimeInterval(60),
                                         coordinate: CLLocationCoordinate2D(latitude: 51.5, longitude: -0.1))]
        store = ActivityDetailStore(organizer: organizer, photoSource: source)
        store.showCurrentActivity()
        await settle()
        await settle()
        XCTAssertNil(store.photos)
        XCTAssertEqual(source.lookups, 0, "opt-in: the library isn't touched")

        source.readableAccess = .limited
        store.showCurrentActivity()
        await settle()
        XCTAssertEqual(store.photos?.photos.map(\.id), ["p"])
        XCTAssertEqual(store.photos?.isLimited, true)

        organizer.currentActivityIndex = 1
        store.showCurrentActivity()
        XCTAssertNil(store.photos, "never the previous activity's photos")
        await settle()
        await settle()
        XCTAssertNil(store.photos, "none on that day")
    }
}
