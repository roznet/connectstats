//  MIT License
//
//  Created on 13/04/2021 for ConnectStats
//
//  Copyright (c) 2021 Brice Rosenzweig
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



import UIKit
import RZUtilsSwift

class GCConnectStatsRequestBackgroundSearch: GCConnectStatsRequest, @unchecked Sendable {
    
    static let kActivityRequestCount : UInt = 20
    /// Server maximum for `after_activity_id` requests
    static let kCursorRequestCount : UInt = 100
    private var searchMore : Bool = false
    private let start : UInt
    /// Sync cursor (`after_activity_id`): one request per wake for what arrived since,
    /// whatever its date. nil until a foreground sync stored one (or on an old server):
    /// then offset paging, newest first.
    let cursor : Int?
    /// `paging.max_activity_id` of the answer, nil when the server did not send one
    private(set) var nextCursor : Int? = nil
    private let requestMode : gcRequestMode
    private let cache : GCWebRequestCache
    
    // by default try to download up to 5 tracks/activities
    var loadTracks = 5
    /// Downloads the FIT files of new activities on a background URLSession (set by
    /// GCBackgroundSync in the app). When nil, they are queued as web requests.
    nonisolated(unsafe) static var fitDownloader : (([GCActivity]) -> Void)? = nil
    var addedActivities : [GCActivity] = []
    
    @objc convenience init(requestMode : gcRequestMode, cacheDb : FMDatabase) {
        var cursor : Int? = nil
        if requestMode == .downloadAndProcess {
            let stored = GCAppGlobal.profile().serviceCursor(gcService.connectStats)
            cursor = stored > 0 ? stored : nil
        }
        self.init(requestMode: requestMode, cacheDb: cacheDb, cursor: cursor)
    }

    init(requestMode : gcRequestMode, cacheDb : FMDatabase, cursor : Int?) {
        self.start = 0
        self.cursor = cursor
        self.requestMode = requestMode
        self.cache = GCWebRequestCache(db: cacheDb, classname: String(describing: type(of: self)))
        super.init()
    }
    
    init(nextWith current: GCConnectStatsRequestBackgroundSearch) {
        // only offset paging pages: a cursor sync is one request per wake
        self.cursor = nil
        self.start = current.start + Self.kActivityRequestCount
        self.requestMode = current.requestMode
        self.cache = current.cache
        super.init(nextWith: current)
    }
    
    override var urlDescription: String! {
        return GCWebConnectStatsSearch(GCAppGlobal.webConnectsStatsConfig())
    }
    
    @objc override func preparedUrlRequest() -> URLRequest? {
        switch self.requestMode {
        case .downloadAndProcess,.downloadAndCache:
            if self.isSignedIn(){
                let path = GCWebConnectStatsSearch(GCAppGlobal.webConnectsStatsConfig())
                let params : [AnyHashable: Any]
                if let cursor = self.cursor {
                    params = [
                        "token_id": self.tokenId,
                        "after_activity_id": cursor,
                        "limit": Self.kCursorRequestCount,
                        "background":1
                    ]
                } else {
                    params = [
                        "token_id": self.tokenId,
                        "start":self.start,
                        "limit":Self.kActivityRequestCount,
                        "background":1
                    ]
                }
                return self.preparedUrlRequest(path, params: params)
            }else{
                RZSLog.warning("Not signed in")
            }
        default:
            return nil
        }
        return nil
    }
    
    func searchFileName(page : UInt) -> String {
        return "last_connectstats_search_\(page).json"
    }

    func processSaveDataToCache() {
        guard let data = self.theString?.data(using: .utf8)
        else {
            RZSLog.info("invalid data skipping background update")
            self.processDone()
            return
        }
        
        self.cache.save(data: data, filename: self.searchFileName(page: self.start))
        
        self.processDone()
    }
    
    func processDataFromCache(){
        self.searchMore = self.cache.retrieve() {
            data in
            self.process(parse: data)
            return true
        }
        if( !self.searchMore ){
            self.processDone()
        }
    }
    
    func processDataAndParse(){
        guard let data = self.theString?.data(using: .utf8)
        else {
            RZSLog.info("invalid data skipping background update")
            self.processDone()
            return
        }
        
        self.process(parse: data)
    }
    
    func process(parse data : Data){
        guard self.checkNoErrors()
        else {
            RZSLog.info("Failed to fetch skipping background update")
            self.processDone()
            return
        }
        RZSLog.info("starting async parsing")
        GCAppGlobal.worker().async {
            let parser = GCConnectStatsSearchJsonParser(data: data)
            RZSLog.info("finished parsing \(parser)")
            if parser.success{
                self.addActivities(from: parser, to: GCAppGlobal.organizer())
                if self.requestMode == .downloadAndProcess {
                    // not from the cache, which can be old
                    self.recordHistoryPermissionNeeded(parser.historyPermissionNeeded)
                    // Beside this request, which doesn't wait for it
                    GCGarminHealth.record(status: parser.healthStatus, history: parser.healthHistoryStatus, tokenId: self.tokenId)
                }
                if self.cursor != nil && self.requestMode == .downloadAndProcess {
                    // A server without the cursor (rolled back) clears it: the next
                    // foreground sync seeds it again
                    let store = self.nextCursor ?? 0
                    if store == 0 {
                        RZSLog.warning("background answer after \(self.cursor ?? 0) has no max_activity_id, clearing the cursor")
                    }
                    DispatchQueue.main.async {
                        GCAppGlobal.profile().serviceCursor(gcService.connectStats, set: store)
                        GCAppGlobal.saveSettings()
                    }
                }
            }
            self.processDone()
        }

    }
    
    @objc override func process() {
        switch self.requestMode {
        case .downloadAndProcess:
            self.processDataAndParse()
        case .downloadAndCache:
            self.processSaveDataToCache()
        case .processCache:
            self.processDataFromCache()
        default:
            self.processDataAndParse()
        }
    }
    
    func addActivities(from parser : GCConnectStatsSearchJsonParser, to organizer: GCActivitiesOrganizer){
        self.nextCursor = parser.maxActivityId?.intValue
        // A cursor page is ordered by server id, not date: not first, no delete check
        let listRegister = GCActivitiesOrganizerListRegister(for: parser.activities, from:GCService(gcService.connectStats), isFirst: self.start == 0 && self.cursor == nil)
        if self.cursor != nil {
            listRegister.detectDeletes = false
        }
        listRegister.earlierActivityId = GCAccountDeletion.earlierActivityId
        listRegister.updateNewOnly = true;
        // don't use the normal download track, we'll use dedicated background load
        listRegister.loadTracks = 0;
        listRegister.add(to: organizer)
        if listRegister.childIds != nil {
            RZSLog.warning("ChildIDs not supported for connectstats")
        }
        if let addedActivities = listRegister.addedActivities {
            self.addedActivities.append(contentsOf: addedActivities)
            RZSLog.info("Found new activities, background downloading trackpoints for \(addedActivities.count) activities")
            if self.loadTracks > 0, self.requestMode == .downloadAndProcess, let downloader = Self.fitDownloader {
                downloader( Array(addedActivities.prefix(self.loadTracks)) )
                self.loadTracks = 0
            }
            for act in addedActivities {
                if self.loadTracks > 0 {
                    let req = GCConnectStatsRequestBackgroundFitFile(activity: act, requestMode: self.requestMode, cacheDb: organizer.db)
                    GCAppGlobal.web().add(req)
                    self.loadTracks -= 1
                }
            }
        }
        if self.cursor != nil {
            // one request per wake: anything left comes with the next wake or sync
            self.searchMore = false
        } else {
            self.searchMore = listRegister.shouldSearchForMore(with: Self.kActivityRequestCount, reloadAll: false)
        }
    }
    
    @objc override var nextReq: GCWebRequestStandard? {
        if self.searchMore {
            return GCConnectStatsRequestBackgroundSearch(nextWith: self)
        }
        return nil
    }
    
    /// Register a cursor page (`after_activity_id` answer) as a background wake would.
    /// Returns the cursor to store, -1 when the answer has none (old server).
    @objc static func testCursorPage(organizer: GCActivitiesOrganizer, data: Data, cursor: Int) -> Int {
        let search = GCConnectStatsRequestBackgroundSearch(requestMode: .processCache, cacheDb: organizer.db, cursor: cursor)
        let parser = GCConnectStatsSearchJsonParser(data: data)
        if parser.success {
            search.loadTracks = 0
            search.addActivities(from: parser, to: organizer)
        }
        return search.nextCursor ?? -1
    }

    @discardableResult
    @objc static func test(organizer: GCActivitiesOrganizer, path : String, mode: gcRequestMode) -> GCActivitiesOrganizer{
        let search = GCConnectStatsRequestBackgroundSearch(requestMode: .processCache, cacheDb: organizer.db)
        
        var isDirectory : ObjCBool = false
        
        if FileManager.default.fileExists(atPath:path, isDirectory: &isDirectory) {
            var fileURL = URL(fileURLWithPath: path)
            if isDirectory.boolValue {
                fileURL.appendPathComponent(search.searchFileName(page: 0))
            }
            if( mode == .processCache){
                search.cache.retrieve(){
                    data in
                    let parser = GCConnectStatsSearchJsonParser(data: data)
                    if parser.success {
                        search.loadTracks = 0
                        search.addActivities(from: parser, to: organizer)
                    }
                    return true
                }
            }else{
                if let data = try? Data(contentsOf: fileURL) {
                    switch mode {
                    case .downloadAndCache:
                        search.theString = String(data: data, encoding: .utf8)
                        search.processSaveDataToCache()
                    case .downloadAndProcess:
                        let parser = GCConnectStatsSearchJsonParser(data: data)
                        if parser.success {
                            search.loadTracks = 0
                            search.addActivities(from: parser, to: organizer)
                        }
                        if isDirectory.boolValue && search.addedActivities.count > 0 {
                            for act in search.addedActivities {
                                GCConnectStatsRequestBackgroundFitFile.test(activity: act, path: path, mode: .downloadAndProcess)
                            }
                        }
                    default:
                        break
                    }
                }
            }
        }
        return organizer
        
    }
}
