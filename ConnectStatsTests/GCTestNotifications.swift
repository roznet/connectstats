//  MIT License
//
//  Created on 07/12/2026 for ConnectStats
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
import UIKit
@testable import ConnectStats

/// Push notification handling: payload routing and the parameters sent with the token.
/// The background import itself is covered by GCTestsParsing (background search in
/// download and process mode with only the summary loaded, as after a cold wake).
class GCTestNotifications: XCTestCase {

    func testActivityIdFromPayload() {
        let service = GCService(gcService.connectStats)
        let expected = service?.activityId(fromServiceId: "1234")
        // the server sends a number
        XCTAssertEqual(GCNotificationRouter.activityId(from: ["activity_id": NSNumber(value: 1234)]), expected)
        // tolerate a string
        XCTAssertEqual(GCNotificationRouter.activityId(from: ["activity_id": "1234"]), expected)
        // coalesced push: activity_id is the latest one
        XCTAssertEqual(GCNotificationRouter.activityId(from: ["activity_id": 1234, "activity_ids": [1233, 1234]]), expected)
        XCTAssertNil(GCNotificationRouter.activityId(from: [:]))
        XCTAssertNil(GCNotificationRouter.activityId(from: ["activity_id": ""]))
        XCTAssertNil(GCNotificationRouter.activityId(from: ["aps": ["alert": "x"]]))
    }

    func testRegistrationExtraParameters() {
        let params = GCConnectStatsRequestRegisterNotifications.extraParameters
        XCTAssertTrue(["sandbox", "production"].contains(params["notification_environment"] ?? ""))
        XCTAssertTrue(["metric", "imperial"].contains(params["notification_units"] ?? ""))

        let saved = GCUnit.getGlobalSystem()
        defer { GCUnit.setGlobalSystem(saved) }
        GCUnit.setGlobalSystem(.imperial)
        XCTAssertEqual(GCConnectStatsRequestRegisterNotifications.extraParameters["notification_units"], "imperial")
        GCUnit.setGlobalSystem(.metric)
        XCTAssertEqual(GCConnectStatsRequestRegisterNotifications.extraParameters["notification_units"], "metric")
    }

    func testRegistrationSignatureFollowsUnits() {
        let saved = GCUnit.getGlobalSystem()
        defer { GCUnit.setGlobalSystem(saved) }
        GCUnit.setGlobalSystem(.metric)
        let metric = GCConnectStatsRequestRegisterNotifications.registrationSignature(token: "ABC")
        GCUnit.setGlobalSystem(.imperial)
        let imperial = GCConnectStatsRequestRegisterNotifications.registrationSignature(token: "ABC")
        XCTAssertNotEqual(metric, imperial, "a unit change sends the registration again")
        XCTAssertNotEqual(imperial, GCConnectStatsRequestRegisterNotifications.registrationSignature(token: "DEF"), "so does a new token")
        XCTAssertTrue(imperial.hasPrefix("ABC|"))
    }

    // MARK: - Background sync state machine

    func testSyncFinishesWhenTheQueueEnds() {
        let (sync, host) = makeSync()
        var results: [UIBackgroundFetchResult] = []
        sync.runSync(budget: 25) { results.append($0) }
        XCTAssertTrue(sync.syncRunning)
        XCTAssertEqual(host.loadRequests, 0, "already loaded: no second load")
        host.advance(by: 0)
        XCTAssertEqual(host.startCount, 1, "search queued once the organizer is loaded")
        XCTAssertNotNil(host.webNotificationHandler, "sync listens to the web queue")

        host.webNotificationHandler?(.end)
        host.advance(by: 0)
        XCTAssertEqual(results, [.noData])
        XCTAssertFalse(sync.syncRunning)
        XCTAssertNil(host.webNotificationHandler, "its own handler is removed")

        host.advance(by: 30)
        XCTAssertEqual(results, [.noData], "the deadline does not call completion a second time")
    }

    func testSyncReportsNewData() {
        let (sync, host) = makeSync()
        var results: [UIBackgroundFetchResult] = []
        // the search registers new activities, then the queue ends
        host.onStart = { sync.noteFoundActivities() }
        sync.runSync(budget: 25) { results.append($0) }
        host.advance(by: 0)
        host.webNotificationHandler?(.end)
        host.advance(by: 0)
        XCTAssertEqual(results, [.newData])
    }

    func testSyncReportsFailure() {
        let (sync, host) = makeSync()
        var results: [UIBackgroundFetchResult] = []
        sync.runSync(budget: 25) { results.append($0) }
        host.advance(by: 0)
        host.webNotificationHandler?(.error)
        host.advance(by: 0)
        XCTAssertEqual(results, [.failed])
    }

    func testSyncStopsAtTheDeadline() {
        let (sync, host) = makeSync()
        var results: [UIBackgroundFetchResult] = []
        sync.runSync(budget: 25) { results.append($0) }
        host.advance(by: 24.9)
        XCTAssertEqual(results, [], "still waiting for the queue")
        host.advance(by: 0.2)
        XCTAssertEqual(results, [.noData], "iOS gets its answer within the budget")
        XCTAssertNil(host.webNotificationHandler)
        XCTAssertFalse(sync.syncRunning)

        host.webNotificationHandler?(.end)
        host.advance(by: 1)
        XCTAssertEqual(results.count, 1)
    }

    func testSyncWaitsForTheOrganizer() {
        let (sync, host) = makeSync()
        host.organizerLoaded = false
        var results: [UIBackgroundFetchResult] = []
        sync.runSync(budget: 25) { results.append($0) }
        XCTAssertEqual(host.loadRequests, 1, "after a launch in the background, the sync starts the load")
        host.advance(by: 3)
        XCTAssertEqual(host.startCount, 0, "no search before the summary is loaded")
        host.organizerLoaded = true
        host.advance(by: 0.5)
        XCTAssertEqual(host.startCount, 1, "search starts once it is loaded")
        XCTAssertEqual(results, [])
    }

    func testSyncGivesUpWhenTheOrganizerNeverLoads() {
        let (sync, host) = makeSync()
        host.organizerLoaded = false
        var results: [UIBackgroundFetchResult] = []
        sync.runSync(budget: 25) { results.append($0) }
        host.advance(by: GCBackgroundSync.organizerWait + 0.5)
        XCTAssertEqual(results, [.noData])
        XCTAssertEqual(host.startCount, 0)
        XCTAssertNil(host.webNotificationHandler)
    }

    func testSyncKeepsAForegroundHandler() {
        let (sync, host) = makeSync()
        var foregroundCalls = 0
        let foreground: GCWebNotificationHandler = { _ in foregroundCalls += 1 }
        host.webNotificationHandler = foreground
        var results: [UIBackgroundFetchResult] = []
        sync.runSync(budget: 25) { results.append($0) }
        host.advance(by: 0)
        XCTAssertEqual(host.startCount, 1)
        host.webNotificationHandler?(.end)
        XCTAssertEqual(foregroundCalls, 1, "the foreground handler is still the one installed")
        host.advance(by: 25)
        XCTAssertEqual(results, [.noData], "finishes on the timer instead")
        XCTAssertNotNil(host.webNotificationHandler, "and leaves the foreground handler in place")
    }

    func testSyncWhenNothingIsQueued() {
        let (sync, host) = makeSync()
        host.startResult = false
        var results: [UIBackgroundFetchResult] = []
        sync.runSync(budget: 25) { results.append($0) }
        host.advance(by: 0)
        XCTAssertEqual(results, [.noData])
        XCTAssertNil(host.webNotificationHandler)
    }

    func testSyncWhenSignedOut() {
        let (sync, host) = makeSync()
        host.canSync = false
        var results: [UIBackgroundFetchResult] = []
        sync.runSync(budget: 25) { results.append($0) }
        XCTAssertEqual(results, [.noData], "answers at once")
        host.advance(by: 30)
        XCTAssertEqual(host.startCount, 0)
        XCTAssertFalse(sync.syncRunning)
    }

    func testOneSyncAtATime() {
        let (sync, host) = makeSync()
        var first: [UIBackgroundFetchResult] = []
        var second: [UIBackgroundFetchResult] = []
        sync.runSync(budget: 25) { first.append($0) }
        sync.runSync(budget: 25) { second.append($0) }
        XCTAssertEqual(second, [.noData], "a second wake answers at once")
        host.advance(by: 0)
        XCTAssertEqual(host.startCount, 1, "and queues no second search")
        host.webNotificationHandler?(.end)
        host.advance(by: 0)
        XCTAssertEqual(first, [.noData])
    }

    func testCancelFreesTheSync() {
        let (sync, host) = makeSync()
        var results: [UIBackgroundFetchResult] = []
        sync.runSync(budget: 25) { results.append($0) }
        host.advance(by: 0)
        sync.cancelSync()
        XCTAssertEqual(results, [.failed])
        XCTAssertFalse(sync.syncRunning, "a new wake can sync again")
        XCTAssertNil(host.webNotificationHandler)
        host.advance(by: 30)
        XCTAssertEqual(results, [.failed], "nothing called twice")
        sync.cancelSync()
        XCTAssertEqual(results.count, 1, "cancel with no sync running does nothing")
    }

    func testImportableFit() {
        var fit = Data([14, 0x10, 0, 0, 0, 0, 0, 0])
        fit.append(contentsOf: Array(".FIT".utf8))
        fit.append(Data(count: 5000))
        let tcx = Data("<?xml version=\"1.0\"?><TrainingCenterDatabase/>".utf8)
        let json = Data("{\"error\":\"FIT not ready yet\"}".utf8)
        XCTAssertTrue(GCBackgroundSync.isImportableFit(status: 200, data: fit))
        XCTAssertTrue(GCBackgroundSync.isImportableFit(status: 200, data: tcx))
        XCTAssertFalse(GCBackgroundSync.isImportableFit(status: 200, data: json), "a JSON error is not a FIT")
        XCTAssertFalse(GCBackgroundSync.isImportableFit(status: 401, data: fit), "expired sign-in")
        XCTAssertFalse(GCBackgroundSync.isImportableFit(status: 404, data: fit), "FIT not in yet")
        XCTAssertFalse(GCBackgroundSync.isImportableFit(status: 200, data: fit.prefix(13)), "too short to be a FIT")
        XCTAssertFalse(GCBackgroundSync.isImportableFit(status: 200, data: Data()))
    }

    // MARK: - Tap on a notification

    func testTapOpensAnActivityInTheList() {
        let router = GCNotificationRouter()
        var opened: [String] = []
        router.hasActivity = { $0 == "cs-1" }
        router.openActivity = { opened.append($0) }
        router.focus(activityId: "cs-1")
        XCTAssertEqual(opened, ["cs-1"])
        XCTAssertNil(router.pendingActivityId)
    }

    func testTapWaitsForTheActivityToArrive() {
        let router = GCNotificationRouter()
        var available = false
        let opened = expectation(description: "activity opened when the list changes")
        router.hasActivity = { _ in available }
        router.openActivity = { id in
            XCTAssertEqual(id, "cs-2")
            opened.fulfill()
        }
        router.focus(activityId: "cs-2")
        XCTAssertEqual(router.pendingActivityId, "cs-2", "not in the list yet: waits")

        // the background sync imports it and the organizer posts a list change
        available = true
        NotificationCenter.default.post(name: NSNotification.Name(kNotifyOrganizerListChanged as String), object: nil)
        wait(for: [opened], timeout: 2)
        XCTAssertNil(router.pendingActivityId)
    }

    func testTapGivesUpAfterTheTimeout() {
        let router = GCNotificationRouter()
        var clock = Date(timeIntervalSinceReferenceDate: 0)
        var opened: [String] = []
        router.now = { clock }
        router.hasActivity = { _ in false }
        router.openActivity = { opened.append($0) }
        router.focus(activityId: "cs-3")
        XCTAssertEqual(router.pendingActivityId, "cs-3")
        clock = clock.addingTimeInterval(GCNotificationRouter.focusTimeout + 1)
        router.hasActivity = { _ in true }
        router.tryFocus()
        XCTAssertNil(router.pendingActivityId, "gave up")
        XCTAssertEqual(opened, [], "an activity that arrives much later is not opened over what the user is doing")
    }

    // MARK: - Helpers

    private func makeSync() -> (GCBackgroundSync, FakeSyncHost) {
        let host = FakeSyncHost()
        return (GCBackgroundSync(host: host), host)
    }
}

/// Fake app for GCBackgroundSync: a manual clock and a recorded web queue.
/// `advance(by:)` runs the scheduled blocks that fall due, in time order, like the main queue.
final class FakeSyncHost: GCBackgroundSyncHost {
    var canSync = true
    var organizerLoaded = true
    private(set) var loadRequests = 0
    var webNotificationHandler: GCWebNotificationHandler?
    var startResult = true
    var onStart: (() -> Void)?
    private(set) var startCount = 0

    private var clock = Date(timeIntervalSinceReferenceDate: 0)
    private var pending: [(time: Date, order: Int, block: () -> Void)] = []
    private var order = 0

    func loadOrganizer() {
        self.loadRequests += 1
    }

    func startBackgroundUpdate() -> Bool {
        self.startCount += 1
        self.onStart?()
        return self.startResult
    }

    func schedule(after delay: TimeInterval, _ block: @escaping () -> Void) {
        self.order += 1
        self.pending.append((time: self.clock.addingTimeInterval(max(0, delay)), order: self.order, block: block))
    }

    func now() -> Date {
        return self.clock
    }

    func advance(by seconds: TimeInterval) {
        let target = self.clock.addingTimeInterval(seconds)
        while true {
            let due = self.pending.indices.filter { self.pending[$0].time <= target }
            guard let next = due.min(by: { (self.pending[$0].time, self.pending[$0].order) < (self.pending[$1].time, self.pending[$1].order) }) else {
                break
            }
            let item = self.pending.remove(at: next)
            self.clock = max(self.clock, item.time)
            item.block()
        }
        self.clock = target
    }
}
