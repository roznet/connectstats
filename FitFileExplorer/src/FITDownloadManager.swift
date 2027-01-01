//  MIT License
//
//  Created on 29/12/2026 for FitFileExplorer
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

import Cocoa
import AuthenticationServices
import FMDB
import RZUtils
import RZUtilsSwift

/// Signs in to the ConnectStats server and gets the list of activities and their FIT files from it.
/// Everything here is on the main thread, except the reading of the answers and the database (`worker`)
final class FITDownloadManager {
    struct Notifications {
        /// Something changed in what the manager is doing, or in the login
        static let update = Notification.Name("FITDownloadManager.update")
        static let listEnd = Notification.Name("FITDownloadManager.listEnd")
        /// The object is the `activityId`
        static let downloaded = Notification.Name("FITDownloadManager.downloaded")
        /// No more files to download, whether they all arrived or not
        static let filesEnd = Notification.Name("FITDownloadManager.filesEnd")
    }

    enum SignInState {
        case signedOut
        case signingIn
        case signedIn
    }

    private let organizer : ActivitiesOrganizer
    private let worker : DispatchQueue
    private let settings : FITSettings
    private let server : ConnectStatsServer
    private let loginStore : ServerLoginStore
    private let cleanup : FITGarminCleanup
    private let session : URLSession
    private let browser : GCGarminOAuth2Login.Browser?

    @MainActor private(set) var login : ServerLogin? = nil
    @MainActor private var signInTask : Task<Void,Never>? = nil
    @MainActor private var listTask : Task<Void,Never>? = nil
    @MainActor private var filesTask : Task<Void,Never>? = nil
    @MainActor private var pendingFiles : [Activity] = []
    /// What is going on, and otherwise what the user should know
    @MainActor private var progress : String? = nil
    @MainActor private var notice : String? = nil

    /// Browser can be provided to sign in without UI
    init(organizer : ActivitiesOrganizer, worker : DispatchQueue, settings : FITSettings, secrets : FITSecretStore,
         server : ConnectStatsServer, session : URLSession, browser : GCGarminOAuth2Login.Browser? = nil) {
        self.organizer = organizer
        self.worker = worker
        self.settings = settings
        self.server = server
        self.loginStore = ServerLoginStore(settings: settings, secrets: secrets, server: server)
        self.cleanup = FITGarminCleanup(settings: settings, secrets: secrets)
        self.session = session
        self.browser = browser
    }

    /// At launch
    @MainActor func start() {
        self.cleanup.removeLogin()
        self.login = self.loginStore.load()
    }

    @MainActor var signInState : SignInState {
        if self.signInTask != nil {
            return .signingIn
        }
        return self.login == nil ? .signedOut : .signedIn
    }

    @MainActor var statusDescription : String {
        return self.progress ?? self.notice ?? "Ready"
    }

    // MARK: - Sign in

    @MainActor func signIn(anchor : NSWindow?) {
        guard self.signInTask == nil, self.login == nil else {
            return
        }
        self.signInTask = Task { @MainActor in
            self.report(progress: "Signing in...", notice: nil)
            var notice : String? = nil
            do {
                if let configuration = try await ConnectStatsClient.signInConfiguration(server: self.server, session: self.session) {
                    let credentials = try await self.authenticate(configuration: configuration, anchor: anchor)
                    let login = ServerLogin(tokenId: credentials.tokenId, userId: credentials.userId, serverToken: credentials.serverToken)
                    try self.loginStore.save(login)
                    self.login = login
                    self.settings[.listDatabase] = self.loginStore.databaseFileName(for: login)
                    self.cleanup.removeListCaches()
                    notice = Self.notice(for: credentials.notice)
                }else{
                    notice = "Sign-in to ConnectStats isn't available yet"
                }
            }catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                // the user closed the page
            }catch{
                RZSLog.error("sign in failed \(error)")
                notice = "Sign-in failed: \(Self.describe(error))"
            }
            self.signInTask = nil
            self.report(progress: nil, notice: notice)
            if self.login != nil {
                self.loadDatabase()
                self.refresh(keepingNotice: true)
            }
        }
    }

    @MainActor private func authenticate(configuration : GCGarminOAuth2Login.Configuration, anchor : NSWindow?) async throws -> GCGarminOAuth2Credentials {
        let flow = GCGarminOAuth2Login(configuration: configuration, session: self.session, browser: self.browser)
        return try await withCheckedThrowingContinuation { continuation in
            flow.start(anchor: anchor) { credentials, error in
                if let credentials = credentials {
                    continuation.resume(returning: credentials)
                }else{
                    continuation.resume(throwing: error ?? GCGarminOAuth2LoginError.authorizationFailed)
                }
                // the completion keeps the flow until the end
                withExtendedLifetime(flow) {}
            }
        }
    }

    /// Here only, as in ConnectStats: the server's `user_disconnect` would remove the user at Garmin,
    /// for the phone as well. The list and the files stay
    @MainActor func signOut() {
        self.forgetLogin(notice: nil)
    }

    @MainActor private func forgetLogin(notice : String?) {
        // Forgotten now, not when they end: signing in again must be able to start new ones. A cancelled
        // task changes nothing any more, so their end is told here
        let ended = [ self.listTask.map { _ in Notifications.listEnd }, self.filesTask.map { _ in Notifications.filesEnd } ]
        self.listTask?.cancel()
        self.listTask = nil
        self.filesTask?.cancel()
        self.filesTask = nil
        self.pendingFiles = []
        if let login = self.login {
            self.loginStore.clear(login)
        }
        self.login = nil
        self.report(progress: nil, notice: notice)
        for name in ended.compactMap({ $0 }) {
            NotificationCenter.default.post(name: name, object: self)
        }
    }

    // MARK: - List

    /// Show the last list again, from its database
    @MainActor func loadDatabase() {
        guard let name = self.settings[.listDatabase] else {
            return
        }
        let path = RZFileOrganizer.writeableFilePath(name)
        self.worker.async {
            if self.organizer.db?.databasePath != path {
                let db = FMDatabase(path: path)
                db.open()
                self.organizer.load(db: db)
            }
        }
    }

    /// Get the whole list again: an activity can arrive late, whatever its date
    @MainActor func refresh(keepingNotice : Bool = false) {
        guard let login = self.login else {
            self.report(progress: nil, notice: "Sign in to get your activities")
            return
        }
        guard self.listTask == nil else {
            return
        }
        self.listTask = Task { @MainActor in
            guard !Task.isCancelled else {
                return
            }
            let client = ConnectStatsClient(server: self.server, login: login, session: self.session)
            var received = 0
            self.report(progress: "Downloading the list...", notice: keepingNotice ? self.notice : nil)
            do {
                try await client.searchAll { page in
                    guard await self.load(page: page, login: login) else {
                        return false
                    }
                    received += page.count
                    self.report(received: received, page: page)
                    return true
                }
            }catch{
                self.failed(error, login: login)
            }
            guard !Task.isCancelled else {
                return
            }
            self.listTask = nil
            if self.filesTask == nil {
                self.report(progress: nil, notice: self.notice)
            }
            NotificationCenter.default.post(name: Notifications.listEnd, object: self)
        }
    }

    /// false when the user signed out in the meantime: the page isn't for the list on screen any more
    @MainActor private func load(page : ConnectStatsClient.SearchPage, login : ServerLogin) async -> Bool {
        guard !Task.isCancelled, self.login == login else {
            return false
        }
        await withCheckedContinuation { (continuation : CheckedContinuation<Void,Never>) in
            self.worker.async {
                _ = self.organizer.load(json: page.json)
                continuation.resume()
            }
        }
        return !Task.isCancelled && self.login == login
    }

    @MainActor private func report(received : Int, page : ConnectStatsClient.SearchPage) {
        guard !Task.isCancelled else {
            return
        }
        let progress = page.total.map { "Downloading the list... \(received) of \($0)" } ?? "Downloading the list... \(received)"
        self.report(progress: progress, notice: page.historyPermissionNeeded ? Self.notice(for: .historyPermission) : self.notice)
    }

    // MARK: - Files

    @MainActor func downloadFitFiles(activities : [Activity]) {
        guard let login = self.login else {
            self.report(progress: nil, notice: "Sign in to download FIT files")
            NotificationCenter.default.post(name: Notifications.filesEnd, object: self)
            return
        }
        for activity in activities where !activity.downloaded && !self.pendingFiles.contains(where: { $0.activityId == activity.activityId }) {
            self.pendingFiles.append(activity)
        }
        guard self.filesTask == nil else {
            return
        }
        self.filesTask = Task { @MainActor in
            guard !Task.isCancelled else {
                return
            }
            let client = ConnectStatsClient(server: self.server, login: login, session: self.session)
            var missing = 0
            var notRefreshed = 0
            var failed = false
            self.report(progress: nil, notice: nil)
            while !Task.isCancelled, let activity = self.pendingFiles.first {
                self.report(progress: "Downloading FIT file \(activity.activityId)...", notice: nil)
                guard let serverActivityId = activity.serverActivityId else {
                    // listed by a version before 3.6, which didn't know the server's id
                    notRefreshed += 1
                    self.pendingFiles.removeAll { $0.activityId == activity.activityId }
                    continue
                }
                do {
                    let data = try await client.fitFile(serverActivityId: serverActivityId)
                    guard !Task.isCancelled else {
                        return
                    }
                    try data.write(to: URL(fileURLWithPath: RZFileOrganizer.writeableFilePath("\(activity.activityId).fit")), options: .atomic)
                    NotificationCenter.default.post(name: Notifications.downloaded, object: activity.activityId)
                }catch ConnectStatsClientError.noFile {
                    missing += 1
                }catch{
                    guard !Task.isCancelled else {
                        return
                    }
                    self.pendingFiles = []
                    failed = true
                    self.failed(error, login: login)
                }
                self.pendingFiles.removeAll { $0.activityId == activity.activityId }
            }
            guard !Task.isCancelled else {
                return
            }
            self.filesTask = nil
            // A failure stopped the others: that is what to tell
            if !failed {
                var notices : [String] = []
                if missing > 0 {
                    notices.append("The server has no FIT file for \(missing) of the activities")
                }
                if notRefreshed > 0 {
                    notices.append("Refresh the list first to download \(notRefreshed) of the activities")
                }
                self.report(progress: nil, notice: notices.isEmpty ? self.notice : notices.joined(separator: ". "))
            }
            NotificationCenter.default.post(name: Notifications.filesEnd, object: self)
        }
    }

    // MARK: - Status

    @MainActor private func report(progress : String?, notice : String?) {
        self.progress = progress
        self.notice = notice
        NotificationCenter.default.post(name: Notifications.update, object: self)
    }

    @MainActor private func failed(_ error : Error, login : ServerLogin) {
        guard self.login == login, !Task.isCancelled else {
            // signed out while it was running
            return
        }
        RZSLog.error("request failed \(error)")
        if error as? ConnectStatsClientError == .loginRefused {
            self.forgetLogin(notice: "The server ended this login: sign in again")
        }else{
            self.report(progress: nil, notice: "Download failed: \(Self.describe(error))")
        }
    }

    private static func describe(_ error : Error) -> String {
        switch error {
        case ConnectStatsClientError.server(let statusCode), GCGarminOAuth2LoginError.serverRejected(let statusCode):
            return "the server answered \(statusCode)"
        case is ConnectStatsClientError, is GCGarminOAuth2LoginError:
            return "unexpected answer"
        default:
            return error.localizedDescription
        }
    }

    private static func notice(for notice : GCGarminLoginNotice) -> String? {
        switch notice {
        case .activitySharingOff:
            return "Garmin doesn't share your activities: sign in again and allow them"
        case .historyPermission:
            return "Only new activities arrive: sign in again and allow historical data"
        case .none:
            return nil
        @unknown default:
            return nil
        }
    }
}
