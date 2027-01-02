//  MIT License
//
//  Created on 25/12/2026 for ConnectStats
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
@testable import ConnectStats
import RZUtils

/// Garmin's health days (issue #188): the answer of the server, the averages, the database, whose
/// data is shown, and the night rows of the list. Every value is invented.
@MainActor
class GCTestGarminHealth: XCTestCase {

    let path = RZFileOrganizer.writeableFilePath("test_garmin_health.db")
    let otherPath = RZFileOrganizer.writeableFilePath("test_garmin_health_other.db")
    let utc = TimeZone(secondsFromGMT: 0)!

    override func setUp() async throws {
        try await super.setUp()
        removeFiles()
    }

    override func tearDown() async throws {
        removeFiles()
        try await super.tearDown()
    }

    func removeFiles() {
        for file in [path, otherPath] { try? FileManager.default.removeItem(atPath: file) }
    }

    func moment(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    func night(_ date: String, wake: String, offset: Double = 0, sleep: Double? = 26_640) -> GarminHealthDay {
        var day = GarminHealthDay(date: date)
        day.night = .recorded
        day.sleepEnd = moment(wake).timeIntervalSince1970
        day.sleepUTCOffset = offset
        day.sleep = sleep
        return day
    }

    func answer(days: [[String: Any]], recent: [[String: Any]] = [], cursor: String = "c1",
                reset: Bool = false, more: Bool = false) -> [String: Any] {
        ["reset": reset, "days": days, "recent": recent, "cursor": cursor, "more": more,
         "data_since": NSNull(), "watch_synced_until_ts": NSNull()]
    }

    func page(_ answer: [String: Any]) throws -> GarminHealthPage {
        try XCTUnwrap(GarminHealthPage(answer: answer))
    }

    // MARK: - Answer

    func testMissingIsNotZero() throws {
        let day = try XCTUnwrap(GarminHealthDay(answer: ["date": "2026-12-18", "night": "recorded", "day_complete": true,
                                                         "sleep_s": 26_400, "nap_s": 0, "hrv_ms": NSNull(), "resting_hr_bpm": "49"]))
        XCTAssertEqual(day.sleep, 26_400)
        XCTAssertEqual(day.nap, 0)
        XCTAssertNil(day.hrv)
        XCTAssertNil(day.deep)
        XCTAssertEqual(day.restingHR, 49)
        XCTAssertTrue(day.isComplete)
        XCTAssertNil(GarminHealthDay(answer: ["date": "18/12/2026"]))
        XCTAssertNil(GarminHealthDay(answer: ["date": "2026-12-18", "night": "later"])?.night)
    }

    func testHalfAnAnswerIsRefused() {
        XCTAssertNil(GarminHealthPage(answer: ["days": []]))
        XCTAssertNil(GarminHealthPage(answer: ["cursor": "c1"]))
    }

    // MARK: - Averages

    /// Same definition and cases as the server (`setup/health_cases/averages.json` there).
    func testAveragesMatchTheSharedCases() throws {
        try GCTestShowcaseFixture.skipWithoutSourceTree()
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("health_cases/averages.json")
        let cases = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let days = try XCTUnwrap(cases["days"] as? [[String: Any]]).compactMap(GarminHealthDay.init(answer:))
        let expected = try XCTUnwrap(cases["expected"] as? [[String: Any]])
        XCTAssertFalse(expected.isEmpty)
        for entry in expected {
            let date = try XCTUnwrap(entry["date"] as? String)
            for length in [7, 28] {
                let hrv = GarminHealthAverage(\.hrv, of: days, over: length, endingWith: date)
                XCTAssertEqual(hrv.value, entry["hrv_\(length)d_avg_ms"] as? Double, "HRV \(length) \(date)")
                XCTAssertEqual(hrv.count, entry["hrv_\(length)d_nights"] as? Int, "HRV \(length) \(date)")
                let hr = GarminHealthAverage(\.restingHR, of: days, over: length, endingWith: date)
                XCTAssertEqual(hr.value, entry["resting_hr_\(length)d_avg_bpm"] as? Double, "resting HR \(length) \(date)")
                XCTAssertEqual(hr.count, entry["resting_hr_\(length)d_days"] as? Int, "resting HR \(length) \(date)")
            }
        }
    }

    // MARK: - Database

    func testStoreAndRead() throws {
        let database = GarminHealthDatabase(path: path)
        XCTAssertEqual(try database.days(userId: 1), [])
        XCTAssertNil(try database.cursor(userId: 1))
        XCTAssertFalse(FileManager.default.fileExists(atPath: path), "reading creates nothing")

        let first = try page(answer(days: [["date": "2026-12-17", "night": "recorded", "hrv_ms": 52, "sleep_s": 25_000, "sleep_quality": "GOOD"],
                                           ["date": "2026-12-18", "night": "recorded", "steps": 0]],
                                    recent: [["date": "2026-12-19", "night": "not_synced", "day_complete": false]], reset: true))
        try database.store(first, userId: 1)
        var days = try database.days(userId: 1)
        XCTAssertEqual(days.map(\.date), ["2026-12-19", "2026-12-18", "2026-12-17"])
        XCTAssertEqual(days[0].night, .notSynced)
        XCTAssertEqual(days[1].steps, 0)
        XCTAssertNil(days[1].hrv)
        XCTAssertEqual(days[2], first.days[0])
        XCTAssertEqual(try database.cursor(userId: 1), "c1")

        // A day is replaced as a whole; `recent` only changes its state
        try database.store(try page(answer(days: [["date": "2026-12-17", "night": "recorded", "sleep_s": 26_000]],
                                           recent: [["date": "2026-12-18", "night": "no_data", "day_complete": true]], cursor: "c2")), userId: 1)
        days = try database.days(userId: 1)
        XCTAssertEqual(days[2].sleep, 26_000)
        XCTAssertNil(days[2].hrv, "a value that is gone must not stay")
        XCTAssertEqual(days[1].night, .noData)
        XCTAssertTrue(days[1].isComplete)
        XCTAssertEqual(days[1].steps, 0)

        try database.store(try page(answer(days: [["date": "2026-12-01"]], cursor: "c3", reset: true)), userId: 1)
        XCTAssertEqual(try database.days(userId: 1).map(\.date), ["2026-12-01"])
        try database.delete()
        XCTAssertEqual(try database.days(userId: 1), [])
    }

    func testAnotherUserNeverSeesTheDays() throws {
        let database = GarminHealthDatabase(path: path)
        try database.store(try page(answer(days: [["date": "2026-12-17", "hrv_ms": 52]], reset: true)), userId: 1)
        XCTAssertEqual(try database.days(userId: 2), [])
        XCTAssertNil(try database.cursor(userId: 2), "their sync starts from nothing")
        XCTAssertThrowsError(try database.store(try page(answer(days: [["date": "2026-12-18"]])), userId: 2))
        XCTAssertEqual(try database.days(userId: 1).count, 1)
        try database.deleteIfNotOf(userId: 1)
        XCTAssertEqual(try database.days(userId: 1).count, 1)
        try database.store(try page(answer(days: [["date": "2026-12-18"]], reset: true)), userId: 2)
        XCTAssertEqual(try database.days(userId: 2).map(\.date), ["2026-12-18"])
        XCTAssertEqual(try database.days(userId: 1), [])
        try database.deleteIfNotOf(userId: 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
    }

    /// A database of an earlier version gets the columns it lacks.
    func testMissingColumnsAreAdded() throws {
        let db = FMDatabase(path: path)
        XCTAssertTrue(db.open())
        try db.executeUpdate("CREATE TABLE gc_garmin_health_info (key TEXT PRIMARY KEY, value TEXT)", values: nil)
        try db.executeUpdate("INSERT INTO gc_garmin_health_info VALUES ('user', '1')", values: nil)
        try db.executeUpdate("CREATE TABLE gc_garmin_health_days (date TEXT PRIMARY KEY, night TEXT, day_complete INTEGER, sleep_quality TEXT, sleep_s REAL)", values: nil)
        try db.executeUpdate("INSERT INTO gc_garmin_health_days (date, sleep_s) VALUES ('2026-12-17', 25000)", values: nil)
        db.close()
        let database = GarminHealthDatabase(path: path)
        XCTAssertEqual(try database.days(userId: 1).first?.sleep, 25_000)
        try database.store(try page(answer(days: [["date": "2026-12-18", "hrv_ms": 50]])), userId: 1)
        XCTAssertEqual(try database.days(userId: 1).map(\.hrv), [50, nil])
    }

    // MARK: - Sync

    final class Phone {
        var login: GarminHealth.Login
        init(_ login: GarminHealth.Login) { self.login = login }
    }

    func makeHealth(_ phone: Phone) -> GarminHealth {
        GarminHealth(login: { phone.login }, client: { login in
            GarminHealthClient(access: ClaudeAccessClient(baseUrl: "https://example.test/api", tokenId: login.tokenId,
                                                          serverToken: "invented", session: GCTestMockServer.session()))
        })
    }

    func serve(_ answers: [(Int, [String: Any])]) {
        var left = answers
        GCTestMockServer.reset { _ in
            guard !left.isEmpty else { return (500, nil, nil) }
            let (code, json) = left.removeFirst()
            return (code, try? JSONSerialization.data(withJSONObject: json), nil)
        }
    }

    /// `days` is read in the background the first time.
    func settledDays(_ health: GarminHealth) async -> [GarminHealthDay] {
        _ = health.days
        for _ in 0..<20 { try? await Task.sleep(nanoseconds: 10_000_000) }
        return health.days
    }

    func testSyncFollowsThePagesAndTheCursor() async throws {
        let health = makeHealth(Phone(GarminHealth.Login(path: path, userId: 1, tokenId: 11)))
        serve([(200, answer(days: [["date": "2026-12-17"]], cursor: "c1", reset: true, more: true)),
               (200, answer(days: [["date": "2026-12-18"]], cursor: "c2"))])
        await health.sync()
        XCTAssertEqual(health.days.map(\.date), ["2026-12-18", "2026-12-17"])
        let queries = GCTestMockServer.requests.map { $0.url?.query ?? "" }
        XCTAssertEqual(queries.count, 2)
        XCTAssertFalse(queries[0].contains("since="))
        XCTAssertTrue(queries[1].contains("since=c1"))

        // A failure keeps what is there, and the next sync goes on from the same place
        serve([(503, ["error": "database"])])
        await health.sync()
        XCTAssertEqual(health.days.count, 2)
        serve([(200, answer(days: [], cursor: "c3"))])
        await health.sync()
        XCTAssertTrue(GCTestMockServer.requests.last?.url?.query?.contains("since=c2") ?? false)

        // A server that always says "more" without moving on
        serve(Array(repeating: (200, answer(days: [], cursor: "c3", more: true)), count: 5))
        await health.sync()
        XCTAssertEqual(GCTestMockServer.requests.count, 1)
    }

    func testTurnedOffDeletesThePhoneData() async throws {
        let health = makeHealth(Phone(GarminHealth.Login(path: path, userId: 1, tokenId: 11)))
        serve([(200, answer(days: [["date": "2026-12-17"]], reset: true)), (403, ["error": "health_off"])])
        await health.sync()
        XCTAssertEqual(health.days.count, 1)
        await health.sync()
        XCTAssertEqual(health.days, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
    }

    func testStatusOfAnAnswer() async throws {
        let phone = Phone(GarminHealth.Login(path: path, userId: 1, tokenId: 11))
        let health = makeHealth(phone)
        serve([(200, answer(days: [["date": "2026-12-17"]], reset: true))])
        await health.sync()
        serve([])
        for status in [nil, "later"] { health.record(status: status, tokenId: 11) }
        health.record(status: "off", tokenId: 99)
        let kept = await settledDays(health)
        XCTAssertEqual(kept.count, 1, "not offered, unknown, or another login: nothing changes")
        XCTAssertEqual(GCTestMockServer.requests.count, 0)
        health.record(status: "off", tokenId: 11)
        let deleted = await settledDays(health)
        XCTAssertEqual(deleted, [])
    }

    func testProfileUserAndSignOut() async throws {
        let phone = Phone(GarminHealth.Login(path: path, userId: 1, tokenId: 11))
        let health = makeHealth(phone)
        serve([(200, answer(days: [["date": "2026-12-17"]], reset: true))])
        await health.sync()
        XCTAssertEqual(health.days.count, 1)

        phone.login = GarminHealth.Login(path: otherPath, userId: 1, tokenId: 11)
        XCTAssertEqual(health.days, [], "another profile, at once")
        phone.login = GarminHealth.Login(path: path, userId: 2, tokenId: 12)
        XCTAssertEqual(health.days, [], "another user, at once")
        phone.login = GarminHealth.Login(path: path, userId: 0, tokenId: 0)
        let signedOut = await settledDays(health)
        XCTAssertEqual(signedOut, [])
        serve([])
        await health.sync()
        XCTAssertEqual(GCTestMockServer.requests.count, 0)

        phone.login = GarminHealth.Login(path: path, userId: 1, tokenId: 13)
        let back = await settledDays(health)
        XCTAssertEqual(back.count, 1, "the same user again")
    }

    /// The answer comes back after the user signed out.
    func testAnswerForAnEarlierLoginIsDropped() async throws {
        let phone = Phone(GarminHealth.Login(path: path, userId: 1, tokenId: 11))
        let health = GarminHealth(login: { phone.login }, client: { login in
            defer { phone.login = GarminHealth.Login(path: login.path, userId: 0, tokenId: 0) }
            return GarminHealthClient(access: ClaudeAccessClient(baseUrl: "https://example.test/api", tokenId: login.tokenId,
                                                                 serverToken: "invented", session: GCTestMockServer.session()))
        })
        serve([(200, answer(days: [["date": "2026-12-17"]], reset: true))])
        await health.sync()
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
    }

    // MARK: - Switch

    let loggedIn = GarminHealth.Login(path: RZFileOrganizer.writeableFilePath("test_garmin_health.db"), userId: 1, tokenId: 11)

    func testStateIsForOneLogin() async {
        let phone = Phone(loggedIn)
        let health = makeHealth(phone)
        serve([])
        XCTAssertNil(health.state, "nothing known, or not offered")
        for (status, state) in [("off", GarminHealthState.off), ("needs_permission", .needsPermission), ("on", .on)] {
            health.record(status: status, tokenId: 11)
            _ = await settledDays(health)
            XCTAssertEqual(health.state, state)
        }
        for status in [nil, "later"] {
            health.record(status: status, tokenId: 11)
            XCTAssertEqual(health.state, .on, "the server's database may have failed: keep what was known")
        }
        phone.login = GarminHealth.Login(path: path, userId: 1, tokenId: 12)
        XCTAssertNil(health.state)
    }

    func testTurnOnAndOff() async throws {
        let health = makeHealth(Phone(loggedIn))
        serve([(200, ["health": "on"]), (200, answer(days: [["date": "2026-12-17", "sleep_s": 26_000]], reset: true))])
        try await health.turn(on: true)
        XCTAssertEqual(health.state, .on)
        XCTAssertEqual(GCTestMockServer.requests.first?.httpMethod, "POST")
        XCTAssertEqual(GCTestMockServer.requests.first?.url?.lastPathComponent, "health_switch")
        XCTAssertEqual(GCTestMockServer.bodies.first, "token_id=11&enabled=1")
        let days = await settledDays(health)
        XCTAssertEqual(days.count, 1)

        // No answer: nothing is known to have changed, so nothing is deleted
        serve([(503, ["error": "database"])])
        await assertThrows(.unavailable) { try await health.turn(on: false) }
        XCTAssertEqual(health.state, .on)
        XCTAssertEqual(health.days.count, 1)
        serve([(200, ["health": "on"])])
        await assertThrows(.unavailable) { try await health.turn(on: false) }
        XCTAssertEqual(health.days.count, 1)

        serve([(200, ["health": "off"])])
        try await health.turn(on: false)
        XCTAssertEqual(GCTestMockServer.bodies.first, "token_id=11&enabled=0", "off must never ask the server to delete")
        XCTAssertEqual(health.state, .off)
        XCTAssertEqual(health.days, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))

        // The server kept them
        serve([(200, ["health": "on"]), (200, answer(days: [["date": "2026-12-17", "sleep_s": 26_000]], reset: true))])
        try await health.turn(on: true)
        let back = await settledDays(health)
        XCTAssertEqual(back.count, 1)
    }

    func testDeleteData() async throws {
        let health = makeHealth(Phone(loggedIn))
        serve([(200, ["health": "on"]), (200, answer(days: [["date": "2026-12-17", "sleep_s": 26_000]], reset: true))])
        try await health.turn(on: true)
        _ = await settledDays(health)

        serve([(503, ["error": "database"])])
        await assertThrows(.unavailable) { try await health.deleteData() }
        XCTAssertEqual(health.state, .on)
        XCTAssertEqual(health.days.count, 1)

        // Also when it is off already
        for _ in 0..<2 {
            serve([(200, ["health": "off"])])
            try await health.deleteData()
            XCTAssertEqual(GCTestMockServer.bodies.first, "token_id=11&enabled=0&confirm=delete")
            XCTAssertEqual(health.state, .off)
            XCTAssertEqual(health.days, [])
            XCTAssertFalse(FileManager.default.fileExists(atPath: path))
        }
    }

    func assertThrows(_ expected: GarminHealthError, _ block: () async throws -> Void) async {
        do {
            try await block()
            XCTFail("should throw \(expected)")
        } catch {
            XCTAssertEqual(error as? GarminHealthError, expected)
        }
    }

    /// A page asked for before health was turned off must not bring the data back.
    func testPageOnItsWayIsNotStoredAfterTurningOff() async throws {
        let health = makeHealth(Phone(loggedIn))
        let asked = expectation(description: "asked")
        let goOn = DispatchSemaphore(value: 0)
        let data = try JSONSerialization.data(withJSONObject: answer(days: [["date": "2026-12-17"]], reset: true))
        GCTestMockServer.reset { _ in
            asked.fulfill()
            _ = goOn.wait(timeout: .now() + 5)
            return (200, data, nil)
        }
        let sync = Task { await health.sync() }
        await fulfillment(of: [asked], timeout: 5)
        health.record(status: "off", tokenId: 11)
        _ = await settledDays(health)
        goOn.signal()
        await sync.value
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
        XCTAssertEqual(health.state, .off)
    }

    func testSwitchScreen() async {
        let health = makeHealth(Phone(loggedIn))
        serve([])
        health.record(status: "off", tokenId: 11)
        _ = await settledDays(health)
        let store = HealthSwitchStore(health: health, mayHaveAssistants: { true })
        XCTAssertFalse(store.isOn)

        serve([(403, ["error": "login_needed"])])
        await store.turn(on: true)
        XCTAssertFalse(store.isOn)
        XCTAssertEqual(store.loginReason, "ui.healthswitch.login.old")
        XCTAssertNil(store.message)

        serve([(500, [:])])
        await store.turn(on: true)
        XCTAssertEqual(store.message, .unavailable)
        XCTAssertNil(store.loginReason)

        serve([(200, ["health": "needs_permission"])])
        await store.turn(on: true)
        XCTAssertTrue(store.isOn)
        XCTAssertEqual(store.loginReason, "ui.healthswitch.login.permission")
        XCTAssertFalse(store.waitsForHistory)
        XCTAssertTrue(store.showsReconnect, "assistants connected before don't get health")
        XCTAssertNil(store.message)
        // The sync that follows
        _ = await settledDays(health)

        serve([(200, ["health": "off"])])
        await store.turn(on: false)
        XCTAssertFalse(store.isOn)
        XCTAssertFalse(store.showsReconnect)
        XCTAssertNil(store.message)

        serve([(500, [:])])
        await store.deleteData()
        XCTAssertEqual(store.message, .unavailable, "never says deleted when it isn't")
        serve([(200, ["health": "off"])])
        await store.deleteData()
        XCTAssertEqual(store.message, .deleted)
        XCTAssertFalse(store.isOn)

        serve([(403, ["error": "not_allowed"])])
        await store.turn(on: true)
        XCTAssertEqual(store.message, .notAllowed)
        XCTAssertNil(store.state, "not offered any more")
    }

    /// Health allowed at Garmin, but not historical data: the last month must not be promised.
    func testSwitchScreenWithoutHistory() async {
        let health = makeHealth(Phone(loggedIn))
        serve([])
        health.record(status: "off", history: "needs_permission", tokenId: 11)
        _ = await settledDays(health)
        let store = HealthSwitchStore(health: health, mayHaveAssistants: { false })
        XCTAssertNil(store.loginReason, "nothing is missing while it is off")

        serve([(200, ["health": "on", "health_history": "needs_permission"])])
        await store.turn(on: true)
        XCTAssertEqual(store.state, .on)
        XCTAssertEqual(store.loginReason, "ui.healthswitch.login.history")
        XCTAssertFalse(store.waitsForHistory)
        _ = await settledDays(health)

        health.record(status: nil, tokenId: 11)
        store.reload()
        XCTAssertTrue(store.historyMissing, "nothing known in this answer: kept")

        // Allowed at a new login, or an older server: no such field
        health.record(status: "on", tokenId: 11)
        store.reload()
        XCTAssertNil(store.loginReason)
        XCTAssertTrue(store.waitsForHistory)
        _ = await settledDays(health)
    }

    func testFieldsOfAnAnswer() {
        XCTAssertNil(GarminHealthStatus(health: nil, history: "needs_permission"))
        XCTAssertNil(GarminHealthStatus(health: "later", history: nil))
        XCTAssertEqual(GarminHealthStatus(health: "on", history: "later"), GarminHealthStatus(.on))
        XCTAssertFalse(GarminHealthStatus(.needsPermission, historyMissing: true).historyMissing, "said by the state already")
        for status in [GarminHealthStatus(.on), GarminHealthStatus(.on, historyMissing: true), GarminHealthStatus(.off), GarminHealthStatus(.needsPermission)] {
            XCTAssertEqual(GarminHealthStatus(stored: status.stored.split(separator: " ")), status)
        }
        XCTAssertNil(GarminHealthStatus(stored: []))
        let answer = #"{"activityList": [], "health": "on", "health_history": "needs_permission"}"#
        let parser = GCConnectStatsSearchJsonParser(data: Data(answer.utf8))
        XCTAssertEqual(parser.healthStatus, "on")
        XCTAssertEqual(parser.healthHistoryStatus, "needs_permission")
    }

    func testSwitchTexts() {
        let en = Locale(identifier: "en_GB")
        XCTAssertTrue(HealthSwitchScreen.deleteMessage(firstDay: "2026-11-20", locale: en).contains("20 November 2026"))
        XCTAssertFalse(HealthSwitchScreen.deleteMessage(firstDay: nil, locale: en).contains("%@"))
    }

    // MARK: - Profiles

    func testDeletedProfileLeavesNoFile() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("health_\(UUID().uuidString).db").path
        for file in [path, path + "-journal"] {
            XCTAssertTrue(FileManager.default.createFile(atPath: file, contents: Data()))
        }
        GCGarminHealth.deleteFile(at: path)
        for file in [path, path + "-journal"] {
            XCTAssertFalse(FileManager.default.fileExists(atPath: file))
        }
    }

    func testEachProfileHasItsOwnFile() throws {
        let profiles = try XCTUnwrap(GCAppProfiles.singleProfile(withValues: [:]))
        let path = try XCTUnwrap(profiles.currentHealthDatabasePath())
        XCTAssertEqual(path, "health_" + profiles.currentDatabasePath())
    }

    // MARK: - Placement

    var calendar: Calendar {
        var rv = Calendar(identifier: .gregorian)
        rv.timeZone = utc
        return rv
    }

    func place(_ activities: [(String, String)], _ nights: [GarminHealthDay], now: String = "2026-12-18T20:00:00Z") -> [String] {
        let now = moment(now)
        return NightPlacement.items(
            activities: activities.map { (id: $0.0, date: moment($0.1)) },
            nights: nights.compactMap { day in
                NightPlacement.moment(of: day, now: now, calendar: calendar).map { (id: NightPlacement.id(day), moment: $0) }
            })
    }

    func testNightsAreBetweenTheActivitiesAroundThem() {
        let nights = [night("2026-12-18", wake: "2026-12-18T06:48:00Z"), night("2026-12-17", wake: "2026-12-17T07:00:00Z"),
                      night("2026-12-16", wake: "2026-12-16T07:00:00Z"), night("2026-12-10", wake: "2026-12-10T07:00:00Z")]
        // Two rest days in a row, and an old night below the last activity, which has no row
        XCTAssertEqual(place([("lunch", "2026-12-18T12:00:00Z"), ("ride", "2026-12-15T18:00:00Z")], nights),
                       ["lunch", "night-2026-12-18", "night-2026-12-17", "night-2026-12-16", "ride"])
        // An activity before waking up (up at night, or a sleep the watch joined)
        XCTAssertEqual(place([("early", "2026-12-18T05:00:00Z")], Array(nights.prefix(1))), ["night-2026-12-18", "early"])
        XCTAssertEqual(place([], nights), [], "never a list of nights alone")
    }

    func testClockChangeAndFlight() {
        // Clocks go back in the night, and a flight west: the local times go back, the moments don't
        let nights = [night("2026-12-18", wake: "2026-12-18T13:00:00Z", offset: -18_000), night("2026-12-17", wake: "2026-12-17T06:00:00Z", offset: 3_600)]
        XCTAssertEqual(place([("newyork", "2026-12-18T14:00:00Z"), ("zurich", "2026-12-17T09:00:00Z"), ("before", "2026-12-16T09:00:00Z")], nights),
                       ["newyork", "night-2026-12-18", "zurich", "night-2026-12-17", "before"])
    }

    func testNightsWithoutDataHaveNoRow() {
        var napOnly = GarminHealthDay(date: "2026-12-17")
        napOnly.night = .noData
        napOnly.nap = 2_400
        var older = GarminHealthDay(date: "2026-12-17")
        older.night = .notSynced
        XCTAssertEqual(place([("ride", "2026-12-15T18:00:00Z")], [napOnly, older]), ["ride"])
    }

    func testLastNightNotSyncedYet() {
        var today = GarminHealthDay(date: "2026-12-18")
        today.night = .notSynced
        let activities = [("morning", "2026-12-18T07:00:00Z"), ("ride", "2026-12-17T18:00:00Z")]
        XCTAssertEqual(place(activities, [today]), ["morning", "night-2026-12-18", "ride"])
        XCTAssertEqual(place(activities, [today], now: "2026-12-18T01:00:00Z"), ["morning", "ride"], "the night isn't over")
        XCTAssertEqual(place(activities, [today], now: "2026-12-19T12:00:00Z"), ["morning", "ride"], "only today's")
    }

    // MARK: - List

    func activity(_ id: String, _ type: GCActivityType, _ date: String) -> GCActivity {
        let act = GCActivity()
        act.activityId = id
        act.activityName = id
        act.date = moment(date)
        act.changeActivityType(type)
        return act
    }

    func testNightsChangeNothingElseInTheList() {
        let activities = [activity("run", .running(), "2026-12-18T12:00:00Z"), activity("ride", .cycling(), "2026-12-16T18:00:00Z")]
        let environment = ActivityListStore.BuildEnvironment(system: .metric, locale: Locale(identifier: "en_GB"),
                                                             calendar: calendar, now: moment("2026-12-18T20:00:00Z"))
        let nights = [night("2026-12-18", wake: "2026-12-18T06:48:00Z")]
        let with = ActivityListStore.build(activities, environment: environment, request: .init(nights: nights))
        let without = ActivityListStore.build(activities, environment: environment)
        XCTAssertEqual(with.items, ["run", "night-2026-12-18", "ride"])
        XCTAssertEqual(without.items, ["run", "ride"])
        XCTAssertEqual(with.ids, without.ids)
        XCTAssertEqual(with.allIds, without.allIds)
        XCTAssertEqual(with.chipKeys, without.chipKeys)
        XCTAssertEqual(with.header.summary, without.header.summary)
        XCTAssertNil(with.matched)

        // Narrowed: no nights, and the filter the stats read knows none
        let narrowed = ActivityListStore.build(activities, environment: environment,
                                               request: .init(filter: ListFilter(query: "", quickFilter: true), nights: nights))
        XCTAssertEqual(narrowed.items, narrowed.ids)
        XCTAssertFalse(narrowed.matched?.contains("night-2026-12-18") ?? true)
    }

    func testRowText() {
        var day = night("2026-12-18", wake: "2026-12-18T11:48:00Z", offset: -18_000)
        day.sleepQuality = "GOOD"
        day.sleepScore = 82
        day.hrv = 46
        day.restingHR = 51
        day.deep = 4_920
        day.light = 15_480
        day.rem = 6_240
        day.awake = 0
        let now = moment("2026-12-18T20:00:00Z")
        let row = NightRowBuilder(locale: Locale(identifier: "en_GB"), calendar: calendar, now: now).row(for: day)
        XCTAssertEqual(row.title, "7h 24m")
        XCTAssertEqual(row.score, "Good 82")
        XCTAssertEqual(row.hrv, "46")
        XCTAssertEqual(row.restingHR, "51")
        XCTAssertEqual(row.subtitle, "Today · Woke 06:48", "in the time zone of the night")
        XCTAssertEqual(row.stages.map(\.stage), [.deep, .light, .rem])
        XCTAssertEqual(row.stages.map(\.share).reduce(0, +), 1, accuracy: 1e-9)
        XCTAssertEqual(row.accessibilityLabel,
                       "Today: slept 7 hours 24 minutes, woke at 06:48, Garmin sleep score 82, Good, HRV 46 milliseconds, resting heart rate 51")

        let bare = NightRowBuilder(locale: Locale(identifier: "fr_FR"), calendar: calendar, now: now)
            .row(for: night("2026-12-17", wake: "2026-12-17T06:05:00Z"))
        XCTAssertNil(bare.score)
        XCTAssertNil(bare.hrv)
        XCTAssertTrue(bare.stages.isEmpty)
        XCTAssertEqual(bare.subtitle, "Hier · Réveil 06:05")

        var pending = GarminHealthDay(date: "2026-12-18")
        pending.night = .notSynced
        XCTAssertTrue(NightRowBuilder(locale: Locale(identifier: "en_GB"), calendar: calendar, now: now).row(for: pending).isPending)
    }

    // MARK: - Day screen

    /// An invented day: slept 23:10 to 06:34 in a zone an hour ahead of UTC, off the wrist from 9 to 10.
    func detailAnswer(date: String = "2026-12-18", complete: Bool = false) -> [String: Any] {
        let start = moment("\(date)T00:00:00+01:00").timeIntervalSince1970
        let battery: [[Any]] = [(-3_000, 40), (0, 45), (23_640, 84), (32_400, 80), (36_000, 70), (37_000, 69)].map { [start + $0.0, $0.1] }
        return ["day": ["date": date, "night": "recorded", "day_complete": complete], "day_start_ts": start,
                "day_utc_offset_s": 3_600, "day_data_until_ts": start + 37_000,
                "sleep_stages": [["stage": "deep", "start_ts": start, "end_ts": start + 3_600],
                                 ["stage": "light", "start_ts": start - 3_000, "end_ts": start],
                                 ["stage": "unmeasurable", "start_ts": start + 3_600, "end_ts": start + 3_900],
                                 ["stage": "later", "start_ts": start + 3_900, "end_ts": start + 4_000]],
                "body_battery": battery, "hrv_ms": [[Any]]()]
    }

    func dayModel(_ day: GarminHealthDay, others: [GarminHealthDay] = [], detail: GarminHealthDetail? = nil,
                  activities: [HealthDayActivity] = [], now: String = "2026-12-18T20:00:00Z", fahrenheit: Bool = false) -> HealthDayModel {
        HealthDayBuilder(locale: Locale(identifier: "en_GB"), calendar: calendar, now: moment(now), fahrenheit: fahrenheit)
            .model(date: day.date, days: [day] + others, detail: detail, activities: activities)
    }

    func testDayNumbers() {
        var day = night("2026-12-18", wake: "2026-12-18T05:34:00Z", offset: 3_600)
        day.sleepStart = moment("2026-12-17T22:10:00Z").timeIntervalSince1970
        day.sleepScore = 82
        day.sleepQuality = "GOOD"
        day.rem = 6_240
        day.awake = 0
        day.nap = 0
        day.hrv = 46
        day.skinTemperatureDeviation = 0.5
        var before = GarminHealthDay(date: "2026-12-17")
        before.hrv = 40
        var tooOld = GarminHealthDay(date: "2026-11-20")
        tooOld.hrv = 200
        let model = dayModel(day, others: [before, tooOld])
        XCTAssertEqual(model.title, "Today")
        XCTAssertNotNil(model.note, "today still changes")
        XCTAssertEqual(model.night?.duration, "7h 24m")
        XCTAssertEqual(model.night?.times, "23:10 to 06:34")
        XCTAssertEqual(model.night?.score, "82")
        XCTAssertEqual(model.night?.scoreCaption, "Garmin · Good")
        XCTAssertEqual(model.night?.stageTimes.map(\.text), ["0h 00m", "1h 44m"], "0 awake is a value, deep and light are missing")
        XCTAssertNil(model.night?.nap)
        XCTAssertEqual(model.tiles.map(\.id), ["hrv", "skin"], "no tile without a value")
        XCTAssertEqual(model.tiles[0].detail, "28-day average 43 (2 values)")
        XCTAssertEqual(model.tiles[1].value, "+0.5")
        XCTAssertNil(model.battery, "offline: numbers without curves")
        XCTAssertEqual(dayModel(day, fahrenheit: true).tiles[1].value, "+0.9")
    }

    func testDayWithoutANight() {
        var day = GarminHealthDay(date: "2026-12-17")
        day.night = .noData
        day.steps = 4_000
        var model = dayModel(day)
        XCTAssertEqual(model.title, "Yesterday")
        XCTAssertNil(model.night)
        XCTAssertEqual(model.nightMessage, "No sleep recorded")
        XCTAssertNotNil(model.note, "not wholly sent")
        day.isComplete = true
        day.night = .notSynced
        model = dayModel(day)
        XCTAssertNil(model.note)
        XCTAssertEqual(model.nightMessage, "Last night isn't synced yet")
    }

    func testDayCurves() throws {
        let detail = try XCTUnwrap(GarminHealthDetail(answer: detailAnswer()))
        XCTAssertEqual(detail.stages.map(\.stage), [.light, .deep, .unmeasurable])
        var day = night("2026-12-18", wake: "2026-12-18T05:34:00Z", offset: 3_600)
        day.sleepStart = moment("2026-12-17T22:10:00Z").timeIntervalSince1970
        day.bodyBatteryAtWake = 84
        let run = HealthDayActivity(id: "run", name: "Lunch run", sport: .running, start: moment("2026-12-18T11:00:00Z").timeIntervalSince1970, duration: 2_400)
        let yesterday = HealthDayActivity(id: "ride", name: "Ride", sport: .cycling, start: moment("2026-12-17T10:00:00Z").timeIntervalSince1970, duration: 3_600)
        let model = dayModel(day, detail: detail, activities: [run, yesterday])
        XCTAssertEqual(model.night?.blocks.map(\.stage), [.light, .deep])
        let battery = try XCTUnwrap(model.battery)
        XCTAssertEqual(battery.points.map(\.piece), [0, 1, 2, 3, 4, 4], "no line where nothing was measured")
        XCTAssertEqual(battery.lonePoints.map(\.piece), [0, 1, 2, 3], "shown as dots")
        XCTAssertEqual(battery.last, "69 at 10:16")
        XCTAssertEqual(battery.wake?.label, "84 at wake")
        XCTAssertEqual(battery.activities.map(\.id), ["run"])
        XCTAssertEqual(battery.ticks.map(\.label), ["00:00", "06:00", "12:00", "18:00"])
        XCTAssertEqual(battery.start, moment("2026-12-17T22:10:00Z").timeIntervalSince1970)
        XCTAssertEqual(battery.end, moment("2026-12-18T23:00:00Z").timeIntervalSince1970)
    }

    func testDayInterval() throws {
        var zurich = Calendar(identifier: .gregorian)
        zurich.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Zurich"))
        let builder = HealthDayBuilder(locale: Locale(identifier: "en_GB"), calendar: zurich, now: moment("2026-12-18T20:00:00Z"))
        // Clocks go back: the day has 25 hours
        XCTAssertEqual(builder.interval(of: "2026-10-25", detail: nil)?.duration, 25 * 3_600)
        XCTAssertEqual(builder.interval(of: "2026-10-25", detail: nil)?.start, moment("2026-10-24T22:00:00Z"))
        let detail = try XCTUnwrap(GarminHealthDetail(answer: detailAnswer()))
        XCTAssertEqual(builder.interval(of: "2026-12-18", detail: detail)?.start, moment("2026-12-17T23:00:00Z"))
        zurich.timeZone = utc
        let elsewhere = HealthDayBuilder(locale: Locale(identifier: "en_GB"), calendar: zurich, now: moment("2026-12-18T20:00:00Z"))
        XCTAssertEqual(elsewhere.interval(of: "2026-12-18", detail: detail)?.start, moment("2026-12-17T23:00:00Z"), "the day of the watch")
    }

    // MARK: - Stats

    /// `nights` before 2026-12-18, all alike but what `change` does to the one so many days back.
    func history(_ nights: Int, change: (Int, inout GarminHealthDay) -> Void = { _, _ in }) -> [GarminHealthDay] {
        (0..<nights).map { back in
            var day = GarminHealthDay(date: GarminHealthDate.adding(-back, to: "2026-12-18")!)
            day.night = .recorded
            day.sleep = 25_200
            day.hrv = 50
            day.restingHR = 48
            change(back, &day)
            return day
        }
    }

    func stats(_ days: [GarminHealthDay], _ range: HealthStatsModel.Range = .fourWeeks) -> HealthStatsModel {
        HealthStatsBuilder(locale: Locale(identifier: "en_GB"), calendar: calendar, now: moment("2026-12-18T20:00:00Z"))
            .model(days: days, range: range)
    }

    func testStatsWithMissingNights() throws {
        let days = history(40) { back, day in
            if back == 0 { day = GarminHealthDay(date: day.date); day.night = .notSynced }
            if back == 5 { day = GarminHealthDay(date: day.date); day.night = .noData }
            if back == 1 { day.sleep = 25_200 + 26 * 60; day.hrv = 56 }
        }.filter { $0.date != "2026-12-10" }
        let model = stats(days)
        XCTAssertEqual(model.axis.days, 28)
        XCTAssertEqual(model.axis.ticks.map(\.label), ["21 Nov", "4 Dec", "18 Dec"])
        let sleep = try XCTUnwrap(model.sleep)
        XCTAssertEqual(sleep.bars.count, 25)
        XCTAssertFalse(sleep.bars.contains { $0.id == 19 || $0.id == 22 || $0.id == 27 }, "gaps, not zeros")
        XCTAssertEqual(sleep.headline, "7h 01m", "26 minutes more in one of 25 nights")
        XCTAssertEqual(sleep.caption, "Average, nights: 25, missing: 2", "last night isn't missing, only late")
        let hrv = try XCTUnwrap(model.trends.first)
        XCTAssertEqual(hrv.headline, "51 ms", "(56 + 4 x 50) / 5")
        XCTAssertEqual(hrv.caption, "7-day average, nights: 5. Dots are nights")
        XCTAssertEqual(hrv.dots.count, 25)
        XCTAssertEqual(Set(hrv.line.map(\.piece)).count, 1, "there are enough nights around each gap")
    }

    /// A tap on a chart leads to the day that is drawn there (#238).
    func testTheDaysOfTheChartsCanBeOpened() throws {
        let days = history(40) { back, day in
            if back == 5 { day = GarminHealthDay(date: day.date); day.night = .noData }
        }
        let model = stats(days)
        let nights = try XCTUnwrap(model.sleep).points
        XCTAssertEqual(nights.count, 27)
        XCTAssertEqual(nights.first?.id, "2026-11-21")
        XCTAssertEqual(nights.last?.id, "2026-12-18")
        XCTAssertEqual(nights.last?.value, "7h 00m")
        XCTAssertFalse(nights.contains { $0.id == "2026-12-13" }, "nothing drawn, nothing to open")
        XCTAssertEqual(nights.map(\.x), try XCTUnwrap(model.sleep).bars.map { Double($0.id) }, "where its bar is")
        let hrv = try XCTUnwrap(model.trends.first)
        XCTAssertEqual(hrv.points.map(\.id), nights.map(\.id))
        XCTAssertEqual(hrv.points.map(\.x), hrv.dots.map { Double($0.id) })
        let year = stats(days, .year)
        XCTAssertEqual(year.sleep?.points, [], "a bar is a week, not a day")
        XCTAssertEqual(year.trends.first?.points.last?.id, "2026-12-18", "its dots are still days")
    }

    func testStatsWithLittleHistory() throws {
        let model = stats(history(10), .year)
        XCTAssertEqual(model.axis.days, 14)
        XCTAssertEqual(model.sleep?.caption, "Average, nights: 10. Each bar is the average of a week", "nothing was missed before the first night")
        XCTAssertEqual(model.sleep?.bars.map(\.length), [7, 7])
        let hrv = try XCTUnwrap(model.trends.first)
        XCTAssertEqual(hrv.dots.map(\.id), Array(4..<14))
        XCTAssertEqual(hrv.line.map(\.id), Array(6..<14), "no average of one or two nights")
        XCTAssertLessThan(hrv.low, hrv.high)
        XCTAssertTrue(stats([]).isEmpty)
    }

    func testStatsOverAYear() {
        let model = stats(history(500), .year)
        XCTAssertEqual(model.axis.days, 364)
        XCTAssertEqual(model.sleep?.bars.count, 52)
        XCTAssertEqual(stats(history(500), .threeMonths).sleep?.bars.count, 91)
        XCTAssertEqual(model.trends.last?.headline, "48 bpm")
    }

    func testStatsAfterAWeekWithoutTheWatch() throws {
        let model = stats(history(30).filter { $0.date < "2026-12-11" })
        let hrv = try XCTUnwrap(model.trends.first)
        XCTAssertNil(hrv.headline)
        XCTAssertEqual(hrv.caption, "Fewer than 3 values in the last 7 days")

        // One or two nights aren't an average on top either, three are
        let two = try XCTUnwrap(stats(history(30).filter { $0.date < "2026-12-11" || $0.date > "2026-12-16" }).trends.first)
        XCTAssertNil(two.headline)
        XCTAssertEqual(two.caption, "Fewer than 3 values in the last 7 days")
        let three = try XCTUnwrap(stats(history(30).filter { $0.date < "2026-12-11" || $0.date > "2026-12-15" }).trends.first)
        XCTAssertEqual(three.headline, "50 ms")
    }

    // MARK: - Usual range (issue #209)

    func usual(_ days: [GarminHealthDay], count: Int = 28) -> GarminHealthUsual {
        GarminHealthUsual(\.restingHR, of: days, count: count, endingWith: "2026-12-18", scale: .linear)
    }

    /// Worked out by hand: 30 values each side of the middle, so a deviation of the distance x sqrt(60/59).
    func testUsualRange() throws {
        let days = history(67) { back, day in
            day.restingHR = back < 7 ? 53 : back % 2 == 0 ? 48 : 52
            day.hrv = back < 7 ? (back == 0 ? 72 : 36) : back % 2 == 0 ? 40 : 62.5
        }
        let hr = usual(days)
        let range = try XCTUnwrap(hr.range(at: 27))
        XCTAssertEqual(range.low, 48.48734, accuracy: 1e-5, "50 - 0.75 x 2 x sqrt(60/59)")
        XCTAssertEqual(range.high, 51.51266, accuracy: 1e-5)
        XCTAssertEqual(range.count, 60, "the last 7 days aren't in it")
        XCTAssertFalse(range.isProvisional)
        XCTAssertEqual(hr.average(at: 27), .init(value: 53, count: 7))

        let hrv = GarminHealthUsual(\.hrv, of: days, count: 28, endingWith: "2026-12-18", scale: .logarithmic)
        let nights = try XCTUnwrap(hrv.range(at: 27))
        XCTAssertEqual(nights.low, 42.2352, accuracy: 1e-3, "50 is the middle of 40 and 62.5 on the logarithm")
        XCTAssertEqual(nights.high, 59.1924, accuracy: 1e-3)
        XCTAssertEqual(try XCTUnwrap(hrv.average(at: 27)).value, 39.7472, accuracy: 1e-3, "36 x 2^(1/7), the plain average is 41.1")

        let trends = stats(days).trends
        XCTAssertEqual(trends.first?.usual, "Below your usual range (42–59 ms)")
        XCTAssertEqual(trends.last?.usual, "Above your usual range (48–52 bpm)")
    }

    func testUsualRangeNeedsEnoughValues() throws {
        XCTAssertNil(usual(history(27)).range(at: 27), "20 values before the last week")
        XCTAssertNil(stats(history(27)).trends.first?.usual)
        XCTAssertTrue(stats(history(27)).trends.allSatisfy { $0.band.isEmpty })
        let least = try XCTUnwrap(usual(history(28)).range(at: 27))
        XCTAssertEqual(least.count, 21)
        XCTAssertTrue(least.isProvisional)
        XCTAssertEqual(stats(history(28)).trends.last?.usual, "Within your usual range (48–49 bpm). Provisional, from 21 values")
        XCTAssertEqual(usual(history(66)).range(at: 27)?.isProvisional, true, "59 days")
        XCTAssertEqual(usual(history(67)).range(at: 27)?.isProvisional, false, "60 days")

        // Nights without the watch aren't zeros, and don't make a long history provisional
        let gaps = try XCTUnwrap(usual(history(90) { back, day in
            if back % 3 == 0 { day.restingHR = nil }
        }).range(at: 27))
        XCTAssertEqual(gaps.count, 40)
        XCTAssertFalse(gaps.isProvisional)
        XCTAssertEqual((gaps.low + gaps.high) / 2, 48, accuracy: 1e-9)
    }

    func testFlatSeriesHasARange() throws {
        let range = try XCTUnwrap(usual(history(80)).range(at: 27))
        XCTAssertEqual(range.low, 47.5)
        XCTAssertEqual(range.high, 48.5)
        XCTAssertEqual(GarminHealthUsual.position(of: 48, in: range), .within)
        XCTAssertEqual(GarminHealthUsual.position(of: 50, in: range), .above)
        XCTAssertEqual(GarminHealthUsual.position(of: 47, in: range), .below)
        XCTAssertEqual(stats(history(80)).trends.first?.usual, "Within your usual range (50–51 ms)")
    }

    /// Each date is read against the 60 days before it, whatever came later and whatever is shown.
    func testUsualRangeMoves() throws {
        let days = history(300) { back, day in day.restingHR = back < 100 ? 60 : 48 }
        let long = usual(days, count: 250)
        XCTAssertEqual(try XCTUnwrap(long.range(at: 249)).high, 60.5)
        XCTAssertEqual(try XCTUnwrap(long.range(at: 100)).high, 48.5)
        for back in [0, 20, 90] {
            XCTAssertEqual(long.range(at: 249 - back), usual(days, count: 100).range(at: 99 - back), "same with fewer days shown")
        }
    }

    // MARK: - With the Performance graph

    func testTrendsOverTheDatesOfAnotherGraph() throws {
        let builder = HealthStatsBuilder(locale: Locale(identifier: "en_GB"), calendar: calendar, now: moment("2026-12-18T20:00:00Z"))
        let start = moment("2026-06-18T00:00:00Z")
        let model = try XCTUnwrap(builder.trends(days: history(40), from: start))
        XCTAssertEqual(model.axis.days, 184, "18 June to 18 December, not only the days with health")
        XCTAssertNil(model.sleep)
        XCTAssertEqual(model.trends.map(\.kind), [.hrv, .restingHR])
        XCTAssertEqual(model.trends.first?.dots.map(\.id), Array(144..<184))
        XCTAssertEqual(model.trends.first?.band.map(\.id), Array(171..<184))
        XCTAssertNil(builder.trends(days: [], from: start), "off, or not offered")
        XCTAssertNil(builder.trends(days: history(3), from: moment("2026-12-18T00:00:00Z")), "a graph of one day")
        let withoutHRV = history(40) { _, day in day.hrv = nil }
        XCTAssertEqual(builder.trends(days: withoutHRV, from: start)?.trends.map(\.kind), [.restingHR])
        let old = history(40).filter { $0.date < "2026-12-01" }
        XCTAssertNil(builder.trends(days: old, from: moment("2026-12-02T00:00:00Z")), "nothing in these dates")
    }

    // MARK: - Calendar

    func testHealthIsOnlyOfferedWithData() {
        final class Source { var days: [GarminHealthDay] = [] }
        let source = Source()
        let store = HealthStatsStore(days: { source.days })
        store.show(true)
        XCTAssertFalse(store.isShown)
        source.days = history(3)
        store.rebuild()
        XCTAssertTrue(store.isShown)
        XCTAssertNotNil(store.model)
        source.days = []
        store.rebuild()
        XCTAssertFalse(store.isShown, "another profile: back to its sports")
        XCTAssertNil(store.model)
    }

    /// The calendar has the night of the selected day, and its dots don't know about it.
    func testCalendarNight() throws {
        let db = FMDatabase(path: nil)
        XCTAssertTrue(db.open())
        defer { db.close() }
        GCActivitiesOrganizer.ensureDbStructure(db)
        let organizer = GCActivitiesOrganizer(testModeWithDb: db)
        var day = night("2026-12-18", wake: "2026-12-18T06:48:00Z")
        day.steps = 1
        var empty = GarminHealthDay(date: "2026-12-17")
        empty.night = .noData
        let store = CalendarStore(organizer: organizer, now: moment("2026-12-18T12:00:00Z"), health: { [day, empty] })
        store.rebuild()
        XCTAssertEqual(store.night?.date, "2026-12-18")
        XCTAssertTrue(store.markers.isEmpty)
        store.select(day: moment("2026-12-17T12:00:00Z"))
        XCTAssertNil(store.night)
        store.select(day: moment("2026-12-18T12:00:00Z"))
        store.selectType(GC_TYPE_RUNNING)
        XCTAssertNil(store.night, "not while a sport is chosen")
    }

    // MARK: - Kept days

    func testKeptDetail() async throws {
        let phone = Phone(GarminHealth.Login(path: path, userId: 1, tokenId: 11))
        let health = makeHealth(phone)
        serve([(200, answer(days: [["date": "2026-12-18"]], reset: true)), (200, detailAnswer(complete: true)), (503, [:])])
        await health.sync()
        let none = await health.keptDetail("2026-12-18")
        XCTAssertNil(none)
        let fetched = await health.fetchDetail("2026-12-18")
        XCTAssertEqual(fetched?.bodyBattery.count, 6)
        let kept = await health.keptDetail("2026-12-18")
        XCTAssertEqual(kept, fetched)
        let failed = await health.fetchDetail("2026-12-17")
        XCTAssertNil(failed)

        phone.login = GarminHealth.Login(path: path, userId: 2, tokenId: 12)
        let others = await health.keptDetail("2026-12-18")
        XCTAssertNil(others, "another user")
        phone.login = GarminHealth.Login(path: path, userId: 1, tokenId: 11)

        // The day changed: its curves are asked again
        serve([(200, answer(days: [["date": "2026-12-18", "steps": 10]], cursor: "c2"))])
        await health.sync()
        let stale = await health.keptDetail("2026-12-18")
        XCTAssertNil(stale)
    }

    func testOnlyTheLastOpenedDaysAreKept() throws {
        let database = GarminHealthDatabase(path: path)
        try database.store(try page(answer(days: [], reset: true)), userId: 1)
        let dates = (0...GarminHealthDatabase.keptDetails).compactMap { GarminHealthDate.adding($0, to: "2026-10-01") }
        for date in dates {
            let data = try JSONSerialization.data(withJSONObject: detailAnswer(date: date))
            try database.store(detail: String(decoding: data, as: UTF8.self), date: date, userId: 1)
        }
        XCTAssertNil(try database.detail(dates[0], userId: 1))
        XCTAssertNotNil(try database.detail(dates[1], userId: 1))
        XCTAssertNotNil(try database.detail(try XCTUnwrap(dates.last), userId: 1))
    }

    /// The setting is only there with something to show or hide.
    func testSettingsRow() {
        func rows(_ healthData: Bool) -> [SettingsRow] {
            SettingsModel.sections(debugMode: false, healthData: healthData).flatMap(\.rows)
        }
        XCTAssertFalse(rows(false).contains(.nightRows))
        XCTAssertTrue(rows(true).contains(.nightRows))
        XCTAssertEqual(SettingsModel.toggle(.nightRows), .nightRows)
    }

    // MARK: - UI test fixture

    func testInventedNightsInstall() throws {
        try GCTestShowcaseFixture.skipWithoutSourceTree()
        let file = GCTestShowcaseFixture.repo.appendingPathComponent("ConnectStatsUITests/fixtures/health/nights.json")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try UITestFixture.installHealth(from: file, into: folder, now: moment("2027-03-02T12:00:00Z"), timeZone: utc)
        let days = try GarminHealthDatabase(path: folder.appendingPathComponent("health_activities.db").path).days(userId: 0)
        XCTAssertEqual(days.first?.date, "2027-03-02")
        XCTAssertGreaterThan(days.count, 40)
        let detail = try GarminHealthDatabase(path: folder.appendingPathComponent("health_activities.db").path).detail("2027-03-02", userId: 0)
        XCTAssertGreaterThan(detail?.bodyBattery.count ?? 0, 100)
        XCTAssertGreaterThan(detail?.stages.count ?? 0, 10)
        for day in days {
            let wake = Date(timeIntervalSince1970: try XCTUnwrap(day.sleepEnd))
            XCTAssertEqual(GarminHealthDate.string(wake, in: TimeZone(secondsFromGMT: 39_600)!), day.date)
        }
    }
}
