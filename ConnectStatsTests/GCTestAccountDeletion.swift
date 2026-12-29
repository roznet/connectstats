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
@testable import ConnectStats
import RZUtils

/// Deleting the account from the app (issue #187): the server's answers, an answer that is lost, the phone's
/// own copy, and signing in again after it. Every value is invented.
@MainActor
class GCTestAccountDeletion: XCTestCase {
    private let tokenId: UInt = 987654323
    private let userId = 789
    private let ints = [CONFIG_CONNECTSTATS_TOKEN_ID, CONFIG_CONNECTSTATS_USER_ID, "config_connectstats_deletion_offered",
                        "config_connectstats_deletion_asked", "config_connectstats_data_user_id", "config_connectstats_earlier_activity_id"]
    private var savedInts: [String: Int] = [:]
    private var savedNotice = ""
    private var savedDownload = false
    private var savedCompleted: [(gcService, Bool, Int)] = []
    /// Answers by endpoint; no entry: 404 without a body, as a server without the feature
    private var answers: [String: (Int, String)] = [:]
    private var failure: URLError.Code?
    private var databases: [String] = []

    override func setUp() async throws {
        let profile = GCAppGlobal.profile()
        for key in ints { savedInts[key] = profile.configGetInt(key, defaultValue: 0) }
        savedNotice = profile.configGet("config_connectstats_deletion_notice", defaultValue: "") ?? ""
        savedDownload = profile.configGetBool(CONFIG_CONNECTSTATS_ENABLE, defaultValue: false)
        savedCompleted = [gcService.connectStats, gcService.strava].map { ($0, profile.serviceCompletedFull($0), profile.serviceCursor($0)) }
        for key in ints { profile.configSet(key, intVal: 0) }
        profile.configSet("config_connectstats_deletion_notice", stringVal: "")
        profile.configSet(CONFIG_CONNECTSTATS_ENABLE, boolVal: true)
        profile.configSet(CONFIG_CONNECTSTATS_TOKEN_ID, intVal: Int(tokenId))
        profile.configSet(CONFIG_CONNECTSTATS_USER_ID, intVal: userId)
        GCAccountDeletion.sending = false
        GCTestMockServer.reset { [unowned self] request in
            let endpoint = request.url!.lastPathComponent
            if let failure = self.failure, endpoint == "delete_account" || self.answers[endpoint] == nil {
                return (0, nil, URLError(failure))
            }
            let (status, body) = self.answers[endpoint] ?? (404, "")
            return (status, Data(body.utf8), nil)
        }
    }

    override func tearDown() async throws {
        let profile = GCAppGlobal.profile()
        for (service, completed, cursor) in savedCompleted {
            profile.serviceCompletedFull(service, set: completed)
            profile.serviceCursor(service, set: cursor)
        }
        for (key, value) in savedInts { profile.configSet(key, intVal: value) }
        profile.configSet("config_connectstats_deletion_notice", stringVal: savedNotice)
        profile.configSet(CONFIG_CONNECTSTATS_ENABLE, boolVal: savedDownload)
        GCTestMockServer.reset { _ in (500, nil, nil) }
        for name in databases { RZFileOrganizer.removeEditableFile(name) }
    }

    private var client: AccountDeletionClient {
        AccountDeletionClient(baseUrl: "https://example.test/prod/api/connectstats", tokenId: tokenId, signed: { path, parameters in
            var request = URLRequest(url: URL(string: path + "?" + (parameters.map { "token_id=\($0["token_id"] ?? "")" } ?? ""))!)
            request.setValue("Bearer test", forHTTPHeaderField: "Authorization")
            return request
        }, session: GCTestMockServer.session())
    }

    private func store(auth: ClaudeAuthentication.Result = .ok, organizer: GCActivitiesOrganizer? = nil) -> DeleteAccountStore {
        let client = self.client
        return DeleteAccountStore(client: { client }, authenticate: { _ in auth }, organizer: { organizer ?? GCAppGlobal.organizer() })
    }

    private var isSignedIn: Bool { ClaudeAccessStatus.currentTokenId == tokenId }
    private var downloads: Bool { GCAppGlobal.profile().configGetBool(CONFIG_CONNECTSTATS_ENABLE, defaultValue: false) }
    private var asked: Bool { GCAccountDeletion.mayHaveBeenAccepted(tokenId: tokenId) }

    private func assertNothingChanged(_ store: DeleteAccountStore, _ message: DeleteAccountStore.Message, line: UInt = #line) {
        XCTAssertNil(store.done, line: line)
        XCTAssertEqual(store.message, message, line: line)
        XCTAssertTrue(isSignedIn, "the phone signs out only once the server has accepted", line: line)
        XCTAssertTrue(downloads, line: line)
        XCTAssertNil(GCAccountDeletion.notice, line: line)
        XCTAssertFalse(store.busy, line: line)
        XCTAssertFalse(GCAccountDeletion.sending, line: line)
    }

    // MARK: - Offered

    func testOnlyWhenTheServerOffersIt() {
        GCAccountDeletion.record(answer: ["cs_user_id": userId], tokenId: tokenId, userId: UInt(userId))
        XCTAssertFalse(GCAccountDeletion.isOffered, "a server without the feature")
        GCAccountDeletion.record(answer: ["account_deletion": "later"], tokenId: tokenId, userId: UInt(userId))
        XCTAssertFalse(GCAccountDeletion.isOffered)
        GCAccountDeletion.record(answer: ["account_deletion": "available"], tokenId: tokenId + 1, userId: 1)
        XCTAssertFalse(GCAccountDeletion.isOffered, "the answer to another login")
        GCAccountDeletion.record(answer: ["account_deletion": "available"], tokenId: tokenId, userId: UInt(userId))
        XCTAssertTrue(GCAccountDeletion.isOffered)
        GCAppGlobal.profile().configSet(CONFIG_CONNECTSTATS_TOKEN_ID, intVal: Int(tokenId) + 1)
        XCTAssertFalse(GCAccountDeletion.isOffered, "another login knows nothing")
    }

    // MARK: - The server's answers

    func testAccepted() async throws {
        answers["delete_account"] = (200, #"{"state": "deleting", "garmin": "automatic"}"#)
        let store = store()
        await store.askToDelete()
        XCTAssertTrue(store.confirming)
        XCTAssertEqual(GCTestMockServer.requests.count, 0, "nothing is sent before the last confirmation")
        await store.delete()

        XCTAssertEqual(store.done, .automatic)
        XCTAssertFalse(isSignedIn)
        XCTAssertFalse(downloads, "or the next refresh opens Garmin's page, which makes a new account")
        XCTAssertFalse(asked)
        XCTAssertEqual(GCAccountDeletion.notice, .automatic)
        XCTAssertEqual(GCTestMockServer.requests.map { $0.url!.lastPathComponent }, ["delete_account"], "no mcp_logout")
        let request = try XCTUnwrap(GCTestMockServer.requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://example.test/prod/api/connectstats/delete_account", "an OAuth 1.0 signature covers the address without a query")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test")
        XCTAssertEqual(GCTestMockServer.bodies.first, "token_id=\(tokenId)&confirm=delete")
    }

    func testTheUserFinishesAtGarmin() async {
        answers["delete_account"] = (200, #"{"state": "deleting", "garmin": "by_user"}"#)
        let store = store()
        await store.delete()
        XCTAssertEqual(store.done, .byUser)
        XCTAssertEqual(GCAccountDeletion.notice, .byUser)
    }

    func testRefusedOrNotSent() async {
        let store = store()
        answers["delete_account"] = (503, #"{"error": "database"}"#)
        await store.delete()
        assertNothingChanged(store, .notAccepted)
        XCTAssertFalse(asked)

        answers["delete_account"] = nil
        await store.delete()
        assertNothingChanged(store, .notAllowed)

        failure = .notConnectedToInternet
        await store.delete()
        assertNothingChanged(store, .notAccepted)
        XCTAssertFalse(asked)

        // The same screen can try again
        failure = nil
        answers["delete_account"] = (200, #"{"state": "deleting", "garmin": "automatic"}"#)
        await store.delete()
        XCTAssertEqual(store.done, .automatic)
        XCTAssertNil(store.message)
    }

    func testSignedOutElsewhereIsNotADeletion() async {
        answers["delete_account"] = (401, "")
        let store = store()
        await store.delete()
        assertNothingChanged(store, .signedOut)
        XCTAssertFalse(asked)
    }

    func testCancelledAndNoPasscode() async {
        let cancelled = store(auth: .cancelled)
        await cancelled.askToDelete()
        XCTAssertFalse(cancelled.confirming)
        let open = store(auth: .notAvailable)
        await open.askToDelete()
        XCTAssertTrue(open.confirming, "a phone without a passcode can delete too")
    }

    // MARK: - The answer is lost

    func testLostAnswerFoundOutAtOnce() async {
        failure = .networkConnectionLost
        answers["validateuser"] = (401, "")
        let store = store()
        await store.delete()
        XCTAssertEqual(store.done, .unknown, "the login has ended: it was accepted")
        XCTAssertFalse(isSignedIn)
        XCTAssertFalse(downloads)
    }

    func testLostRequest() async {
        failure = .timedOut
        answers["validateuser"] = (200, #"{"cs_user_id": 789}"#)
        let store = store()
        await store.delete()
        assertNothingChanged(store, .notAccepted)
        XCTAssertTrue(asked, "it may still be on its way")
        GCAccountDeletion.record(answer: ["cs_user_id": userId], tokenId: tokenId, userId: UInt(userId))
        XCTAssertFalse(asked, "a later refresh still works with this login: it never arrived")
    }

    func testLostAnswerFoundOutLater() async {
        failure = .timedOut
        let first = store()
        await first.delete()
        assertNothingChanged(first, .unknown)
        XCTAssertTrue(asked)

        // Asked again: only now the 401 tells
        failure = nil
        answers["delete_account"] = (401, "")
        await first.delete()
        XCTAssertEqual(first.done, .unknown)
        XCTAssertFalse(isSignedIn)
    }

    func testLostAnswerFoundOutByARefresh() async {
        GCAccountDeletion.loginRefused(tokenId: tokenId)
        XCTAssertNil(GCAccountDeletion.notice, "nothing was asked: a 401 as any other")
        failure = .timedOut
        await store().delete()
        GCAccountDeletion.loginRefused(tokenId: tokenId)
        XCTAssertEqual(GCAccountDeletion.notice, .unknown)
        XCTAssertFalse(downloads)
    }

    // MARK: - The phone's copy

    private func run(_ id: String, hour: Double) -> GCActivity {
        let act = GCActivity()
        act.activityId = id
        act.activityName = id
        act.location = ""
        act.date = Date(timeIntervalSince1970: 1_796_000_000 + hour * 3600)
        act.changeActivityType(GCActivityType.running())
        let distance = GCField(for: .sumDistance, andActivityType: act.activityType)!
        let duration = GCField(for: .sumDuration, andActivityType: act.activityType)!
        act.updateSummaryData([
            distance: GCActivitySummaryValue(for: distance, value: GCNumberWithUnit(unit: GCUnit.meter(), andValue: 5000)),
            duration: GCActivitySummaryValue(for: duration, value: GCNumberWithUnit(unit: GCUnit.second(), andValue: 1800)),
        ])
        return act
    }

    private func organizer(_ name: String, _ activities: [(String, Double)]) -> GCActivitiesOrganizer {
        databases.append(name)
        RZFileOrganizer.removeEditableFile(name)
        let db = FMDatabase(path: RZFileOrganizer.writeableFilePath(name))
        db.open()
        GCActivitiesOrganizer.ensureDbStructure(db)
        let organizer = GCActivitiesOrganizer(testModeWithDb: db)
        for (id, hour) in activities { organizer.registerActivity(run(id, hour: hour), forActivityId: id) }
        return organizer
    }

    private func ids(_ organizer: GCActivitiesOrganizer) -> Set<String> {
        Set(organizer.activities.compactMap(\.activityId))
    }

    func testPhoneCopyKeptOrRemoved() async {
        answers["delete_account"] = (200, #"{"state": "deleting", "garmin": "automatic"}"#)
        let all: [(String, Double)] = [("__connectstats__10", 0), ("__connectstats__11", 24), ("__strava__5", 48), ("__healthkit__7", 72), ("12345", 96)]
        let organizer = organizer("test_account_deletion.db", all)
        XCTAssertEqual(organizer.countOfActivities(), 5)

        let keeping = store(organizer: organizer)
        await keeping.delete()
        XCTAssertFalse(keeping.removedFromPhone)
        XCTAssertEqual(ids(organizer), Set(all.map(\.0)))

        GCAppGlobal.profile().configSet(CONFIG_CONNECTSTATS_TOKEN_ID, intVal: Int(tokenId))
        let removing = store(organizer: organizer)
        removing.removeFromPhone = true
        await removing.delete()
        XCTAssertTrue(removing.removedFromPhone)
        XCTAssertEqual(ids(organizer), ["__strava__5", "__healthkit__7", "12345"], "the ones of the other services stay")
    }

    func testStravaCopiesHiddenByRemovedOnesComeBack() {
        let organizer = organizer("test_account_deletion_strava.db", [("__connectstats__10", 0), ("__strava__5", 0.01)])
        XCTAssertEqual(ids(organizer), ["__connectstats__10"], "the same run from Strava is a duplicate")
        GCAppGlobal.profile().serviceCompletedFull(gcService.strava, set: true)
        GCAccountDeletion.removeActivities(from: organizer)
        XCTAssertEqual(ids(organizer), [])
        XCTAssertFalse(GCAppGlobal.profile().serviceCompletedFull(gcService.strava), "Strava's list is read again")
        XCTAssertTrue(organizer.registerActivity(run("__strava__5", hour: 0.01), forActivityId: "__strava__5"))
    }

    // MARK: - Signing in again

    func testSameUserKeepsTheCursor() {
        let profile = GCAppGlobal.profile()
        GCAccountDeletion.record(answer: [:], tokenId: tokenId, userId: UInt(userId))
        profile.serviceCompletedFull(gcService.connectStats, set: true)
        profile.serviceCursor(gcService.connectStats, set: 50)
        GCAccountDeletion.signedIn(userId: UInt(userId))
        XCTAssertEqual(profile.serviceCursor(gcService.connectStats), 50)

        GCAccountDeletion.setNotice(.automatic)
        GCAccountDeletion.signedIn(userId: UInt(userId) + 1)
        XCTAssertEqual(profile.serviceCursor(gcService.connectStats), 0, "a new account is read from the start")
        XCTAssertFalse(profile.serviceCompletedFull(gcService.connectStats))
        XCTAssertNil(GCAccountDeletion.notice)
    }

    /// Updated, then signed out before any answer of the server
    func testUserIsRememberedBySigningOut() {
        let profile = GCAppGlobal.profile()
        profile.serviceCursor(gcService.connectStats, set: 50)
        GCConnectStatsRequest.signout()
        GCAccountDeletion.signedIn(userId: UInt(userId) + 1)
        XCTAssertEqual(profile.serviceCursor(gcService.connectStats), 0)
    }

    /// The new account has the same runs with new ids, and not the ones Garmin didn't send again
    func testNewAccountBesideKeptActivities() {
        let kept: [(String, Double)] = [("__connectstats__10", 0), ("__connectstats__11", 24), ("__connectstats__12", 48)]
        func sync(_ organizer: GCActivitiesOrganizer, earlier: Int) {
            let page = [run("__connectstats__101", hour: 48), run("__connectstats__100", hour: 0)]
            let register = GCActivitiesOrganizerListRegister(for: page, from: GCService(gcService.connectStats), isFirst: true)
            register.loadTracks = 0
            register.earlierActivityId = earlier
            register.add(to: organizer)
        }
        let organizer = organizer("test_account_deletion_again.db", kept)
        XCTAssertEqual(GCConnectStatsRequestSearch.cursorSeed(for: organizer), 12)
        sync(organizer, earlier: 12)
        XCTAssertEqual(ids(organizer), Set(kept.map(\.0)), "no duplicates, and the run the server doesn't have stays")

        let without = self.organizer("test_account_deletion_without.db", kept)
        sync(without, earlier: 0)
        XCTAssertFalse(ids(without).contains("__connectstats__11"), "what the check would do otherwise")
    }

    func testStillDeletingIsSaid() {
        XCTAssertTrue(GCAccountDeletion.isStillDeleting(GCGarminOAuth2LoginError.serverRejected(statusCode: 409) as NSError))
        XCTAssertFalse(GCAccountDeletion.isStillDeleting(GCGarminOAuth2LoginError.serverRejected(statusCode: 503)))
        XCTAssertFalse(GCAccountDeletion.isStillDeleting(nil))
    }

    // MARK: - Texts

    func testTextsInAllLanguages() throws {
        let english = L10n.bundle(for: Locale(identifier: "en")), french = L10n.bundle(for: Locale(identifier: "fr"))
        let path = try XCTUnwrap(english.path(forResource: "Localizable", ofType: "strings"))
        let keys = try XCTUnwrap(NSDictionary(contentsOfFile: path) as? [String: String]).keys.filter { $0.hasPrefix("ui.deleteaccount.") }
        XCTAssertGreaterThan(keys.count, 20)
        for key in keys {
            let text = L10n.string(key, bundle: french)
            XCTAssertNotEqual(text, key, "\(key) in French")
            XCTAssertNotEqual(text, L10n.string(key, bundle: english), "\(key) in French")
        }
        for message in [DeleteAccountStore.Message.notAccepted, .unknown, .signedOut, .notAllowed] {
            XCTAssertTrue(keys.contains(message.key), message.key)
        }
        for bundle in [english, french] {
            XCTAssertTrue(DeleteAccountScreen.doneText(.byUser, bundle: bundle).contains("Garmin Connect"))
            XCTAssertFalse(DeleteAccountScreen.doneText(.automatic, bundle: bundle).contains("Garmin Connect"))
        }
    }
}
