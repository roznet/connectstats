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

import Foundation
import RZUtils
import RZUtilsSwift

/// What this login can do about *Connect Claude*: field `mcp` of `validateuser`
/// (`designs/api-endpoints.md` in connectstats_server). Kept per profile, for one login.
struct ClaudeAccessStatus: Codable, Equatable {
    enum Kind: String, Codable {
        /// Not available for this user, an older server, or an answer we don't know
        case unavailable
        /// The user may, but this login is an OAuth 1.0 one
        case loginNeeded
        case available
    }

    var kind: Kind = .unavailable
    /// The permissions that can be chosen, as the server names them
    var scopes: [String] = []
    /// Connections that aren't ended. nil: not known
    var connections: Int?
    var tokenId: UInt = 0

    /// Only what the app can describe in words is offered
    var offeredScopes: [ClaudeScope] {
        kind == .available ? scopes.compactMap(ClaudeScope.init(rawValue:)) : []
    }

    /// Whether logging out may leave something open
    var mayHaveConnections: Bool {
        connections.map { $0 > 0 } ?? (kind == .available)
    }

    init(kind: Kind = .unavailable, scopes: [String] = [], connections: Int? = nil, tokenId: UInt = 0) {
        self.kind = kind
        self.scopes = scopes
        self.connections = connections
        self.tokenId = tokenId
    }

    init(answer: [String: Any], tokenId: UInt) {
        self.tokenId = tokenId
        guard let mcp = answer["mcp"] as? [String: Any] else {
            return
        }
        switch mcp["status"] as? String {
        case "available":
            kind = .available
            scopes = (mcp["scopes"] as? [Any] ?? []).compactMap { $0 as? String }
            connections = ClaudeAccessJSON.int(mcp["connections"])
        case "login_needed":
            kind = .loginNeeded
        default:
            break
        }
    }

    /// The field is also absent when the server's database failed, and for a user taken off the
    /// list who still has connections: those must stay in reach.
    func keepingConnections(of previous: ClaudeAccessStatus) -> ClaudeAccessStatus {
        guard kind == .unavailable, connections == nil, previous.tokenId == tokenId,
              let known = previous.connections, known > 0 else {
            return self
        }
        var rv = self
        rv.connections = known
        return rv
    }

    // MARK: - Saved in the profile

    private static let configKey = "config_connectstats_claude_access"

    /// For the current login. Main thread, as the profile
    static var current: ClaudeAccessStatus {
        let tokenId = currentTokenId
        let saved: String = GCAppGlobal.profile().configGet(configKey, defaultValue: "") ?? ""
        guard tokenId != 0, let status = try? JSONDecoder().decode(ClaudeAccessStatus.self, from: Data(saved.utf8)),
              status.tokenId == tokenId else {
            return ClaudeAccessStatus()
        }
        return status
    }

    static var currentTokenId: UInt {
        UInt(max(0, GCAppGlobal.profile().configGetInt(CONFIG_CONNECTSTATS_TOKEN_ID, defaultValue: 0)))
    }

    /// Ignored when the login changed since the request
    func save() {
        guard tokenId != 0, tokenId == Self.currentTokenId, self != Self.current,
              let data = try? JSONEncoder().encode(self) else {
            return
        }
        GCAppGlobal.profile().configSet(Self.configKey, stringVal: String(decoding: data, as: UTF8.self))
        GCAppGlobal.saveSettings()
    }
}

/// `validateuser` is read in Obj-C, on every sync
@objc final class GCClaudeAccess: NSObject {
    @objc(recordAnswer:tokenId:) static func record(answer: [AnyHashable: Any], tokenId: UInt) {
        let status = ClaudeAccessStatus(answer: answer as? [String: Any] ?? [:], tokenId: tokenId)
        DispatchQueue.main.async {
            status.keepingConnections(of: .current).save()
        }
    }
}

enum ClaudeScope: String, CaseIterable, Identifiable {
    case activities = "activities:read"
    case health = "health:read"
    var id: String { rawValue }
}

/// The server sends ids as numbers; a number in a string is accepted too, as for the login
enum ClaudeAccessJSON {
    static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    static func text(_ value: Any?) -> String? {
        guard let string = value as? String, !string.isEmpty else { return nil }
        return string
    }

    static func date(_ value: Any?) -> Date? {
        int(value).map { Date(timeIntervalSince1970: TimeInterval($0)) }
    }
}

enum ClaudeAccessError: Error, Equatable {
    /// 401: the login isn't valid any more
    case signedOut
    /// The login is an OAuth 1.0 one: a new one is needed. Not a sign out
    case loginNeeded
    case notAllowed
    case badScopes
    case notFound
    case tooLate
    /// No network, 503, or anything not in the contract: nothing is known
    case unavailable

    init(statusCode: Int, answer: [String: Any]?) {
        switch answer?["error"] as? String {
        case "login_needed": self = .loginNeeded
        case "not_allowed": self = .notAllowed
        case "bad_scopes": self = .badScopes
        case "not_found": self = .notFound
        case "too_late": self = .tooLate
        default: self = statusCode == 401 ? .signedOut : .unavailable
        }
    }
}

/// Answer of `mcp_start`. The code is only ever here: never log it
struct ClaudePairingCode: Equatable {
    let pairingId: Int
    let code: String
    let address: String
    let expiresIn: TimeInterval

    init?(answer: [String: Any]) {
        guard let pairingId = ClaudeAccessJSON.int(answer["pairing_id"]), pairingId > 0,
              let code = ClaudeAccessJSON.text(answer["code"]),
              let address = ClaudeAccessJSON.text(answer["address"]), address.hasPrefix("https://") else {
            return nil
        }
        self.pairingId = pairingId
        self.code = code
        self.address = address
        self.expiresIn = TimeInterval(ClaudeAccessJSON.int(answer["expires_in"]) ?? 180)
    }
}

/// Answer of `mcp_state`
struct ClaudePairingState: Equatable {
    enum State: String {
        case none, waiting, typed, allowed, used, refused, expired
        /// From a later server: nothing is offered for it
        case unknown
    }
    let state: State
    let pairingId: Int?
    let scopes: [String]
    let expiresIn: TimeInterval?
    let client: String?
    let browser: String?
    let returnsTo: String?

    init(answer: [String: Any]) {
        state = (answer["state"] as? String).flatMap(State.init(rawValue:)) ?? .unknown
        pairingId = ClaudeAccessJSON.int(answer["pairing_id"])
        scopes = (answer["scopes"] as? [Any] ?? []).compactMap { $0 as? String }
        expiresIn = ClaudeAccessJSON.int(answer["expires_in"]).map { TimeInterval($0) }
        client = ClaudeAccessJSON.text(answer["client"])
        browser = ClaudeAccessJSON.text(answer["browser"])
        returnsTo = ClaudeAccessJSON.text(answer["returns_to"])
    }
}

/// One entry of `mcp_connections`
struct ClaudeConnection: Identifiable, Equatable {
    enum Pause: Equatable {
        /// 90 days without a sync: the next one ends the pause
        case appNotUsed
        case other
    }
    let id: Int
    let client: String?
    let browser: String?
    let scopes: [String]
    let created: Date?
    let lastUsed: Date?
    let expires: Date?
    let pause: Pause?

    init?(answer: Any) {
        guard let answer = answer as? [String: Any], let id = ClaudeAccessJSON.int(answer["connection_id"]), id > 0 else {
            return nil
        }
        self.id = id
        client = ClaudeAccessJSON.text(answer["client"])
        browser = ClaudeAccessJSON.text(answer["browser"])
        scopes = (answer["scopes"] as? [Any] ?? []).compactMap { $0 as? String }
        created = ClaudeAccessJSON.date(answer["created_at"])
        lastUsed = ClaudeAccessJSON.date(answer["last_used_at"])
        expires = ClaudeAccessJSON.date(answer["expires_at"])
        switch answer["paused"] {
        case nil, is NSNull: pause = nil
        case let reason as String where reason == "app_not_used": pause = .appNotUsed
        default: pause = .other
        }
    }
}

/// The app's side of the `mcp_*` endpoints, for one login with a `server_token`
struct ClaudeAccessClient {
    let baseUrl: String
    let tokenId: UInt
    let serverToken: String
    let session: URLSession

    /// Nothing is cached: an answer holds the code
    static let defaultSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    /// nil when signed out, or signed in with OAuth 1.0
    static func forCurrentLogin(session: URLSession = defaultSession) -> ClaudeAccessClient? {
        let tokenId = ClaudeAccessStatus.currentTokenId
        guard tokenId != 0, let serverToken = GCConnectStatsRequest.serverToken(forTokenId: tokenId) else {
            return nil
        }
        return ClaudeAccessClient(baseUrl: GCWebConnectStatsApiPrefix(GCAppGlobal.webConnectsStatsConfig()),
                                  tokenId: tokenId, serverToken: serverToken, session: session)
    }

    func request(_ endpoint: String, post: Bool, fields: [(String, String)] = []) -> URLRequest? {
        let form = GCGarminOAuth2Login.formEncoded([("token_id", String(tokenId))] + fields)
        guard let url = URL(string: "\(baseUrl)/\(endpoint)" + (post ? "" : "?\(form)")) else {
            return nil
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("Bearer \(serverToken)", forHTTPHeaderField: "Authorization")
        if post {
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(form.utf8)
        }
        return request
    }

    private func send(_ endpoint: String, post: Bool, fields: [(String, String)] = []) async throws -> [String: Any] {
        guard let request = request(endpoint, post: post, fields: fields),
              let (data, response) = try? await session.data(for: request) else {
            throw ClaudeAccessError.unavailable
        }
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard statusCode == 200, let answer, answer["error"] == nil || answer["error"] is NSNull else {
            let error = ClaudeAccessError(statusCode: statusCode, answer: answer)
            RZSLog.warning("\(endpoint) answered \(statusCode): \(error)")
            throw error
        }
        return answer
    }

    func status() async throws -> ClaudeAccessStatus {
        // Without notification_enabled, validateuser registers no device
        ClaudeAccessStatus(answer: try await send("validateuser", post: false), tokenId: tokenId)
    }

    func start(scopes: [ClaudeScope]) async throws -> ClaudePairingCode {
        let answer = try await send("mcp_start", post: true, fields: [("scopes", scopes.map(\.rawValue).joined(separator: " "))])
        guard let code = ClaudePairingCode(answer: answer) else {
            throw ClaudeAccessError.unavailable
        }
        return code
    }

    /// Without an id: the pairing in progress that this login started
    func state(pairingId: Int?) async throws -> ClaudePairingState {
        ClaudePairingState(answer: try await send("mcp_state", post: false, fields: pairingId.map { [("pairing_id", String($0))] } ?? []))
    }

    func answer(pairingId: Int, allow: Bool) async throws -> ClaudePairingState.State {
        let answer = try await send("mcp_answer", post: true, fields: [("pairing_id", String(pairingId)), ("allow", allow ? "1" : "0")])
        return ClaudePairingState(answer: answer).state
    }

    func connections() async throws -> [ClaudeConnection] {
        // An answer without the list isn't an empty list
        guard let list = try await send("mcp_connections", post: false)["connections"] as? [Any] else {
            throw ClaudeAccessError.unavailable
        }
        return list.compactMap(ClaudeConnection.init(answer:))
    }

    func disconnect(connectionId: Int) async throws {
        let answer = try await send("mcp_disconnect", post: true, fields: [("connection_id", String(connectionId))])
        guard ClaudeAccessJSON.int(answer["status"]) == 1 else {
            throw ClaudeAccessError.unavailable
        }
    }

    /// Ends all the user's connections. Neither the login nor Garmin is touched
    func logout(secondsAgo: Int) async throws {
        let answer = try await send("mcp_logout", post: true, fields: [("seconds_ago", String(secondsAgo))])
        guard ClaudeAccessJSON.int(answer["status"]) == 1 else {
            throw ClaudeAccessError.unavailable
        }
    }
}
