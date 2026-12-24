//  MIT License
//
//  Created on 22/12/2026 for ConnectStats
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

/// Connect Claude (issue #177): the server's answers, pairing, and logging out.
@MainActor
class GCTestConnectClaude: XCTestCase {
    private let tokenId: UInt = 987654322
    private let serverToken = "test-server-token"
    private var saved: [String: Int] = [:]
    private var savedStatus = ""
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    /// Answers by endpoint; no entry: 404 without a body, as a server without the feature
    private var answers: [String: (Int, String)] = [:]
    private var noNetwork = false
    /// What Face ID was asked for
    private var reasons: [String] = []

    override func setUp() async throws {
        let profile = GCAppGlobal.profile()
        for key in [CONFIG_CONNECTSTATS_TOKEN_ID, CONFIG_CONNECTSTATS_USER_ID] {
            saved[key] = profile.configGetInt(key, defaultValue: 0)
        }
        savedStatus = profile.configGet("config_connectstats_claude_access", defaultValue: "") ?? ""
        signIn()
        GCTestMockServer.reset { [unowned self] request in
            if self.noNetwork {
                return (0, nil, URLError(.notConnectedToInternet))
            }
            let (status, body) = self.answers[request.url!.lastPathComponent] ?? (404, "")
            return (status, Data(body.utf8), nil)
        }
    }

    override func tearDown() async throws {
        GCConnectStatsRequest.signout()
        let profile = GCAppGlobal.profile()
        for (key, value) in saved {
            profile.configSet(key, intVal: value)
        }
        profile.configSet("config_connectstats_claude_access", stringVal: savedStatus)
        GCTestMockServer.reset { _ in (500, nil, nil) }
    }

    private func signIn(oauth2: Bool = true) {
        let profile = GCAppGlobal.profile()
        profile.configSet(CONFIG_CONNECTSTATS_TOKEN_ID, intVal: Int(tokenId))
        profile.configSet(CONFIG_CONNECTSTATS_USER_ID, intVal: 1)
        let keychain = GCAppPasswordManager(forService: "ConnectStatsServerToken", andUsername: String(tokenId))
        if oauth2 { keychain.savePassword(serverToken) } else { keychain.clearPassword() }
    }

    private var client: ClaudeAccessClient {
        ClaudeAccessClient(baseUrl: "https://example.test/prod/api/connectstats", tokenId: tokenId, serverToken: serverToken,
                           session: GCTestMockServer.session())
    }

    private func store(auth: ClaudeAuthentication.Result = .ok) -> ConnectClaudeStore {
        let client = self.client
        return ConnectClaudeStore(client: { client }, authenticate: { [unowned self] in self.reasons.append($0); return auth }, now: { [unowned self] in self.clock })
    }

    private func requests(_ endpoint: String) -> [String] {
        zip(GCTestMockServer.requests, GCTestMockServer.bodies).filter { $0.0.url?.lastPathComponent == endpoint }.map(\.1)
    }

    private func status(_ json: String) throws -> ClaudeAccessStatus {
        let answer = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        return ClaudeAccessStatus(answer: answer, tokenId: tokenId)
    }

    private let start = #"{"pairing_id": 42, "code": "K7QF-2MXR", "expires_in": 180, "address": "https://mcp.example.test/mcp"}"#
    private let typed = #"{"pairing_id": 42, "state": "typed", "scopes": ["activities:read"], "expires_in": 113, "client": "Claude", "browser": "Chrome on a Mac", "returns_to": "claude.ai"}"#
    private let available = #"{"cs_user_id": 1, "mcp": {"status": "available", "scopes": ["activities:read"], "connections": 0}}"#

    private func startedStore(auth: ClaudeAuthentication.Result = .ok) async -> ConnectClaudeStore {
        answers["validateuser"] = (200, available)
        answers["mcp_state"] = (200, #"{"state": "none"}"#)
        answers["mcp_connections"] = (200, #"{"connections": []}"#)
        answers["mcp_start"] = (200, start)
        let store = store(auth: auth)
        await store.load()
        await store.start()
        return store
    }

    // MARK: - Availability

    func testStatusFromServer() throws {
        XCTAssertEqual(try status(#"{"cs_user_id": 1}"#).kind, .unavailable, "a server without the feature")
        XCTAssertEqual(try status(#"{"mcp": null}"#).kind, .unavailable)
        XCTAssertEqual(try status(#"{"mcp": "available"}"#).kind, .unavailable)
        XCTAssertEqual(try status(#"{"mcp": {"status": "later"}}"#).kind, .unavailable)
        XCTAssertEqual(try status(#"{"mcp": {"status": "login_needed"}}"#).kind, .loginNeeded)

        let full = try status(#"{"mcp": {"status": "available", "scopes": ["activities:read", "new:read", 3], "connections": 1, "x": 1}}"#)
        XCTAssertEqual(full.offeredScopes, [.activities], "a permission the app can't describe isn't offered")
        XCTAssertTrue(full.mayHaveConnections)
        XCTAssertFalse(try status(available).mayHaveConnections)

        let bare = try status(#"{"mcp": {"status": "available"}}"#)
        XCTAssertEqual(bare.offeredScopes, [])
        XCTAssertTrue(bare.mayHaveConnections, "not told: there may be some")
    }

    func testStatusIsForOneLogin() throws {
        try status(#"{"mcp": {"status": "available", "scopes": ["activities:read"], "connections": 2}}"#).save()
        XCTAssertEqual(ClaudeAccessStatus.current.connections, 2)
        // The field is gone: nothing to offer, but the connections stay in reach
        let gone = try status("{}").keepingConnections(of: .current)
        XCTAssertEqual(gone.connections, 2)
        XCTAssertEqual(gone.offeredScopes, [])
        GCAppGlobal.profile().configSet(CONFIG_CONNECTSTATS_TOKEN_ID, intVal: Int(tokenId) + 1)
        XCTAssertEqual(ClaudeAccessStatus.current, ClaudeAccessStatus(), "another login knows nothing")
    }

    func testErrors() {
        XCTAssertEqual(ClaudeAccessError(statusCode: 401, answer: nil), .signedOut)
        XCTAssertEqual(ClaudeAccessError(statusCode: 403, answer: ["error": "login_needed"]), .loginNeeded)
        XCTAssertEqual(ClaudeAccessError(statusCode: 409, answer: ["error": "too_late"]), .tooLate)
        XCTAssertEqual(ClaudeAccessError(statusCode: 503, answer: ["error": "database"]), .unavailable)
        XCTAssertEqual(ClaudeAccessError(statusCode: 404, answer: nil), .unavailable, "no such endpoint")
        XCTAssertEqual(ClaudeAccessError(statusCode: 400, answer: ["error": "new"]), .unavailable)
    }

    // MARK: - Pairing

    func testPairing() async throws {
        let store = await startedStore()
        guard case .code(let code, let expires) = store.phase else { return XCTFail("\(store.phase)") }
        XCTAssertEqual(code.code, "K7QF-2MXR")
        XCTAssertEqual(expires, clock.addingTimeInterval(180))
        XCTAssertEqual(requests("mcp_start"), ["token_id=\(tokenId)&scopes=activities%3Aread"], "only what is offered")
        XCTAssertTrue(ClaudeAccessStatus.current.mayHaveConnections, "one may be made from now on")
        let request = try XCTUnwrap(GCTestMockServer.requests.last { $0.url?.lastPathComponent == "mcp_start" })
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(serverToken)")
        XCTAssertNil(request.url?.query)

        // Allow does nothing before the code was typed
        await store.answer(allow: true)
        XCTAssertEqual(requests("mcp_answer"), [])

        answers["mcp_state"] = (200, typed)
        await store.poll()
        guard case .asking(let asking) = store.phase else { return XCTFail("\(store.phase)") }
        XCTAssertEqual(asking.browser, "Chrome on a Mac")
        XCTAssertTrue(asking.canAllow)

        answers["mcp_answer"] = (200, #"{"state": "allowed"}"#)
        await store.answer(allow: true)
        XCTAssertEqual(requests("mcp_answer"), ["token_id=\(tokenId)&pairing_id=42&allow=1"])
        guard case .finishing = store.phase else { return XCTFail("\(store.phase)") }

        answers["mcp_state"] = (200, #"{"pairing_id": 42, "state": "used"}"#)
        answers["mcp_connections"] = (200, #"{"connections": [{"connection_id": 7, "client": "Claude"}]}"#)
        await store.poll()
        XCTAssertEqual(store.phase, .ended(.connected(client: "Claude")), "the name is kept when the answer has none")
        XCTAssertEqual(store.connections?.map(\.id), [7])
        XCTAssertEqual(ClaudeAccessStatus.current.connections, 1)
    }

    // MARK: - Names (issue #181)

    private let antigravity = "Google Antigravity"

    private func state(_ state: String, client: String?) -> (Int, String) {
        let name = client.map { #", "client": "\#($0)""# } ?? ""
        return (200, #"{"pairing_id": 42, "state": "\#(state)", "scopes": ["activities:read"], "expires_in": 100\#(name)}"#)
    }

    func testNameOfAnotherAssistantIsKept() async {
        let store = await startedStore()
        XCTAssertNil(store.phase.client, "not known before the code is typed")
        answers["mcp_state"] = state("typed", client: antigravity)
        await store.poll()
        XCTAssertEqual(store.phase.client, antigravity)

        answers["mcp_answer"] = (200, #"{"state": "allowed"}"#)
        await store.answer(allow: true)
        guard case .finishing(_, antigravity, _) = store.phase else { return XCTFail("\(store.phase)") }
        XCTAssertEqual(reasons, [L10n.string("ui.claude.auth.start"), ConnectClaudeText.authenticateToAllow(antigravity)])
        XCTAssertTrue(reasons.last?.contains(antigravity) ?? false)

        for polled in ["allowed", "used"] {
            answers["mcp_state"] = state(polled, client: nil)
            await store.poll()
            XCTAssertEqual(store.phase.client, antigravity, polled)
        }
        XCTAssertEqual(store.phase, .ended(.connected(client: antigravity)))
    }

    /// Opened again after Allow: the name comes from `mcp_state`
    func testNameWhenOpenedAgain() async {
        for (name, expected) in [(antigravity, antigravity), (nil, nil)] as [(String?, String?)] {
            answers["validateuser"] = (200, available)
            answers["mcp_connections"] = (200, #"{"connections": []}"#)
            answers["mcp_state"] = state("allowed", client: name)
            let store = store()
            await store.load()
            guard case .finishing = store.phase else { return XCTFail("\(store.phase)") }
            XCTAssertEqual(store.phase.client, expected)
            answers["mcp_state"] = state("used", client: name)
            await store.poll()
            XCTAssertEqual(store.phase, .ended(.connected(client: expected)))
        }
    }

    private func bundle(_ language: String) -> Bundle {
        L10n.bundle(for: Locale(identifier: language))
    }

    func testTextsNameTheClient() {
        let texts: [(String?, Bundle) -> String] = [
            { ConnectClaudeText.authenticateToAllow($0, bundle: $1) }, { ConnectClaudeText.startedByYou($0, bundle: $1) },
            { ConnectClaudeText.finishing($0, bundle: $1) }, { ConnectClaudeText.connected($0, bundle: $1) },
        ]
        for language in ["en", "fr"] {
            for text in texts {
                let named = text(antigravity, bundle(language))
                XCTAssertTrue(named.contains(antigravity), named)
                for shown in [named, text(nil, bundle(language))] {
                    XCTAssertFalse(shown.contains("Claude") || shown.contains("%@") || shown.contains("ui.claude"), shown)
                }
            }
        }
        XCTAssertEqual(ConnectClaudeText.connected(nil, bundle: bundle("en")), "Your AI assistant is connected.")
        XCTAssertEqual(ConnectClaudeText.connected(nil, bundle: bundle("fr")), "Votre assistant IA est connecté.")
    }

    /// Claude is only named where the assistants that work are listed
    func testNoTextIsAboutClaudeOnly() throws {
        var formats: [[String: Int]] = []
        for language in ["en", "fr"] {
            let url = try XCTUnwrap(bundle(language).url(forResource: "Localizable", withExtension: "strings"))
            let all = try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String])
            let texts = all.filter { $0.key.hasPrefix("ui.claude.") }
            XCTAssertGreaterThan(texts.count, 50)
            for (key, text) in texts {
                XCTAssertFalse(text.contains("MCP"), key)
                if text.contains("Claude") || text.contains("Anthropic") {
                    XCTAssertTrue(["ui.claude.share.footer", "ui.claude.address.help"].contains(key), "\(language) \(key)")
                    XCTAssertTrue(text.contains("Antigravity"), "\(language) \(key)")
                }
            }
            formats.append(texts.mapValues { $0.components(separatedBy: "%@").count - 1 })
        }
        XCTAssertEqual(formats[0], formats[1], "same texts and same names to fill in, in both languages")
    }

    // MARK: - What to share

    private func offering(_ scopes: [String]) -> (Int, String) {
        let list = scopes.map { "\"\($0)\"" }.joined(separator: ", ")
        return (200, #"{"cs_user_id": 1, "mcp": {"status": "available", "scopes": [\#(list)], "connections": 0}}"#)
    }

    func testEverythingOfferedStartsOn() async {
        answers["mcp_start"] = (200, start)
        answers["validateuser"] = offering(["activities:read", "health:read", "new:read"])
        let store = store()
        await store.load()
        XCTAssertEqual(store.scopesToAsk, [.activities, .health])
        await store.start()
        XCTAssertEqual(requests("mcp_start"), ["token_id=\(tokenId)&scopes=activities%3Aread%20health%3Aread"])
    }

    func testTurnedOffStaysOff() async {
        answers["validateuser"] = offering(["activities:read"])
        let store = store()
        await store.load()
        XCTAssertEqual(store.scopesToAsk, [.activities], "not offered: not asked")

        // Offered while the screen is open
        answers["validateuser"] = offering(["activities:read", "health:read"])
        await store.load()
        XCTAssertEqual(store.scopesToAsk, [.activities, .health])

        store.set(.health, on: false)
        await store.load()
        XCTAssertEqual(store.scopesToAsk, [.activities])
        // Not offered for a while, then again
        answers["validateuser"] = offering(["activities:read"])
        await store.load()
        answers["validateuser"] = offering(["activities:read", "health:read"])
        await store.load()
        XCTAssertEqual(store.scopesToAsk, [.activities])
        store.startOver()
        XCTAssertFalse(store.isOn(.health))

        store.set(.health, on: true)
        XCTAssertEqual(store.scopesToAsk, [.activities, .health])
        store.set(.health, on: false)
        store.set(.activities, on: false)
        await store.start()
        XCTAssertEqual(requests("mcp_start"), [], "nothing chosen")
    }

    func testNothingWithoutAuthentication() async {
        for result in [ClaudeAuthentication.Result.cancelled, .notAvailable] {
            GCTestMockServer.requests = []
            GCTestMockServer.bodies = []
            let store = await startedStore(auth: result)
            XCTAssertEqual(store.phase, .idle)
            XCTAssertEqual(requests("mcp_start").count, 0)
            XCTAssertEqual(store.message, result == .notAvailable ? .noPasscode : nil)

            answers["mcp_state"] = (200, typed)
            await store.load()
            await store.answer(allow: true)
            XCTAssertEqual(requests("mcp_answer").count, 0)
            // refusing doesn't ask
            answers["mcp_answer"] = (200, #"{"state": "refused"}"#)
            await store.answer(allow: false)
            XCTAssertEqual(store.phase, .ended(.refused))
        }
    }

    func testExpiredRefusedAndTooLate() async {
        for (state, outcome) in [("expired", ConnectClaudeStore.Outcome.expired), ("refused", .refused)] {
            let store = await startedStore()
            answers["mcp_state"] = (200, #"{"pairing_id": 42, "state": "\#(state)"}"#)
            await store.poll()
            XCTAssertEqual(store.phase, .ended(outcome))
        }
        let store = await startedStore()
        answers["mcp_state"] = (200, typed)
        await store.poll()
        answers["mcp_answer"] = (409, #"{"error": "too_late"}"#)
        await store.answer(allow: true)
        XCTAssertEqual(store.phase, .ended(.expired))
    }

    func testAnswerNotSentKeepsAsking() async {
        let store = await startedStore()
        answers["mcp_state"] = (200, typed)
        await store.poll()
        answers["mcp_answer"] = (503, #"{"error": "database"}"#)
        await store.answer(allow: true)
        guard case .asking = store.phase else { return XCTFail("\(store.phase)") }
        XCTAssertEqual(store.message, .answerNotSent)
    }

    func testNoNetworkWhileWaiting() async {
        let store = await startedStore()
        noNetwork = true
        await store.poll()
        XCTAssertTrue(store.offline)
        guard case .code = store.phase else { return XCTFail("\(store.phase)") }
        clock.addTimeInterval(181)
        await store.poll()
        XCTAssertEqual(store.phase, .ended(.expired))
    }

    func testUnknownAnswersNeverAllow() async {
        let store = await startedStore()
        answers["mcp_state"] = (200, #"{"pairing_id": 42, "state": "something"}"#)
        await store.poll()
        guard case .code = store.phase else { return XCTFail("\(store.phase)") }

        for fields in [#""scopes": ["activities:read"]"#, #""client": "Claude""#,
                       #""client": "Claude", "scopes": ["activities:read", "everything:write"]"#] {
            answers["mcp_state"] = (200, #"{"pairing_id": 42, "state": "typed", \#(fields)}"#)
            await store.poll()
            await store.answer(allow: true)
            XCTAssertEqual(requests("mcp_answer").count, 0, fields)
        }
    }

    func testStartWithIncompleteAnswer() async {
        for body in [#"{"pairing_id": 42}"#, #"{"pairing_id": 42, "code": "A", "address": "http://example.test"}"#, "", "[]"] {
            answers["validateuser"] = (200, available)
            let store = store()
            await store.load()
            answers["mcp_start"] = (200, body)
            await store.start()
            XCTAssertEqual(store.phase, .idle, body)
            XCTAssertEqual(store.message, .unavailable, body)
        }
    }

    func testSignedOut() async {
        let store = ConnectClaudeStore(client: { nil })
        await store.load(fromPush: true)
        XCTAssertEqual(store.phase, .idle)
        XCTAssertEqual(store.message, .signedOut)
        XCTAssertEqual(GCTestMockServer.requests.count, 0)
    }

    func testOpenedFromPush() async {
        answers["validateuser"] = (200, available)
        answers["mcp_connections"] = (200, #"{"connections": []}"#)
        answers["mcp_state"] = (200, typed)
        let asked = store()
        await asked.load(fromPush: true)
        guard case .asking = asked.phase else { return XCTFail("\(asked.phase)") }
        XCTAssertEqual(requests("mcp_answer").count, 0, "a push never answers")

        // Not typed: a push must not lead to Allow
        for state in [#"{"state": "none"}"#, #"{"pairing_id": 42, "state": "waiting"}"#] {
            answers["mcp_state"] = (200, state)
            let store = store()
            await store.load(fromPush: true)
            XCTAssertEqual(store.phase, .idle)
            XCTAssertEqual(store.message, .nothingWaiting)
        }
        XCTAssertEqual(ConnectClaudePresenter.Push(userInfo: ["mcp": "asks"]), .asks)
        XCTAssertEqual(ConnectClaudePresenter.Push(userInfo: ["mcp": "connected"]), .connected)
        XCTAssertNil(ConnectClaudePresenter.Push(userInfo: ["mcp": "later"]))
        XCTAssertNil(ConnectClaudePresenter.Push(userInfo: ["activity_id": 1]))
    }

    // MARK: - Connections

    func testConnections() async throws {
        answers["mcp_connections"] = (200, #"""
        {"connections": [
          {"connection_id": 7, "client": "Claude", "browser": "Chrome on a Mac", "scopes": ["activities:read"],
           "created_at": 1797900000, "last_used_at": null, "expires_at": 1813452000, "paused": null},
          {"connection_id": 8, "paused": "app_not_used"}, {"connection_id": 9, "paused": "later"}, {"client": "no id"}]}
        """#)
        let list = try await client.connections()
        XCTAssertEqual(list.map(\.id), [7, 8, 9])
        XCTAssertEqual(list[0].created, Date(timeIntervalSince1970: 1797900000))
        XCTAssertNil(list[0].lastUsed)
        XCTAssertEqual(list.map(\.pause), [nil, .appNotUsed, .other])

        // Not an empty list
        answers["mcp_connections"] = (200, "{}")
        let store = store()
        await store.loadConnections()
        XCTAssertNil(store.connections)
    }

    func testDisconnect() async throws {
        answers["mcp_connections"] = (200, #"{"connections": [{"connection_id": 7}]}"#)
        let store = store()
        await store.loadConnections()
        let connection = try XCTUnwrap(store.connections?.first)

        noNetwork = true
        await store.disconnect(connection)
        XCTAssertEqual(store.connections?.count, 1, "it may still be open")
        XCTAssertEqual(store.message, .disconnectFailed)

        noNetwork = false
        answers["mcp_disconnect"] = (404, #"{"error": "not_found"}"#)
        answers["mcp_connections"] = (200, #"{"connections": []}"#)
        await store.disconnect(connection)
        XCTAssertEqual(store.connections, [], "already ended")
        XCTAssertNil(store.message)
    }

    // MARK: - Logout

    private var stored: String?
    private var storageLocked = false
    private var retries: [(TimeInterval, () -> Void)] = []

    private func queue() -> GCClaudeLogout {
        GCClaudeLogout(storage: .init(load: { [unowned self] in
            if self.storageLocked { throw URLError(.noPermissionsToReadFile) }
            return self.stored
        }, save: { [unowned self] in self.stored = $0 }),
                       session: GCTestMockServer.session(), now: { [unowned self] in self.clock },
                       schedule: { [unowned self] in self.retries.append(($0, $1)) })
    }

    private func logout(_ queue: GCClaudeLogout) async -> Bool {
        await withCheckedContinuation { continuation in
            GCConnectStatsRequest.logout(queue: queue) { continuation.resume(returning: $0) }
            // The phone never waits for the server
            XCTAssertEqual(ClaudeAccessStatus.currentTokenId, 0)
            XCTAssertNil(GCConnectStatsRequest.serverToken(forTokenId: self.tokenId))
        }
    }

    private func wait(until done: @escaping () -> Bool) async {
        for _ in 0..<200 where !done() {
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(done())
    }

    private func connected() throws {
        try status(#"{"mcp": {"status": "available", "scopes": ["activities:read"], "connections": 1}}"#).save()
    }

    func testLogout() async throws {
        try connected()
        answers["mcp_logout"] = (200, #"{"status": 1, "ended": 1}"#)
        let queue = queue()
        let open = await logout(queue)
        XCTAssertFalse(open)
        XCTAssertEqual(queue.pending, [])
        XCTAssertNil(stored, "the token isn't kept")
        let request = try XCTUnwrap(GCTestMockServer.requests.last)
        XCTAssertEqual(request.url?.lastPathComponent, "mcp_logout")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(serverToken)")
        XCTAssertTrue(GCTestMockServer.bodies.last?.hasPrefix("token_id=\(tokenId)&seconds_ago=") ?? false)
    }

    func testLogoutTriesAgain() async throws {
        for failure in ["503", "network"] {
            signIn()
            try connected()
            clock = Date()
            retries = []
            answers["mcp_logout"] = (503, #"{"error": "database"}"#)
            noNetwork = failure == "network"
            let first = queue()
            let open = await logout(first)
            XCTAssertTrue(open, failure)
            XCTAssertTrue(first.accessMayBeOpen)
            XCTAssertEqual(retries.map(\.0), [60])

            // The app was closed since: a new queue finds it again, and says when the logout was
            let second = queue()
            clock.addTimeInterval(3600)
            noNetwork = false
            answers["mcp_logout"] = (200, #"{"status": 1, "ended": 0}"#)
            second.retryNow()
            XCTAssertTrue(second.accessMayBeOpen, "until the server says so")
            await wait { second.pending.isEmpty }
            XCTAssertFalse(second.accessMayBeOpen)
            XCTAssertNil(stored)
            let seconds = GCTestMockServer.bodies.last?.components(separatedBy: "seconds_ago=").last.flatMap(Int.init) ?? 0
            XCTAssertEqual(Double(seconds), 3600, accuracy: 5)
        }
    }

    func testLogoutRetryBacksOff() async throws {
        try connected()
        noNetwork = true
        let queue = queue()
        _ = await logout(queue)
        retries[0].1()
        await wait { self.retries.count == 2 }
        XCTAssertEqual(retries.map(\.0), [60, 120])
        noNetwork = false
        answers["mcp_logout"] = (200, #"{"status": 1}"#)
        retries[1].1()
        await wait { queue.pending.isEmpty }
    }

    func testLogoutOfLoginAlreadyRefused() async throws {
        for answer in [(401, ""), (403, #"{"error": "login_needed"}"#)] {
            signIn()
            try connected()
            answers["mcp_logout"] = answer
            let queue = queue()
            let open = await logout(queue)
            XCTAssertFalse(open)
            XCTAssertNil(stored, "final: not tried again")
        }
    }

    func testLogoutRefusedForAnotherReasonIsKept() async throws {
        for answer in [(403, #"{"error": "not_allowed"}"#), (404, #"{"error": "not_found"}"#), (404, ""), (400, #"{"error": "bad_request"}"#)] {
            signIn()
            try connected()
            stored = nil
            retries = []
            answers["mcp_logout"] = answer
            let queue = queue()
            let open = await logout(queue)
            XCTAssertTrue(open, "\(answer)")
            XCTAssertNotNil(stored)
            XCTAssertEqual(retries.count, 1)
        }
    }

    func testUnreadableKeychainLosesNothing() async throws {
        let old = ClaudePendingLogout(baseUrl: "https://example.test", tokenId: 1, serverToken: "old", date: clock, mayHaveConnections: true)
        stored = String(decoding: try JSONEncoder().encode([old]), as: UTF8.self)
        let before = stored
        try connected()
        noNetwork = true
        storageLocked = true
        let queue = queue()
        _ = await logout(queue)
        XCTAssertEqual(stored, before, "not overwritten")
        XCTAssertEqual(queue.pending.map(\.tokenId), [tokenId])

        storageLocked = false
        queue.retryNow()
        XCTAssertEqual(queue.pending.map(\.tokenId), [1, tokenId])
        await wait { queue.pending.allSatisfy(\.failed) }
        let saved = try JSONDecoder().decode([ClaudePendingLogout].self, from: Data(try XCTUnwrap(stored).utf8))
        XCTAssertEqual(saved.map(\.tokenId), [1, tokenId])
    }

    func testLogoutWithoutConnectionIsSentButDoesNotWarn() async throws {
        try status(available).save()
        noNetwork = true
        let queue = queue()
        let open = await logout(queue)
        XCTAssertFalse(open)
        XCTAssertEqual(queue.pending.count, 1, "the server knows better: tried again")
    }

    func testLogoutOAuth1() async {
        signIn(oauth2: false)
        let queue = queue()
        let open = await logout(queue)
        XCTAssertFalse(open)
        XCTAssertEqual(GCTestMockServer.requests.count, 0)
        XCTAssertNil(stored)
    }

    func testOldLogoutIsForgotten() throws {
        let old = ClaudePendingLogout(baseUrl: "https://example.test", tokenId: 1, serverToken: "x",
                                      date: clock.addingTimeInterval(-181 * 24 * 3600), mayHaveConnections: true, failed: true)
        stored = String(decoding: try JSONEncoder().encode([old]), as: UTF8.self)
        let queue = queue()
        queue.retryNow()
        XCTAssertEqual(queue.pending, [])
        XCTAssertNil(stored)
    }
}
