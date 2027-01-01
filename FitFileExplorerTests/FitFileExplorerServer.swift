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

import XCTest
import GenericJSON
import RZUtils

@testable import FitFileExplorer

/// Answers instead of the server
class ServerMock : URLProtocol {
    typealias Handler = (URLRequest) -> (Int, Data)

    nonisolated(unsafe) static var handler : Handler = { _ in (500, Data()) }
    nonisolated(unsafe) static var requests : [URLRequest] = []

    static func session(handler : @escaping Handler) -> URLSession {
        self.handler = handler
        self.requests = []
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ServerMock.self]
        return URLSession(configuration: configuration)
    }

    static func value(_ name : String, _ request : URLRequest) -> String? {
        return URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }

    override class func canInit(with request: URLRequest) -> Bool { return true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { return request }
    override func stopLoading() {}

    override func startLoading() {
        ServerMock.requests.append(self.request)
        let (statusCode, data) = ServerMock.handler(self.request)
        let response = HTTPURLResponse(url: self.request.url!, statusCode: statusCode, httpVersion: nil, headerFields: nil)!
        self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        self.client?.urlProtocol(self, didLoad: data)
        self.client?.urlProtocolDidFinishLoading(self)
    }
}

/// The tests don't touch the keychain: they also run without signing
class SecretsMock : FITSecretStore {
    var values : [String:String] = [:]
    func secret(_ key : String) throws -> String? { return self.values[key] }
    func setSecret(_ secret : String, key : String) throws { self.values[key] = secret }
    func removeSecret(_ key : String) throws { self.values[key] = nil }
}

class FitFileExplorerServer: XCTestCase {
    let server = ConnectStatsServer(baseUrl: URL(string: "https://example.test/prod")!)
    let login = ServerLogin(tokenId: 123, userId: 456, serverToken: "invented-token")
    let database = "activities_cs_example.test_456.db"

    private var settingsPath = ""
    private var secrets = SecretsMock()

    /// The smallest thing with the header of a FIT file
    private let fitFile = Data([ 14, 16, 0, 0, 0, 0, 0, 0 ]) + Data(".FIT".utf8) + Data([ 0, 0 ])

    override func setUp() {
        super.setUp()
        self.settingsPath = NSTemporaryDirectory() + UUID().uuidString + ".json"
        self.secrets = SecretsMock()
        self.removeFiles()
    }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: self.settingsPath)
        self.removeFiles()
        super.tearDown()
    }

    private func removeFiles() {
        for name in [ self.database, "900001.fit", "900002.fit" ] where RZFileOrganizer.writeableFilePathIfExists(name) != nil {
            RZFileOrganizer.removeEditableFile(name)
        }
    }

    private func client(_ handler : @escaping ServerMock.Handler) -> ConnectStatsClient {
        return ConnectStatsClient(server: self.server, login: self.login, session: ServerMock.session(handler: handler))
    }

    // MARK: - Client

    func testPagesUntilAShortOne() async throws {
        let client = self.client { request in
            let start = Int(ServerMock.value("start", request)!)!
            let limit = Int(ServerMock.value("limit", request)!)!
            return (200, ServerFixture.page((start..<min(start+limit, 5)).map { ServerFixture.activity($0) }, total: 5))
        }
        var counts : [Int] = []
        try await client.searchAll(limit: 2) { page in
            counts.append(page.count)
            return true
        }
        XCTAssertEqual(counts, [2,2,1])
        XCTAssertEqual(ServerMock.requests.map { ServerMock.value("start", $0) }, [ "0", "2", "4" ])
        for request in ServerMock.requests {
            XCTAssertEqual(request.url?.path, "/prod/api/connectstats/search")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer invented-token")
            XCTAssertEqual(ServerMock.value("token_id", request), "123")
        }
    }

    /// The server leaves out activities without a summary, after counting them in the page
    func testShortPageInTheMiddle() async throws {
        let pages = [ 0: [0,1], 2: [2], 4: [3,4], 6: [] ]
        let client = self.client { request in
            let start = Int(ServerMock.value("start", request)!)!
            return (200, ServerFixture.page((pages[start] ?? []).map { ServerFixture.activity($0) }, total: 5))
        }
        var received = 0
        try await client.searchAll(limit: 2) { page in
            received += page.count
            return true
        }
        XCTAssertEqual(received, 5)
    }

    func testRefusedLoginAndBadAnswers() async {
        func failure(_ statusCode : Int, _ data : Data) async -> ConnectStatsClientError? {
            do {
                _ = try await self.client { _ in (statusCode, data) }.search(start: 0, limit: 2)
                return nil
            }catch{
                return error as? ConnectStatsClientError
            }
        }
        for (statusCode, expected) in [ 401: ConnectStatsClientError.loginRefused, 403: .loginRefused, 503: .server(statusCode: 503) ] {
            let found = await failure(statusCode, Data())
            XCTAssertEqual(found, expected)
        }
        let notJson = await failure(200, Data("<html>".utf8))
        XCTAssertEqual(notJson, .invalidAnswer)
        let noList = await failure(200, Data("{}".utf8))
        XCTAssertEqual(noList, .invalidAnswer, "never an empty list")
    }

    func testFitFile() async throws {
        let fitFile = self.fitFile
        let answers = [ "1001": fitFile, "1002": Data(), "1003": Data("<html>not a file</html>".utf8) ]
        let client = self.client { (200, answers[ServerMock.value("activity_id", $0)!]!) }

        let found = try await client.fitFile(serverActivityId: "1001")
        XCTAssertEqual(found, fitFile)
        XCTAssertEqual(ServerMock.requests.last?.url?.path, "/prod/api/connectstats/file")
        for (id, expected) in [ "1002": ConnectStatsClientError.noFile, "1003": .invalidAnswer ] {
            do {
                _ = try await client.fitFile(serverActivityId: id)
                XCTFail("no error for \(id)")
            }catch{
                XCTAssertEqual(error as? ConnectStatsClientError, expected)
            }
        }
    }

    func testSignInConfiguration() async throws {
        func configuration(_ json : String) async throws -> GCGarminOAuth2Login.Configuration? {
            return try await ConnectStatsClient.signInConfiguration(server: self.server, session: ServerMock.session { _ in (200, Data(json.utf8)) })
        }
        let good = try await configuration(#"{"status": 1, "garmin_login": "oauth2", "garmin_client_id": "an-id"}"#)
        XCTAssertEqual(good?.clientId, "an-id")
        XCTAssertEqual(good?.redirectUri, "connectstats-oauth://oauth-callback/garmin")
        XCTAssertEqual(good?.registerUrl.absoluteString, "https://example.test/prod/api/connectstats/user_register_oauth2")
        for json in [ #"{"status": 1}"#, #"{"status": 1, "garmin_login": "oauth2"}"#, #"{"status": 0, "garmin_login": "oauth2", "garmin_client_id": "an-id"}"# ] {
            let missing = try await configuration(json)
            XCTAssertNil(missing, json)
        }
    }

    // MARK: - Login storage

    func testLoginIsKeptPerServer() throws {
        let settings = FITSettings(path: self.settingsPath)
        let store = ServerLoginStore(settings: settings, secrets: self.secrets, server: self.server)
        XCTAssertNil(store.load())
        try store.save(self.login)

        let written = try String(contentsOfFile: self.settingsPath, encoding: .utf8)
        XCTAssertFalse(written.contains(self.login.serverToken), "only in the keychain")

        let reopened = FITSettings(path: self.settingsPath)
        XCTAssertEqual(ServerLoginStore(settings: reopened, secrets: self.secrets, server: self.server).load(), self.login)
        XCTAssertNil(ServerLoginStore(settings: reopened, secrets: self.secrets, server: .production).load(), "another server's login")

        store.clear(self.login)
        XCTAssertNil(store.load())
        XCTAssertTrue(self.secrets.values.isEmpty)
        XCTAssertEqual(store.databaseFileName(for: self.login), self.database)
        XCTAssertEqual(ServerLoginStore(settings: settings, secrets: self.secrets, server: .production).databaseFileName(for: self.login), "activities_cs_456.db")
    }

    func testGarminLoginIsRemoved() throws {
        let name = "invented_user"
        let database = FITGarminCleanup.databaseFileName(loginName: name)
        XCTAssertEqual(FITGarminCleanup.databaseFileName(loginName: "a:b/c@example.test"), "activities_abc@example.test.db", "as 3.5 named it")
        let files = [ database, "\(name).json" ]
        for file in files {
            try Data("{}".utf8).write(to: URL(fileURLWithPath: RZFileOrganizer.writeableFilePath(file)))
        }
        defer {
            files.forEach { try? FileManager.default.removeItem(atPath: RZFileOrganizer.writeableFilePath($0)) }
        }
        self.secrets.values = [ FITGarminCleanup.loginNameKey: name, FITGarminCleanup.passwordKey: "invented" ]

        let settings = FITSettings(path: self.settingsPath)
        let cleanup = FITGarminCleanup(settings: settings, secrets: self.secrets)
        cleanup.removeLogin()
        XCTAssertTrue(self.secrets.values.isEmpty)
        XCTAssertEqual(settings[.listDatabase], database, "the old list stays until the first sign in")
        XCTAssertNotNil(RZFileOrganizer.writeableFilePathIfExists("\(name).json"), "until signed in")

        cleanup.removeListCaches()
        XCTAssertNil(RZFileOrganizer.writeableFilePathIfExists("\(name).json"))
        XCTAssertNotNil(RZFileOrganizer.writeableFilePathIfExists(database))
    }

    // MARK: - Manager

    @MainActor private func manager(organizer : ActivitiesOrganizer, browser : GCGarminOAuth2Login.Browser? = nil,
                                    handler : @escaping ServerMock.Handler) -> FITDownloadManager {
        return FITDownloadManager(organizer: organizer, worker: DispatchQueue(label: "test"), settings: FITSettings(path: self.settingsPath),
                                  secrets: self.secrets, server: self.server, session: ServerMock.session(handler: handler), browser: browser)
    }

    @MainActor func testSignInListAndDownload() async throws {
        let fitFile = self.fitFile
        let organizer = ActivitiesOrganizer()
        let manager = self.manager(organizer: organizer, browser: { url, completion in
            // Garmin's page: sends back the state it got
            let state = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value ?? ""
            completion(URL(string: "connectstats-oauth://oauth-callback/garmin?code=a-code&state=\(state)"), nil)
            return true
        }, handler: { request in
            switch request.url!.lastPathComponent {
            case "api":
                return (200, Data(#"{"status": 1, "garmin_login": "oauth2", "garmin_client_id": "an-id"}"#.utf8))
            case "user_register_oauth2":
                return (200, Data(#"{"token_id": 123, "cs_user_id": 456, "server_token": "invented-token", "activity_export": true}"#.utf8))
            case "search":
                return (200, ServerFixture.page([ ServerFixture.activity(1), ServerFixture.activity(2) ], total: 2, extra: [ "backfill": "needs_permission" ]))
            case "file":
                return (200, ServerMock.value("activity_id", request) == "1001" ? fitFile : Data())
            default:
                return (404, Data())
            }
        })
        manager.start()
        XCTAssertEqual(manager.signInState, .signedOut)

        let listed = expectation(forNotification: FITDownloadManager.Notifications.listEnd, object: manager)
        manager.signIn(anchor: nil)
        XCTAssertEqual(manager.signInState, .signingIn)
        await fulfillment(of: [ listed ], timeout: 10.0)
        XCTAssertEqual(manager.signInState, .signedIn)
        XCTAssertEqual(manager.login, self.login)
        XCTAssertEqual(organizer.activityList.map { $0.activityId }, [ "900001", "900002" ])
        XCTAssertTrue(manager.statusDescription.contains("historical data"), manager.statusDescription)

        let downloaded = expectation(forNotification: FITDownloadManager.Notifications.downloaded, object: nil) { $0.object as? String == "900001" }
        let finished = expectation(forNotification: FITDownloadManager.Notifications.filesEnd, object: manager)
        manager.downloadFitFiles(activities: organizer.activityList)
        await fulfillment(of: [ downloaded, finished ], timeout: 10.0)
        XCTAssertTrue(organizer.activityList[0].downloaded)
        XCTAssertFalse(organizer.activityList[1].downloaded, "an empty answer isn't a file")
        XCTAssertTrue(manager.statusDescription.contains("no FIT file"), manager.statusDescription)

        // The next launch finds the login and the list
        let next = ActivitiesOrganizer()
        let relaunched = self.manager(organizer: next, handler: { _ in (500, Data()) })
        relaunched.start()
        XCTAssertEqual(relaunched.signInState, .signedIn)
        let shown = expectation(forNotification: ActivitiesOrganizer.Notifications.listChange, object: next)
        relaunched.loadDatabase()
        await fulfillment(of: [ shown ], timeout: 10.0)
        XCTAssertEqual(next.count, 2)

        relaunched.signOut()
        XCTAssertEqual(relaunched.signInState, .signedOut)
        XCTAssertTrue(self.secrets.values.isEmpty)
        XCTAssertEqual(next.count, 2, "the list stays")
    }

    @MainActor func testRefusedLoginSignsOut() async throws {
        try ServerLoginStore(settings: FITSettings(path: self.settingsPath), secrets: self.secrets, server: self.server).save(self.login)
        let manager = self.manager(organizer: ActivitiesOrganizer(), handler: { _ in (401, Data()) })
        manager.start()
        XCTAssertEqual(manager.signInState, .signedIn)

        let ended = expectation(forNotification: FITDownloadManager.Notifications.listEnd, object: manager)
        manager.refresh()
        await fulfillment(of: [ ended ], timeout: 10.0)
        XCTAssertEqual(manager.signInState, .signedOut)
        XCTAssertTrue(self.secrets.values.isEmpty)
        XCTAssertTrue(manager.statusDescription.contains("sign in again"), manager.statusDescription)

        XCTAssertEqual(ServerMock.requests.count, 1)
        manager.refresh()
        XCTAssertEqual(ServerMock.requests.count, 1, "nothing is asked without a login")
    }

    /// Signing out and back in while the list and a file are still on their way
    @MainActor func testSignInAgainStartsNewDownloads() async throws {
        let fitFile = self.fitFile
        let store = ServerLoginStore(settings: FITSettings(path: self.settingsPath), secrets: self.secrets, server: self.server)
        try store.save(self.login)
        let organizer = ActivitiesOrganizer()
        let settings = FITSettings(path: self.settingsPath)
        let session = ServerMock.session { request in
            if request.url!.lastPathComponent == "search" {
                return (200, ServerFixture.page([ ServerFixture.activity(1) ], total: 1))
            }
            return (200, fitFile)
        }
        let manager = FITDownloadManager(organizer: organizer, worker: DispatchQueue(label: "test"), settings: settings,
                                         secrets: self.secrets, server: self.server, session: session)
        let signInAgain = {
            manager.signOut()
            try ServerLoginStore(settings: settings, secrets: self.secrets, server: self.server).save(self.login)
            manager.start()
            XCTAssertEqual(manager.signInState, .signedIn)
        }
        manager.start()

        // Nothing is awaited in between, so that the first task is still there
        manager.refresh()
        try signInAgain()
        let listed = expectation(forNotification: FITDownloadManager.Notifications.listEnd, object: manager)
        manager.refresh()
        await fulfillment(of: [ listed ], timeout: 10.0)
        XCTAssertEqual(organizer.activityList.map { $0.activityId }, [ "900001" ])

        manager.downloadFitFiles(activities: organizer.activityList)
        try signInAgain()
        let finished = expectation(forNotification: FITDownloadManager.Notifications.filesEnd, object: manager)
        manager.downloadFitFiles(activities: organizer.activityList)
        await fulfillment(of: [ finished ], timeout: 10.0)
        XCTAssertTrue(organizer.activityList[0].downloaded)
        XCTAssertEqual(manager.statusDescription, "Ready")
    }

    /// What the user is told when files don't arrive
    @MainActor func testFileNotices() async throws {
        try ServerLoginStore(settings: FITSettings(path: self.settingsPath), secrets: self.secrets, server: self.server).save(self.login)
        let organizer = ActivitiesOrganizer()
        let manager = self.manager(organizer: organizer, handler: { request in
            if request.url!.lastPathComponent == "search" {
                return (200, ServerFixture.page([ ServerFixture.activity(1), ServerFixture.activity(2) ], total: 2))
            }
            return ServerMock.value("activity_id", request) == "1001" ? (200, Data()) : (503, Data())
        })
        manager.start()
        let listed = expectation(forNotification: FITDownloadManager.Notifications.listEnd, object: manager)
        manager.refresh()
        await fulfillment(of: [ listed ], timeout: 10.0)

        // One has no file, then the server fails: the failure is told
        let failed = expectation(forNotification: FITDownloadManager.Notifications.filesEnd, object: manager)
        manager.downloadFitFiles(activities: organizer.activityList.sorted { $0.activityId < $1.activityId })
        await fulfillment(of: [ failed ], timeout: 10.0)
        XCTAssertTrue(manager.statusDescription.contains("503"), manager.statusDescription)

        // From the list of a version before 3.6: no server id, so nothing is asked
        let json = try JSONDecoder().decode(JSON.self, from: ServerFixture.page([ ServerFixture.activity(3, without: [ "cs_activity_id" ]) ]))
        let old = try XCTUnwrap(Activity(json: try XCTUnwrap(json["activityList"]?.arrayValue?.first?.objectValue)))
        XCTAssertNil(old.serverActivityId)
        let asked = ServerMock.requests.count
        let ended = expectation(forNotification: FITDownloadManager.Notifications.filesEnd, object: manager)
        manager.downloadFitFiles(activities: [ old ])
        await fulfillment(of: [ ended ], timeout: 10.0)
        XCTAssertEqual(ServerMock.requests.count, asked)
        XCTAssertTrue(manager.statusDescription.contains("Refresh the list first"), manager.statusDescription)
    }

    @MainActor func testServerErrorKeepsTheLogin() async throws {
        try ServerLoginStore(settings: FITSettings(path: self.settingsPath), secrets: self.secrets, server: self.server).save(self.login)
        let manager = self.manager(organizer: ActivitiesOrganizer(), handler: { _ in (503, Data()) })
        manager.start()
        let ended = expectation(forNotification: FITDownloadManager.Notifications.listEnd, object: manager)
        manager.refresh()
        await fulfillment(of: [ ended ], timeout: 10.0)
        XCTAssertEqual(manager.signInState, .signedIn)
        XCTAssertTrue(manager.statusDescription.contains("503"), manager.statusDescription)
    }
}
