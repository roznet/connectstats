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

import Foundation
import UIKit
import RZUtils
import RZUtilsSwift

enum AccountDeletionError: Error, Equatable {
    /// 401: this login has ended. Also what a deletion that was accepted looks like, when its answer was lost
    case signedOut
    /// Not offered to this user, or a server without the feature
    case notAllowed
    /// The server didn't take it: nothing changed
    case notAccepted
    /// It may have been accepted: the answer never came, or can't be read
    case unknown
}

/// What the user still has to do at Garmin
enum AccountDeletionGarmin: String {
    /// The server disconnects ConnectStats
    case automatic
    /// It can't: the user does
    case byUser = "by_user"
    /// The answer was lost
    case unknown
}

/// `delete_account` of the server, for either kind of login (`designs/api-endpoints.md` in
/// connectstats_server, "Delete Account")
struct AccountDeletionClient {
    let baseUrl: String
    let tokenId: UInt
    /// A signed GET for a path and its parameters
    let signed: (String, [String: Any]?) -> URLRequest?
    var session: URLSession = ClaudeAccessClient.defaultSession

    /// nil when signed out
    static func forCurrentLogin() -> AccountDeletionClient? {
        guard let login = GCConnectStatsRequest(), login.isSignedIn() else { return nil }
        return AccountDeletionClient(baseUrl: GCWebConnectStatsApiPrefix(GCAppGlobal.webConnectsStatsConfig()),
                                     tokenId: login.tokenId,
                                     signed: { path, parameters in login.preparedUrlRequest(path, params: parameters ?? [:]) })
    }

    /// An OAuth 1.0 signature covers the address, signed as for a GET, not the form: the server
    /// checks it that way (`AppEndpoint` there)
    func request() -> URLRequest? {
        let address = "\(baseUrl)/delete_account"
        guard var request = signed(address, nil) else { return nil }
        // OAuth1Controller adds a "?" for no parameters, which it didn't sign
        request.url = URL(string: address)
        request.httpMethod = "POST"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(GCGarminOAuth2Login.formEncoded([("token_id", String(tokenId)), ("confirm", "delete")]).utf8)
        return request
    }

    func deleteAccount() async throws -> AccountDeletionGarmin {
        guard let request = request() else {
            RZSLog.error("delete_account couldn't be signed, nothing was sent")
            throw AccountDeletionError.notAccepted
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw Self.neverSent(error) ? AccountDeletionError.notAccepted : AccountDeletionError.unknown
        }
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if statusCode == 200, answer?["state"] as? String == "deleting" {
            return (answer?["garmin"] as? String).flatMap(AccountDeletionGarmin.init(rawValue:)) ?? .unknown
        }
        RZSLog.warning("delete_account answered \(statusCode) \(answer?["error"] as? String ?? "")")
        switch (statusCode, answer?["error"] as? String) {
        case (401, _): throw AccountDeletionError.signedOut
        case (404, _), (_, "not_allowed"?): throw AccountDeletionError.notAllowed
        case (_, .some): throw AccountDeletionError.notAccepted
        // A proxy's 502 or 504, or an answer cut short
        default: throw AccountDeletionError.unknown
        }
    }

    /// nil: no answer. Without notification_enabled, validateuser registers no device
    func isLoginValid() async -> Bool? {
        guard let request = signed("\(baseUrl)/validateuser", ["token_id": tokenId]),
              let (_, response) = try? await session.data(for: request) else {
            return nil
        }
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return true
        case 401: return false
        default: return nil
        }
    }

    /// The errors from before a connection: the server can't have heard of it
    static func neverSent(_ error: Error) -> Bool {
        switch (error as? URLError)?.code {
        case .notConnectedToInternet?, .cannotFindHost?, .cannotConnectToHost?, .dnsLookupFailed?,
             .dataNotAllowed?, .internationalRoamingOff?:
            return true
        default:
            return false
        }
    }
}

/// What the phone knows of the deletion of the account, kept in the profile, and what it does once the
/// server accepted (`designs/service-integrations.md`, "Deleting the account"). Main thread, except the
/// `@objc` functions, called by the requests.
@objc final class GCAccountDeletion: NSObject {
    static let changed = Notification.Name("GCAccountDeletionChanged")

    private enum Key {
        /// The token_id the server offers it to
        static let offered = "config_connectstats_deletion_offered"
        /// The token_id of a request whose answer isn't known
        static let asked = "config_connectstats_deletion_asked"
        /// `AccountDeletionGarmin`, until the user has read it or signed in again
        static let notice = "config_connectstats_deletion_notice"
        /// The server's user the ConnectStats activities on this phone came with
        static let user = "config_connectstats_data_user_id"
        /// The highest server id among the activities of an earlier user
        static let earlier = "config_connectstats_earlier_activity_id"
    }

    private static func int(_ key: String) -> Int {
        GCAppGlobal.profile().configGetInt(key, defaultValue: 0)
    }

    private static func set(_ key: String, _ value: Int) {
        GCAppGlobal.profile().configSet(key, intVal: value)
    }

    // MARK: - State

    static var isOffered: Bool {
        let tokenId = Int(ClaudeAccessStatus.currentTokenId)
        return tokenId != 0 && int(Key.offered) == tokenId
    }

    /// An earlier request of this login may have been accepted
    static func mayHaveBeenAccepted(tokenId: UInt) -> Bool {
        tokenId != 0 && int(Key.asked) == Int(tokenId)
    }

    /// Saved before the request is sent: the app may be closed before the answer
    static func setAsked(tokenId: UInt?) {
        set(Key.asked, Int(tokenId ?? 0))
        GCAppGlobal.saveSettings()
    }

    /// The account is being deleted, and the user hasn't put the message away
    static var notice: AccountDeletionGarmin? {
        AccountDeletionGarmin(rawValue: GCAppGlobal.profile().configGet(Key.notice, defaultValue: "") ?? "")
    }

    static func setNotice(_ notice: AccountDeletionGarmin?) {
        GCAppGlobal.profile().configSet(Key.notice, stringVal: notice?.rawValue ?? "")
        GCAppGlobal.saveSettings()
        NotificationCenter.default.post(name: changed, object: nil)
    }

    /// ConnectStats activities up to this server id belong to an earlier account: the server doesn't list
    /// them any more, which doesn't mean they were deleted at Garmin
    @objc static var earlierActivityId: Int { int(Key.earlier) }

    // MARK: - From the requests, any thread

    /// `validateuser` accepted this login
    @objc(recordAnswer:tokenId:userId:) static func record(answer: [AnyHashable: Any], tokenId: UInt, userId: UInt) {
        let offered = answer["account_deletion"] as? String == "available"
        onMain {
            guard tokenId != 0, tokenId == ClaudeAccessStatus.currentTokenId else { return }
            let before = (int(Key.offered), int(Key.asked), int(Key.user))
            set(Key.offered, offered ? Int(tokenId) : 0)
            set(Key.user, Int(userId))
            // The login still works: what was asked never arrived
            if !sending { set(Key.asked, 0) }
            guard before != (int(Key.offered), int(Key.asked), int(Key.user)) else { return }
            GCAppGlobal.saveSettings()
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    /// The server refused this login (401). If its deletion was asked for, that is the answer that was lost.
    /// The phone's activities stay: nobody saw it accepted
    @objc(loginRefused:) static func loginRefused(tokenId: UInt) {
        onMain {
            guard !sending, mayHaveBeenAccepted(tokenId: tokenId) else { return }
            finish(.unknown)
        }
    }

    /// Before a sign out forgets who the activities came with: `validateuser` may not have told since the app was
    /// updated. At once, on the caller's thread, as `signout` does
    @objc static func rememberUser() {
        let userId = int(CONFIG_CONNECTSTATS_USER_ID)
        if userId != 0 { set(Key.user, userId) }
    }

    /// A new login. Another user than before, such as after a deletion: a new account on the server,
    /// with new ids for the same activities. At once, on the caller's thread: the next search reads
    /// `earlierActivityId` to tell which activities it may delete
    @objc(signedInAsUser:) static func signedIn(userId: UInt) {
        let before = int(Key.user)
        if before != 0, before != Int(userId) {
            RZSLog.info("New account on the server: its activities are read from the start")
            let highest = GCConnectStatsRequestSearch.cursorSeed(for: GCAppGlobal.organizer())
            set(Key.earlier, max(int(Key.earlier), highest))
            GCAppGlobal.profile().serviceCompletedFull(gcService.connectStats, set: false)
        }
        set(Key.user, Int(userId))
        set(Key.asked, 0)
        onMain { setNotice(nil) }
    }

    /// The server refuses a login while it still deletes the account (409). Returns whether it was that
    @objc(isStillDeleting:) static func isStillDeleting(_ error: Error?) -> Bool {
        guard case .serverRejected(statusCode: 409)? = error as? GCGarminOAuth2LoginError else { return false }
        return true
    }

    private static func onMain(_ block: @escaping () -> Void) {
        if Thread.isMainThread { block() } else { DispatchQueue.main.async(execute: block) }
    }

    // MARK: - The deletion

    /// A request is on its way: a 401 or an older answer doesn't decide meanwhile. Main thread only
    static var sending = false

    /// The server accepted: every login of the user has ended. Signs out here, and turns the download off, or
    /// the next refresh would open Garmin's sign-in page, which makes a new account
    static func finish(_ garmin: AccountDeletionGarmin) {
        RZSLog.info("Account deletion accepted, Garmin: \(garmin.rawValue)")
        let profile = GCAppGlobal.profile()
        let healthPath = RZFileOrganizer.writeableFilePath(profile.currentHealthDatabasePath())
        // What waits was for this login, and would ask for a new one
        GCAppGlobal.web().clearRequests()
        GCConnectStatsRequest.signout()
        GCViewConfig.setGarminDownloadSource(gcGarminDownloadSource.end)
        set(Key.offered, 0)
        set(Key.asked, 0)
        // It could never be shown again: it's for that user only
        MainActor.assumeIsolated { GarminHealth.shared.deleteFile(at: healthPath) }
        setNotice(garmin)
    }

    /// Removes the activities that came from the ConnectStats server from the phone, those hidden as duplicates
    /// too. The ones of other services stay. On the worker, which owns the database
    static func removeActivities(from organizer: GCActivitiesOrganizer) {
        func isFromServer(_ id: String) -> Bool {
            GCService(forActivityId: id)?.service() == gcService.connectStats
        }
        var ids: Set<String> = []
        // Of another service, and never imported or shown because the ConnectStats one was there
        var hidden: Set<String> = []
        if let rows = organizer.db.executeQuery("SELECT activityId FROM gc_activities", withArgumentsIn: []) {
            while rows.next() {
                if let id = rows.string(forColumn: "activityId"), isFromServer(id) { ids.insert(id) }
            }
            rows.close()
        }
        if let rows = organizer.db.executeQuery("SELECT activityId, duplicateActivityId FROM gc_duplicate_activities", withArgumentsIn: []) {
            while rows.next() {
                if let id = rows.string(forColumn: "activityId"), let shown = rows.string(forColumn: "duplicateActivityId"),
                   !isFromServer(id), isFromServer(shown) {
                    hidden.insert(id)
                }
            }
            rows.close()
        }
        RZSLog.info("Removing \(ids.count) ConnectStats activities from the phone, \(hidden.count) of other services were hidden by them")
        if !ids.isEmpty {
            organizer.activitiesTrash = Array(ids)
            organizer.deleteActivitiesInTrash()
        }
        for id in ids {
            if let serverId = GCService(forActivityId: id)?.serviceId(fromActivityId: id) {
                RZFileOrganizer.removeEditableFile("track_cs_\(serverId).fit")
            }
        }
        if hidden.contains(where: { GCService(forActivityId: $0)?.service() == gcService.strava }) {
            // Strava's own copies come back with the next refresh
            GCAppGlobal.profile().serviceCompletedFull(gcService.strava, set: false)
            GCAppGlobal.saveSettings()
        }
    }
}
