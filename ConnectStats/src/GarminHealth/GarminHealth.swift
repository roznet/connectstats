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

import Foundation
import RZUtils
import RZUtilsSwift

enum GarminHealthError: Error, Equatable {
    /// Health is off for the user, maybe from another device: the server has nothing
    case off
    /// No network, 401, 503, an older server, or anything not in the contract: nothing is known
    case unavailable
    /// The login is an OAuth 1.0 one: the switch needs a new one. Not a sign out
    case loginNeeded
    /// Health isn't offered to the user (any more)
    case notAllowed
}

/// The user's switch, as the server says it. It is one for the user, not for the phone.
enum GarminHealthState: String, Sendable {
    case off
    case on
    /// On, but Garmin sends nothing until a new login allows it
    case needsPermission = "needs_permission"
}

/// The switch, and whether the last month can come: that takes a permission of its own at Garmin.
struct GarminHealthStatus: Equatable, Sendable {
    var state: GarminHealthState
    /// On, but the user didn't allow historical data: only new days arrive, until a new login allows it
    var historyMissing: Bool

    init(_ state: GarminHealthState, historyMissing: Bool = false) {
        self.state = state
        self.historyMissing = historyMissing && state == .on
    }

    /// The `health` and `health_history` fields of an answer. An older server has no `health_history`
    init?(health: String?, history: String?) {
        guard let state = health.flatMap(GarminHealthState.init(rawValue:)) else { return nil }
        self.init(state, historyMissing: history == GarminHealthState.needsPermission.rawValue)
    }

    /// As kept with the settings: "on", or "on history_missing"
    init?(stored: [Substring]) {
        guard let state = stored.first.flatMap({ GarminHealthState(rawValue: String($0)) }) else { return nil }
        self.init(state, historyMissing: stored.dropFirst().first.map(String.init) == Self.historyMissingKey)
    }

    var stored: String { historyMissing ? "\(state.rawValue) \(Self.historyMissingKey)" : state.rawValue }

    private static let historyMissingKey = "history_missing"
}

/// The app's side of the health endpoints, for one login with a `server_token`.
/// An answer is never logged nor written to a debug file: it is health data. It is only kept in
/// `GarminHealthDatabase`.
struct GarminHealthClient {
    let access: ClaudeAccessClient

    func days(since cursor: String?) async throws -> GarminHealthPage {
        guard let page = GarminHealthPage(answer: try await get("health_days", fields: cursor.map { [("since", $0)] } ?? [])) else {
            throw GarminHealthError.unavailable
        }
        return page
    }

    /// The curves of a day, and the answer they come from, to keep
    func day(_ date: String) async throws -> (detail: GarminHealthDetail, answer: String) {
        let answer = try await get("health_day", fields: [("date", date)])
        guard let detail = GarminHealthDetail(answer: answer), detail.day.date == date,
              let data = try? JSONSerialization.data(withJSONObject: answer) else {
            throw GarminHealthError.unavailable
        }
        return (detail, String(decoding: data, as: UTF8.self))
    }

    enum Change {
        /// The user's consent
        case on
        /// Nothing new is stored and nothing can be read. The server keeps what it has
        case off
        /// Off, and all their health data deleted on the server. Garmin gives a month back at most
        case delete

        fileprivate var fields: [(String, String)] {
            switch self {
            case .on: return [("enabled", "1")]
            case .off: return [("enabled", "0")]
            case .delete: return [("enabled", "0"), ("confirm", "delete")]
            }
        }
    }

    func change(_ change: Change) async throws -> GarminHealthStatus {
        let answer = try await send("health_switch", post: true, fields: change.fields)
        guard let status = GarminHealthStatus(health: answer["health"] as? String, history: answer["health_history"] as? String),
              (status.state != .off) == (change == .on) else {
            throw GarminHealthError.unavailable
        }
        return status
    }

    private func get(_ endpoint: String, fields: [(String, String)]) async throws -> [String: Any] {
        try await send(endpoint, post: false, fields: fields)
    }

    private func send(_ endpoint: String, post: Bool, fields: [(String, String)]) async throws -> [String: Any] {
        guard let request = access.request(endpoint, post: post, fields: fields),
              let (data, response) = try? await access.session.data(for: request) else {
            throw GarminHealthError.unavailable
        }
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if statusCode == 403 {
            switch answer?["error"] as? String {
            case "health_off": throw GarminHealthError.off
            case "login_needed": throw GarminHealthError.loginNeeded
            case "not_allowed": throw GarminHealthError.notAllowed
            default: break
            }
        }
        guard statusCode == 200, let answer else {
            // The error is a code of the contract, such as `confirmation_needed`, never health data
            RZSLog.warning("\(endpoint) answered \(statusCode) \(answer?["error"] as? String ?? "")")
            throw GarminHealthError.unavailable
        }
        return answer
    }
}

/// Garmin's health data on the phone: the days of the current profile and login, and their sync
/// (`designs/service-integrations.md`, "Garmin health").
///
/// - The sync runs beside the web queue, never in it: a failure shows nothing and never fails,
///   delays or retries the sync of the activities. The next one starts from the same cursor.
/// - `days` is empty as soon as the profile or the user isn't the one they were read for, so no
///   screen can show somebody else's, whoever forgets to tell this class.
@MainActor
final class GarminHealth: NSObject {

    static let shared = GarminHealth(login: { .current },
                                     client: { _ in ClaudeAccessClient.forCurrentLogin().map(GarminHealthClient.init(access:)) },
                                     storage: .profile)

    /// Posted on main when `days` or `status` changed
    nonisolated static let didChange = Notification.Name("GarminHealthDidChange")

    /// Whose data it is, and where it is
    struct Login: Equatable, Sendable {
        let path: String
        /// 0: signed out
        let userId: Int
        let tokenId: UInt

        @MainActor static var current: Login {
            let profile = GCAppGlobal.profile()
            return Login(path: RZFileOrganizer.writeableFilePath(profile.currentHealthDatabasePath()),
                         userId: profile.configGetInt(CONFIG_CONNECTSTATS_USER_ID, defaultValue: 0),
                         tokenId: ClaudeAccessStatus.currentTokenId)
        }

        /// A new login of the same user has the same data
        func hasSameData(as other: Login) -> Bool {
            path == other.path && userId == other.userId
        }
    }

    /// Where the last known state is kept, with the login it is for
    struct Storage {
        var load: @MainActor () -> String
        var save: @MainActor (String) -> Void

        private static let configKey = "config_connectstats_garmin_health"

        static let profile = Storage(load: { GCAppGlobal.profile().configGet(configKey, defaultValue: "") ?? "" },
                                     save: { value in
            GCAppGlobal.profile().configSet(configKey, stringVal: value)
            GCAppGlobal.saveSettings()
        })

        static func memory() -> Storage {
            var value = ""
            return Storage(load: { value }, save: { value = $0 })
        }
    }

    /// More would be a server that never says it is done
    static let maxPages = 100

    private let login: @MainActor () -> Login
    private let client: @MainActor (Login) -> GarminHealthClient?
    private let storage: Storage
    /// Every access to a database file
    private let queue = DispatchQueue(label: "net.ro-z.connectstats.garminhealth", qos: .userInitiated)

    private var loaded: (login: Login, days: [GarminHealthDay])?
    private var loading: Login?
    private var syncing: Login?
    /// The switch is being turned: what other answers say about it may be older
    private var switching = false
    /// Changes each time the phone's copy is cleared, so that a page asked for before isn't stored after it
    private var clearings = 0

    init(login: @escaping @MainActor () -> Login, client: @escaping @MainActor (Login) -> GarminHealthClient?,
         storage: Storage? = nil) {
        self.login = login
        self.client = client
        self.storage = storage ?? .memory()
        super.init()
    }

    // MARK: - Reading

    /// Newest first. The first call for a login reads them in the background: they come with `didChange`.
    var days: [GarminHealthDay] {
        let now = login()
        if let loaded, loaded.login.hasSameData(as: now) {
            return loaded.days
        }
        if loading.map({ $0.hasSameData(as: now) }) != true {
            loading = now
            Task { await self.reload(now) }
        }
        return []
    }

    private func reload(_ login: Login) async {
        let days = await perform("read") { try GarminHealthDatabase(path: login.path).days(userId: login.userId) } ?? []
        if loading == login {
            loading = nil
        }
        guard login.hasSameData(as: self.login()) else { return }
        let before = loaded.flatMap { $0.login.hasSameData(as: login) ? $0.days : nil } ?? []
        loaded = (login, days)
        if days != before {
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
    }

    // MARK: - Switch

    /// `nil`: health isn't offered to this login, or nothing is known yet
    var state: GarminHealthState? { status?.state }

    /// `state`, with what is missing for the last month
    var status: GarminHealthStatus? {
        let parts = storage.load().split(separator: " ")
        guard let tokenId = parts.first.flatMap({ UInt($0) }), tokenId != 0, tokenId == login().tokenId else { return nil }
        return GarminHealthStatus(stored: Array(parts.dropFirst()))
    }

    private func set(_ status: GarminHealthStatus?, for login: Login) {
        guard login.tokenId != 0, login.tokenId == self.login().tokenId, status != self.status else { return }
        storage.save(status.map { "\(login.tokenId) \($0.stored)" } ?? "")
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    /// Turn health on or off for the user, after they were told what it does. Off keeps the data on the
    /// server, which sends it again once it's on: only the phone's copy goes.
    func turn(on: Bool) async throws {
        try await change(on ? .on : .off)
    }

    /// Delete the user's health data, on the server and then on the phone, and turn health off if it was on.
    /// It can't all come back: ask before.
    func deleteData() async throws {
        try await change(.delete)
    }

    /// Nothing changes here when it throws: the server's answer may only have been lost, and the next
    /// refresh says how it is.
    private func change(_ change: GarminHealthClient.Change) async throws {
        let login = self.login()
        guard login.userId != 0, login.tokenId != 0, !switching else { throw GarminHealthError.unavailable }
        guard let client = client(login) else { throw GarminHealthError.loginNeeded }
        switching = true
        defer { switching = false }
        do {
            let status = try await client.change(change)
            RZSLog.info("Garmin health, \(change): \(status.stored)")
            guard login == self.login() else { return }
            if status.state == .off {
                await clear(login)
            } else {
                set(status, for: login)
                Task { await self.sync() }
            }
        } catch GarminHealthError.notAllowed {
            set(nil, for: login)
            throw GarminHealthError.notAllowed
        }
    }

    // MARK: - Sync

    /// The `health` and `health_history` fields of an answer to this login: `validateuser` in the app, `search`
    /// in the background.
    func record(status: String?, history: String? = nil, tokenId: UInt) {
        let login = self.login()
        guard login.tokenId == tokenId, login.userId != 0, !switching else { return }
        switch GarminHealthStatus(health: status, history: history) {
        case let known? where known.state != .off:
            // needsPermission: nothing new arrives, but what is there can be read
            set(known, for: login)
            Task { await self.sync() }
        case .some:
            Task { await self.clear(login) }
        case nil:
            if status != nil {
                RZSLog.warning("Garmin health: unknown state in the answer, ignored")
            }
            // Not offered, an older server, or its database failed: keep what was known of this user
            Task { _ = await self.perform("clean up") { try GarminHealthDatabase(path: login.path).deleteIfNotOf(userId: login.userId) } }
        }
    }

    /// Get what changed since the last time. Ignored while one runs for the same login.
    func sync() async {
        let login = self.login()
        guard login.userId != 0, login.tokenId != 0, syncing != login, let client = client(login) else { return }
        syncing = login
        defer {
            if syncing == login { syncing = nil }
        }
        let database = GarminHealthDatabase(path: login.path)
        let clearings = self.clearings
        do {
            var cursor = try await onQueue { try database.cursor(userId: login.userId) }
            var stored = 0
            for _ in 0..<Self.maxPages {
                let page = try await client.days(since: cursor)
                // Signed out, or another profile or user, while it was on its way
                guard login == self.login() else {
                    RZSLog.info("Garmin health: sync dropped, the login changed")
                    return
                }
                guard clearings == self.clearings else {
                    RZSLog.info("Garmin health: sync dropped, health was turned off")
                    return
                }
                try await onQueue { try database.store(page, userId: login.userId) }
                stored += page.days.count
                guard page.more, page.cursor != cursor else { break }
                cursor = page.cursor
            }
            RZSLog.info("Garmin health: \(stored) days changed")
        } catch GarminHealthError.off {
            guard login == self.login() else { return }
            await clear(login)
            return
        } catch {
            RZSLog.warning("Garmin health sync failed: \(error)")
        }
        // Also after a failure: the pages before it are stored
        await reload(login)
    }

    // MARK: - One day

    /// Whose data is shown now. A screen that stays open compares it: `hasSameData(as:)`
    var currentLogin: Login { login() }

    /// The curves kept for a day, also offline
    func keptDetail(_ date: String) async -> GarminHealthDetail? {
        let login = self.login()
        let detail = await perform("read of a day") { try GarminHealthDatabase(path: login.path).detail(date, userId: login.userId) }
        return login.hasSameData(as: self.login()) ? detail ?? nil : nil
    }

    /// The curves of a day from the server. `nil` when they can't be had now
    func fetchDetail(_ date: String) async -> GarminHealthDetail? {
        let login = self.login()
        guard login.userId != 0, login.tokenId != 0, let client = client(login) else { return nil }
        do {
            let (detail, answer) = try await client.day(date)
            guard login == self.login() else { return nil }
            _ = await perform("save of a day") {
                try GarminHealthDatabase(path: login.path).store(detail: answer, date: date, userId: login.userId)
            }
            return detail
        } catch GarminHealthError.off {
            if login == self.login() {
                await clear(login)
            }
        } catch {
            RZSLog.warning("Garmin health day failed: \(error)")
        }
        return nil
    }

    /// Health was turned off, here or on another device: the phone keeps no copy
    private func clear(_ login: Login) async {
        clearings += 1
        set(GarminHealthStatus(.off), for: login)
        guard await perform("clear", { try GarminHealthDatabase(path: login.path).delete() }) != nil else { return }
        await reload(login)
    }

    /// The profile of this file is deleted. Waits for its turn: what a sync was still storing goes too
    func deleteFile(at path: String) {
        queue.sync {
            do {
                try GarminHealthDatabase(path: path).delete()
            } catch {
                RZSLog.error("Garmin health delete failed: \(error)")
            }
        }
    }

    // MARK: - Queue

    private func onQueue<T: Sendable>(_ block: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: block)) }
        }
    }

    private func perform<T: Sendable>(_ what: String, _ block: @escaping @Sendable () throws -> T) async -> T? {
        do {
            return try await onQueue(block)
        } catch {
            RZSLog.error("Garmin health \(what) failed: \(error)")
            return nil
        }
    }
}

/// For the Obj-C requests, from any thread
@objc final class GCGarminHealth: NSObject {
    @objc(recordAnswer:tokenId:) static func record(answer: [AnyHashable: Any], tokenId: UInt) {
        record(status: answer["health"] as? String, history: answer["health_history"] as? String, tokenId: tokenId)
    }

    @MainActor @objc(deleteFileAtPath:) static func deleteFile(at path: String) {
        GarminHealth.shared.deleteFile(at: path)
    }

    static func record(status: String?, history: String?, tokenId: UInt) {
        Task { @MainActor in
            GarminHealth.shared.record(status: status, history: history, tokenId: tokenId)
        }
    }
}
