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
import UIKit
import RZUtilsSwift

/// A logout the server must hear about. It keeps its own copy of the login: the app has
/// forgotten it by the time a late one is sent
struct ClaudePendingLogout: Codable, Equatable {
    var id = UUID()
    let baseUrl: String
    let tokenId: UInt
    let serverToken: String
    let date: Date
    /// As far as the app knows, there may be a connection to end: only then is the user warned
    let mayHaveConnections: Bool
    var failed = false
}

/// Tells the server that the user logged out, which ends Claude's access (`mcp_logout`), and
/// keeps trying until it knows. The phone's own logout never waits for it. Main thread only.
@objc final class GCClaudeLogout: NSObject {
    static let changed = Notification.Name("GCClaudeLogoutChanged")
    @objc static let shared = GCClaudeLogout()

    /// Where the pending ones survive the app being closed. They hold tokens: the keychain
    struct Storage {
        /// Throws when it can't be read, which isn't the same as empty
        var load: () throws -> String?
        var save: (String?) -> Void

        static let keychain: Storage = {
            let item = GCAppPasswordManager(forService: "ConnectStatsPendingLogout", andUsername: "all")
            return Storage(load: { try item.readPassword() },
                           save: { value in
                if let value { item.savePassword(value) } else { item.clearPassword() }
            })
        }()
    }

    /// A connection lives 180 days: after that there is nothing left to end
    static let lifetime: TimeInterval = 180 * 24 * 3600
    static let firstRetry: TimeInterval = 60
    static let longestRetry: TimeInterval = 900

    private let storage: Storage
    private let session: URLSession
    private let now: () -> Date
    private let schedule: (TimeInterval, @escaping () -> Void) -> Void
    private(set) var pending: [ClaudePendingLogout] = []
    private var sending: Set<UUID> = []
    private var retryDelay = GCClaudeLogout.firstRetry
    private var retryScheduled = false
    /// What was saved is in `pending`. Until then nothing is written, or it would be lost
    private var loaded = false

    init(storage: Storage = .keychain, session: URLSession = ClaudeAccessClient.defaultSession, now: @escaping () -> Date = { Date() },
         schedule: @escaping (TimeInterval, @escaping () -> Void) -> Void = { delay, block in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: block)
         }) {
        self.storage = storage
        self.session = session
        self.now = now
        self.schedule = schedule
        super.init()
    }

    /// The server hasn't confirmed: Claude may still have access
    @objc var accessMayBeOpen: Bool {
        pending.contains { $0.failed && $0.mayHaveConnections }
    }

    /// `completion`: after the first try
    func add(_ logout: ClaudePendingLogout, completion: (() -> Void)? = nil) {
        loadIfNeeded()
        pending.append(logout)
        save()
        send(logout, completion: completion)
    }

    /// Try the ones left over: the app opens, or the user asks
    @objc func retryNow() {
        loadIfNeeded()
        let oldest = now().addingTimeInterval(-Self.lifetime)
        if pending.contains(where: { $0.date < oldest }) {
            pending.removeAll { $0.date < oldest }
            save()
        }
        retryDelay = Self.firstRetry
        pending.forEach { send($0) }
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        do {
            let saved = try storage.load() ?? ""
            loaded = true
            let logouts = (try? JSONDecoder().decode([ClaudePendingLogout].self, from: Data(saved.utf8))) ?? []
            pending = logouts + pending
        } catch {
            RZSLog.warning("Pending logouts can't be read yet: \(error)")
        }
    }

    private func save() {
        loadIfNeeded()
        if !loaded {
            // Only in memory for now: each try saves again
        } else if pending.isEmpty {
            storage.save(nil)
        } else if let data = try? JSONEncoder().encode(pending) {
            storage.save(String(decoding: data, as: UTF8.self))
        }
        NotificationCenter.default.post(name: Self.changed, object: self)
    }

    private func send(_ logout: ClaudePendingLogout, completion: (() -> Void)? = nil) {
        guard sending.insert(logout.id).inserted else {
            completion?()
            return
        }
        // The user may leave the app right after logging out
        var background = UIBackgroundTaskIdentifier.invalid
        let endBackground = {
            if background != .invalid {
                UIApplication.shared.endBackgroundTask(background)
                background = .invalid
            }
        }
        background = UIApplication.shared.beginBackgroundTask(withName: "claude logout", expirationHandler: endBackground)

        let client = ClaudeAccessClient(baseUrl: logout.baseUrl, tokenId: logout.tokenId, serverToken: logout.serverToken, session: session)
        // Whatever was paired after the logout stays
        let secondsAgo = max(0, Int(now().timeIntervalSince(logout.date)))
        Task { @MainActor in
            var done = true
            do {
                try await client.logout(secondsAgo: secondsAgo)
                RZSLog.info("Logout confirmed by the server")
            } catch ClaudeAccessError.signedOut, ClaudeAccessError.loginNeeded {
                // Both final (api-endpoints.md): the login is already gone, or can't have paired
                RZSLog.info("Logout: nothing left to end with this login")
            } catch {
                // Anything else, even a refusal the contract doesn't have: giving up could leave
                // access open without a word
                done = false
            }
            self.sending.remove(logout.id)
            if done {
                self.pending.removeAll { $0.id == logout.id }
            } else if let index = self.pending.firstIndex(where: { $0.id == logout.id }) {
                self.pending[index].failed = true
                self.scheduleRetry()
            }
            self.save()
            completion?()
            endBackground()
        }
    }

    private func scheduleRetry() {
        guard !retryScheduled else { return }
        retryScheduled = true
        let delay = retryDelay
        retryDelay = min(retryDelay * 2, Self.longestRetry)
        schedule(delay) { [weak self] in
            guard let self else { return }
            self.retryScheduled = false
            self.pending.forEach { self.send($0) }
        }
    }
}

extension GCConnectStatsRequest {
    /// The user logs out, or leaves this login for a new one: signs out on the phone, and tells
    /// the server so that Claude's access ends too. `signout` alone is for a login the server
    /// already refused (401). `completion`: once the server was asked, true if Claude may
    /// still have access. Main thread.
    @objc(logoutWithCompletion:) static func logout(completion: ((Bool) -> Void)? = nil) {
        logout(queue: .shared, completion: completion)
    }

    static func logout(queue: GCClaudeLogout, completion: ((Bool) -> Void)? = nil) {
        let status = ClaudeAccessStatus.current
        let client = ClaudeAccessClient.forCurrentLogin()
        // An OAuth 1.0 login can't have paired: nothing to tell
        guard let client else {
            GCConnectStatsRequest.signout()
            completion?(false)
            return
        }
        // The queue has its own copy of the token, saved before signout clears the app's
        queue.add(ClaudePendingLogout(baseUrl: client.baseUrl, tokenId: client.tokenId, serverToken: client.serverToken,
                                      date: Date(), mayHaveConnections: status.mayHaveConnections)) {
            completion?(queue.accessMayBeOpen)
        }
        GCConnectStatsRequest.signout()
    }
}
