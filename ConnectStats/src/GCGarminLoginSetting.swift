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
import RZUtilsSwift

/// The server setting choosing the flow for a new login. It plays no part for a signed-in user:
/// a stored server token means Bearer, otherwise OAuth 1.0
@objc class GCGarminLoginSetting : NSObject {
    private static let oauth2Value = "oauth2"
    /// An answer this recent, usually from the check queued just before login, doesn't need asking again
    private static let answerValidity : TimeInterval = 300.0
    private static let statusCheckTimeout : TimeInterval = 5.0

    private static let lock = NSLock()
    private static var lastAnswer : Date? = nil

    static var isOAuth2 : Bool {
        return GCAppGlobal.profile().configGet(CONFIG_CONNECTSTATS_GARMIN_LOGIN, defaultValue: "") == oauth2Value
    }

    /// The client id from the server, which is only issued once Garmin converts the app, so a build made
    /// before that can still turn on OAuth 2.0. Not secret. Empty if the server didn't provide one
    static var serverClientId : String {
        return GCAppGlobal.profile().configGet(CONFIG_CONNECTSTATS_GARMIN_CLIENT_ID, defaultValue: "") ?? ""
    }

    /// Save the values from a valid answer. Absent means OAuth 1.0, so that it can be turned back off
    static func record(status : GCConnectStatsAPIStatus) {
        guard status.status == 1 else {
            return
        }
        let profile = GCAppGlobal.profile()
        let login = status.garminLogin ?? ""
        let clientId = status.oauth2ClientId ?? ""
        let loginChanged = login != profile.configGet(CONFIG_CONNECTSTATS_GARMIN_LOGIN, defaultValue: "")
        let clientIdChanged = clientId != serverClientId
        if loginChanged {
            RZSLog.info("Garmin login setting changed to '\(login)'")
            profile.configSet(CONFIG_CONNECTSTATS_GARMIN_LOGIN, stringVal: login)
        }
        if clientIdChanged {
            RZSLog.info("Garmin OAuth 2.0 client id from server \(clientId.isEmpty ? "removed" : "changed")")
            profile.configSet(CONFIG_CONNECTSTATS_GARMIN_CLIENT_ID, stringVal: clientId)
        }
        if loginChanged || clientIdChanged {
            GCAppGlobal.saveSettings()
        }
        lock.lock()
        lastAnswer = Date()
        lock.unlock()
    }

    static func clearLastAnswer() {
        lock.lock()
        lastAnswer = nil
        lock.unlock()
    }

    private static var hasRecentAnswer : Bool {
        lock.lock()
        defer { lock.unlock() }
        if let lastAnswer = lastAnswer {
            return Date().timeIntervalSince(lastAnswer) < answerValidity
        }
        return false
    }

    private static var useOAuth2 : Bool {
        guard isOAuth2 else {
            return false
        }
        if GCGarminOAuth2Login.Configuration.current() == nil {
            RZSLog.error("Garmin login setting is oauth2 but no client id available (garmin_client_id from the server or oauth2_client_id in credentials.json), using OAuth 1.0")
            return false
        }
        return true
    }

    /// Decide the flow for a new login, on the main queue. The check in the request queue normally
    /// answered just before, and this then calls back immediately. The queue doesn't guarantee it though:
    /// after a connection error requests stay queued, and on the next sync a new check lands behind the
    /// left over login. So without a recent answer ask here, and fall back on the last saved value.
    @objc static func resolveUseOAuth2(session : URLSession, completion : @escaping (Bool) -> Void) {
        if hasRecentAnswer {
            completion(useOAuth2)
            return
        }
        guard let url = URL(string: GCWebConnectStatsApiCheck(GCAppGlobal.webConnectsStatsConfig())) else {
            completion(useOAuth2)
            return
        }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: statusCheckTimeout)
        session.dataTask(with: request) { data, _, _ in
            DispatchQueue.main.async {
                if let data = data, let status = try? JSONDecoder().decode(GCConnectStatsAPIStatus.self, from: data) {
                    record(status: status)
                }else{
                    RZSLog.warning("No answer from status check, using last saved Garmin login setting")
                }
                completion(useOAuth2)
            }
        }.resume()
    }
}

extension GCGarminOAuth2Login.Configuration {
    static func current() -> GCGarminOAuth2Login.Configuration? {
        let config = GCAppGlobal.webConnectsStatsConfig()
        // same choice of service as for the OAuth 1.0 credentials
        let service = (config == .remoteDevTesting || config == .localDevTesting) ? "garmin_dev" : "garmin"
        // The server's value first, the one bundled in credentials.json is only a fallback
        let serverClientId = GCGarminLoginSetting.serverClientId
        let clientId : String = serverClientId.isEmpty ? GCAppGlobal.credentials(forService: service, andKey: "oauth2_client_id") : serverClientId
        guard !clientId.isEmpty && clientId != "***" else {
            return nil
        }
        let configuredUrl : String = GCAppGlobal.credentials(forService: service, andKey: "oauth2_authenticate_url")
        let authorizeUrl = URL(string: configuredUrl.isEmpty ? defaultAuthorizeUrl : configuredUrl)
        let registerUrl = URL(string: GCWebConnectStatsRegisterUserOAuth2(config))
        // Same value as the OAuth 1.0 login: the one registered in Garmin's Developer Portal
        let configuredRedirect : String = GCAppGlobal.credentials(forService: service, andKey: "oauth_callback")
        let redirectUri = configuredRedirect.isEmpty || configuredRedirect == "***" ? defaultRedirectUri : configuredRedirect
        if let authorizeUrl = authorizeUrl, let registerUrl = registerUrl {
            return GCGarminOAuth2Login.Configuration(clientId: clientId,
                                                     authorizeUrl: authorizeUrl,
                                                     redirectUri: redirectUri,
                                                     registerUrl: registerUrl)
        }
        return nil
    }
}

extension GCGarminOAuth2Login {
    /// nil if no OAuth 2.0 client id is available
    @objc static func forCurrentConfig(session : URLSession) -> GCGarminOAuth2Login? {
        guard let configuration = Configuration.current() else {
            return nil
        }
        return GCGarminOAuth2Login(configuration: configuration, session: session)
    }
}
