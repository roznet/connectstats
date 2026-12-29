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

import Foundation
import GenericJSON

/// Where the ConnectStats server is
struct ConnectStatsServer : Equatable {
    static let production = ConnectStatsServer(baseUrl: URL(string: "https://connectstats.app/prod")!)

    let baseUrl : URL
    var authorizeUrl : URL = URL(string: GCGarminOAuth2Login.Configuration.defaultAuthorizeUrl)!

    /// Production, except in a debug build with the defaults `ConnectStatsServerURL` (a local Docker stack of
    /// connectstats_server) and `ConnectStatsAuthorizeURL` (a page standing in for Garmin's), see
    /// designs/fitfileexplorer.md
    static func current(defaults : UserDefaults = .standard) -> ConnectStatsServer {
        #if DEBUG
        if let string = defaults.string(forKey: "ConnectStatsServerURL"), let url = URL(string: string), url.host != nil {
            var rv = ConnectStatsServer(baseUrl: url)
            if let authorize = defaults.string(forKey: "ConnectStatsAuthorizeURL"), let authorizeUrl = URL(string: authorize) {
                rv.authorizeUrl = authorizeUrl
            }
            return rv
        }
        #endif
        return production
    }

    var statusUrl : URL { return self.baseUrl.appendingPathComponent("api/status/api") }
    var registerUrl : URL { return self.baseUrl.appendingPathComponent("api/connectstats/user_register_oauth2") }
    var searchUrl : URL { return self.baseUrl.appendingPathComponent("api/connectstats/search") }
    var fileUrl : URL { return self.baseUrl.appendingPathComponent("api/connectstats/file") }
}

/// A login to the server. The token is per device: signing in here leaves the phone's alone
struct ServerLogin : Equatable {
    let tokenId : UInt
    let userId : UInt
    let serverToken : String
}

enum ConnectStatsClientError : Error, Equatable {
    /// 401 or 403: the login is gone
    case loginRefused
    case server(statusCode : Int)
    case invalidAnswer
    /// The server answers 200 and nothing when it doesn't have the file
    case noFile
}

/// Requests to the ConnectStats server for a signed in user. Contract: `designs/api-endpoints.md` in
/// connectstats_server
struct ConnectStatsClient {

    struct SearchPage {
        /// The whole answer, as `ActivitiesOrganizer.load(json:)` takes it
        let json : JSON
        let count : Int
        /// How many activities the user has, nil if the server didn't say
        let total : Int?
        let historyPermissionNeeded : Bool
    }

    static let pageSize = 100

    let server : ConnectStatsServer
    let login : ServerLogin
    let session : URLSession

    // MARK: - Sign in

    /// nil if the server doesn't offer OAuth 2.0: there is no other sign-in here
    static func signInConfiguration(server : ConnectStatsServer, session : URLSession) async throws -> GCGarminOAuth2Login.Configuration? {
        let request = URLRequest(url: server.statusUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15.0)
        let data = try await self.data(for: request, session: session)
        guard let status = try? JSONDecoder().decode(GCConnectStatsAPIStatus.self, from: data) else {
            throw ConnectStatsClientError.invalidAnswer
        }
        guard status.status == 1, status.garminLogin == "oauth2", let clientId = status.oauth2ClientId, !clientId.isEmpty else {
            return nil
        }
        return GCGarminOAuth2Login.Configuration(clientId: clientId,
                                                 authorizeUrl: server.authorizeUrl,
                                                 redirectUri: GCGarminOAuth2Login.Configuration.defaultRedirectUri,
                                                 registerUrl: server.registerUrl)
    }

    // MARK: - Requests

    func search(start : Int, limit : Int) async throws -> SearchPage {
        let request = self.request(url: self.server.searchUrl, parameters: [ ("start", String(start)), ("limit", String(limit)) ])
        let data = try await Self.data(for: request, session: self.session)
        guard let json = try? JSONDecoder().decode(JSON.self, from: data),
              let activities = json["activityList"]?.arrayValue else {
            throw ConnectStatsClientError.invalidAnswer
        }
        return SearchPage(json: json,
                          count: activities.count,
                          total: json["paging"]?["total"]?.doubleValue.map { Int($0) },
                          historyPermissionNeeded: json["backfill"]?.stringValue == "needs_permission")
    }

    /// All pages, newest first, until one comes back short. `handler` gets each page, and returns false to stop
    func searchAll(limit : Int = ConnectStatsClient.pageSize, handler : (SearchPage) async throws -> Bool) async throws {
        var start = 0
        var seen = 0
        while true {
            let page = try await self.search(start: start, limit: limit)
            seen += page.count
            guard try await handler(page) else {
                return
            }
            // The server counts activities without a summary in the page but doesn't send them, so a
            // page can be short in the middle of the list: the total, which leaves them out too, tells
            if page.count == 0 || (page.count < limit && seen >= (page.total ?? 0)) {
                return
            }
            start += limit
        }
    }

    /// The FIT file, by the server's own id of the activity (not Garmin's)
    func fitFile(serverActivityId : String) async throws -> Data {
        let request = self.request(url: self.server.fileUrl, parameters: [ ("activity_id", serverActivityId) ])
        let data = try await Self.data(for: request, session: self.session)
        guard !data.isEmpty else {
            throw ConnectStatsClientError.noFile
        }
        guard Self.isFitFile(data) else {
            throw ConnectStatsClientError.invalidAnswer
        }
        return data
    }

    /// `.FIT` at byte 8 of the header. Anything else, such as an error page, must not be saved as a FIT file
    static func isFitFile(_ data : Data) -> Bool {
        return data.count >= 12 && Array(data.dropFirst(8).prefix(4)) == Array(".FIT".utf8)
    }

    private func request(url : URL, parameters : [(String,String)]) -> URLRequest {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        components.queryItems = ([ ("token_id", String(self.login.tokenId)) ] + parameters).map { URLQueryItem(name: $0.0, value: $0.1) }
        var request = URLRequest(url: components.url!, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("Bearer \(self.login.serverToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    private static func data(for request : URLRequest, session : URLSession) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch statusCode {
        case 200:
            return data
        case 401, 403:
            throw ConnectStatsClientError.loginRefused
        default:
            throw ConnectStatsClientError.server(statusCode: statusCode)
        }
    }
}
