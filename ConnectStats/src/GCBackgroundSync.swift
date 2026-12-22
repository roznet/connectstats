//  MIT License
//
//  Created on 07/12/2026 for ConnectStats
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

import UIKit
import BackgroundTasks
import UserNotifications
import RZUtilsSwift

/// What the sync needs from the app: a seam so tests can drive the state machine
/// with a fake clock and fake web queue (GCTestNotifications).
protocol GCBackgroundSyncHost: AnyObject {
    /// ConnectStats signed in and its first full sync done
    var canSync: Bool { get }
    /// The organizer has its summary loaded from the database
    var organizerLoaded: Bool { get }
    /// Start loading the summary: nothing else does after a launch in the background,
    /// where no scene becomes active
    func loadOrganizer()
    /// The web queue's handler (`GCWebConnect.notificationHandler`)
    var webNotificationHandler: GCWebNotificationHandler? { get set }
    /// Queue the background search; false when nothing was queued
    func startBackgroundUpdate() -> Bool
    /// Run block on the main queue after delay (0: next turn of the main queue)
    func schedule(after delay: TimeInterval, _ block: @escaping () -> Void)
    func now() -> Date
}

/// The real app: GCAppGlobal and the main queue
final class GCBackgroundSyncAppHost: GCBackgroundSyncHost {
    var canSync: Bool {
        let profile = GCAppGlobal.profile()
        return profile.configGetBool(CONFIG_CONNECTSTATS_ENABLE, defaultValue: false)
            && profile.serviceCompletedFull(gcService.connectStats)
            && profile.serviceSuccess(gcService.connectStats)
    }
    var organizerLoaded: Bool {
        return GCAppGlobal.organizer().fullyLoaded
    }
    func loadOrganizer() {
        // on the worker queue, and a no-op when already loaded or loading
        GCAppGlobal.organizer().ensureSummaryLoaded()
    }
    var webNotificationHandler: GCWebNotificationHandler? {
        get { return GCAppGlobal.web().notificationHandler }
        set { GCAppGlobal.web().notificationHandler = newValue }
    }
    func startBackgroundUpdate() -> Bool {
        return GCAppGlobal.web().servicesBackgroundUpdate()
    }
    func schedule(after delay: TimeInterval, _ block: @escaping () -> Void) {
        if delay <= 0 {
            DispatchQueue.main.async(execute: block)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: block)
        }
    }
    func now() -> Date {
        return Date()
    }
}

/// Every background entry point that imports new ConnectStats activities:
/// a push wake, a `BGAppRefreshTask`, and the background `URLSession` that
/// downloads their FIT files. See designs/service-integrations.md, Background Sync.
///
/// - The activity list is imported by the usual `GCConnectStatsRequestBackgroundSearch`
///   (download and process), once the organizer has loaded its summary from the
///   database: after a cold launch in the background it is still loading.
/// - FIT files go to a background `URLSession`, so the download carries on after the
///   app is suspended; iOS relaunches the app to hand the file over.
/// - The completion handler of a wake is always called within `wakeBudget`.
@objc final class GCBackgroundSync: NSObject, @unchecked Sendable {

    @objc static let shared = GCBackgroundSync(host: GCBackgroundSyncAppHost())

    let host: GCBackgroundSyncHost

    init(host: GCBackgroundSyncHost) {
        self.host = host
        super.init()
    }

    /// Listed in Info.plist `BGTaskSchedulerPermittedIdentifiers`
    static let refreshTaskIdentifier = "net.ro-z.connectstats.refresh"
    static let sessionIdentifier = "net.ro-z.connectstats.fitdownload"

    /// A push wake gets 30 s from iOS: keep a margin
    static let wakeBudget: TimeInterval = 25
    /// Longest wait for the organizer to load its summary before giving up
    static let organizerWait: TimeInterval = 15
    /// FIT files started per sync
    static let maxFitDownloads = 5
    /// How soon iOS may run the next background refresh
    static let refreshInterval: TimeInterval = 2 * 3600

    // main thread only
    private(set) var syncRunning = false
    /// Ends the running sync early (main thread), nil when none runs
    private var finishRunningSync: ((UIBackgroundFetchResult) -> Void)?
    private var syncFoundActivities = false
    // main thread only
    private var sessionCompletionHandler: (() -> Void)?

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    // MARK: - Setup

    /// Call from `application:didFinishLaunchingWithOptions:`, before it returns
    /// (BGTaskScheduler requires it).
    @objc func setup() {
        // Only background syncs use GCConnectStatsRequestBackgroundSearch (queued by
        // servicesBackgroundUpdate, called from runSync alone): foreground refreshes use
        // GCConnectStatsRequestSearch and keep their FIT downloads on the web queue.
        GCConnectStatsRequestBackgroundSearch.fitDownloader = { activities in
            GCBackgroundSync.shared.downloadFitFiles(for: activities)
        }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTaskIdentifier, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            GCBackgroundSync.shared.handle(refresh: refresh)
        }
        UNUserNotificationCenter.current().delegate = GCNotificationRouter.shared
        // reconnect to transfers started before a relaunch
        _ = self.session
    }

    // MARK: - Push wake

    /// `application:didReceiveRemoteNotification:fetchCompletionHandler:`
    @objc func handleRemoteNotification(_ userInfo: [AnyHashable: Any], completion: @escaping (UIBackgroundFetchResult) -> Void) {
        RZSLog.info("remote notification for activity \(userInfo["activity_id"] ?? "none")")
        self.runSync(budget: Self.wakeBudget, completion: completion)
    }

    // MARK: - Background refresh

    /// Ask iOS for a background refresh later. Call when the app goes to the background.
    @objc func scheduleRefresh() {
        guard self.host.canSync else {
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: Self.refreshInterval)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            RZSLog.info("background refresh not scheduled: \(error)")
        }
    }

    private func handle(refresh task: BGAppRefreshTask) {
        DispatchQueue.main.async {
            self.scheduleRefresh()
            // main thread only
            var expired = false
            task.expirationHandler = {
                DispatchQueue.main.async {
                    guard !expired else {
                        return
                    }
                    expired = true
                    task.setTaskCompleted(success: false)
                    // free the sync now, so the next wake is not answered by a dead one
                    self.cancelSync()
                }
            }
            self.runSync(budget: Self.wakeBudget) { result in
                if !expired {
                    task.setTaskCompleted(success: result != .failed)
                }
            }
        }
    }

    // MARK: - Sync

    /// Import new activities, then call completion exactly once, within budget.
    /// Main thread state machine: everything after the guards runs through `host.schedule`.
    func runSync(budget: TimeInterval, completion: @escaping (UIBackgroundFetchResult) -> Void) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.runSync(budget: budget, completion: completion) }
            return
        }
        guard !self.syncRunning else {
            // one already running answers for both
            completion(.noData)
            return
        }
        guard self.host.canSync else {
            completion(.noData)
            return
        }
        self.syncRunning = true
        self.syncFoundActivities = false
        let perf = RZPerformance.start()

        // Captured state, only read and written on the main thread (host.schedule)
        var finished = false
        var installedHandler = false
        let host = self.host
        let finish: (UIBackgroundFetchResult) -> Void = { result in
            if finished {
                return
            }
            finished = true
            self.syncRunning = false
            self.finishRunningSync = nil
            // only remove the handler this sync installed, never one a foreground refresh set
            if installedHandler {
                host.webNotificationHandler = nil
            }
            RZSLog.info("background sync done \(result.rawValue) \(perf?.description ?? "")")
            completion(result)
        }

        self.finishRunningSync = finish

        host.schedule(after: budget) {
            if !finished {
                RZSLog.info("background sync out of time")
            }
            finish(self.syncFoundActivities ? .newData : .noData)
        }

        self.whenOrganizerLoaded(timeout: min(Self.organizerWait, budget - 5)) { loaded in
            if finished {
                return
            }
            guard loaded else {
                RZSLog.info("background sync: organizer not loaded in time")
                finish(.noData)
                return
            }
            if host.webNotificationHandler != nil {
                // a foreground refresh owns the handler: keep it, and end on the budget timer
                RZSLog.info("background sync: notification handler in use, finishing on timer")
            } else {
                installedHandler = true
                host.webNotificationHandler = { notification in
                    switch notification {
                    case .end:
                        host.schedule(after: 0) { finish(self.syncFoundActivities ? .newData : .noData) }
                    case .error:
                        host.schedule(after: 0) { finish(.failed) }
                    default:
                        break
                    }
                }
            }
            if !host.startBackgroundUpdate() {
                finish(.noData)
            }
        }
    }

    /// iOS took the time back (BGAppRefreshTask expiration): end the running sync as failed. Main thread.
    func cancelSync() {
        if let finish = self.finishRunningSync {
            RZSLog.info("background sync cancelled")
            finish(.failed)
        }
    }

    /// Calls back on the main thread once the organizer has its summary loaded, or with false after timeout
    private func whenOrganizerLoaded(timeout: TimeInterval, _ block: @escaping (Bool) -> Void) {
        let host = self.host
        let deadline = host.now().addingTimeInterval(timeout)
        if !host.organizerLoaded {
            host.loadOrganizer()
        }
        func check() {
            if host.organizerLoaded {
                block(true)
            } else if host.now() > deadline {
                block(false)
            } else {
                host.schedule(after: 0.25) { check() }
            }
        }
        host.schedule(after: 0) { check() }
    }

    // MARK: - FIT files

    /// New activities were registered: the running sync reports `.newData`.
    /// Through host.schedule, so it lands before the `.end` that the same request posts later.
    func noteFoundActivities() {
        self.host.schedule(after: 0) {
            self.syncFoundActivities = true
        }
    }

    /// A finished background download holds a FIT file worth importing.
    /// Anything else (401 after an expired sign-in, 404 before the FIT is in, an empty body)
    /// is left to the normal load when the activity is opened.
    /// The body must look like a FIT file (".FIT" at bytes 8-11) or a TCX (XML), as
    /// `processParseData` accepts: a 200 carrying a JSON error is not cached as the track.
    static func isImportableFit(status: Int, data: Data) -> Bool {
        guard status == 200, data.count > 13 else {
            return false
        }
        let bytes = [UInt8](data.prefix(12))
        return bytes[8..<12].elementsEqual(Array(".FIT".utf8)) || bytes[0..<5].elementsEqual(Array("<?xml".utf8))
    }

    /// Start the FIT downloads of newly registered activities on the background session
    func downloadFitFiles(for activities: [GCActivity]) {
        guard !activities.isEmpty else {
            return
        }
        self.noteFoundActivities()
        // Activities past this cap get no FIT in this sync: the search request already set
        // loadTracks to 0, so they load their track when the user opens them (as before).
        for activity in activities.prefix(Self.maxFitDownloads) {
            let req = GCConnectStatsRequestBackgroundFitFile(activity: activity, requestMode: .downloadAndProcess, cacheDb: GCAppGlobal.db())
            guard let urlRequest = req.preparedUrlRequest() else {
                RZSLog.info("\(activity.activityId): no FIT request (not signed in?)")
                continue
            }
            let task = self.session.downloadTask(with: urlRequest)
            task.taskDescription = activity.activityId
            task.resume()
            RZSLog.info("\(activity.activityId): FIT download started in background")
        }
    }

    /// `application:handleEventsForBackgroundURLSession:completionHandler:`
    @objc func handleEvents(forBackgroundURLSession identifier: String, completion: @escaping () -> Void) -> Bool {
        guard identifier == Self.sessionIdentifier else {
            return false
        }
        DispatchQueue.main.async {
            self.sessionCompletionHandler = completion
            // recreates the session if the app was relaunched for it
            _ = self.session
        }
        return true
    }

    /// Parse the downloaded FIT into the activity, on the worker queue, once the organizer is loaded
    private func importFit(data: Data, activityId: String) {
        // called on the session's delegate queue: everything below, taskId included, is on main
        var taskId = UIBackgroundTaskIdentifier.invalid
        DispatchQueue.main.async {
            let app = UIApplication.shared
            taskId = app.beginBackgroundTask(withName: "import FIT") {
                app.endBackgroundTask(taskId)
                taskId = .invalid
            }
            self.whenOrganizerLoaded(timeout: Self.organizerWait) { loaded in
                guard loaded, let activity = GCAppGlobal.organizer().activity(forId: activityId) else {
                    RZSLog.info("\(activityId): downloaded FIT not imported (activity not found)")
                    if taskId != .invalid { app.endBackgroundTask(taskId) }
                    return
                }
                GCAppGlobal.worker().async {
                    let req = GCConnectStatsRequestBackgroundFitFile(activity: activity, requestMode: .downloadAndProcess, cacheDb: GCAppGlobal.db())
                    let path = RZFileOrganizer.writeableFilePath(req.fitFileName)
                    do {
                        try data.write(to: URL(fileURLWithPath: path), options: .atomic)
                    } catch {
                        RZSLog.error("\(activityId): failed to save FIT \(error)")
                    }
                    req.processParseData(data, filePath: path)
                    RZSLog.info("\(activityId): FIT imported in background (\(data.count) bytes)")
                    DispatchQueue.main.async {
                        // processParseData updated the summary: tell an open list to refresh
                        // (the track itself notifies through kGCActivityNotifyTrackpointReady)
                        NotificationCenter.default.post(name: NSNotification.Name(kNotifyOrganizerListChanged as String), object: nil)
                        if taskId != .invalid { app.endBackgroundTask(taskId) }
                    }
                }
            }
        }
    }
}

extension GCBackgroundSync: URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let activityId = downloadTask.taskDescription else {
            return
        }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        // the file at location is deleted when this returns: read it now
        guard let data = try? Data(contentsOf: location), Self.isImportableFit(status: status, data: data) else {
            // a 401 (expired sign-in) looks like "no FIT yet" otherwise: log the status loudly
            RZSLog.warning("\(activityId): background FIT download failed status=\(status)")
            return
        }
        self.importFit(data: data, activityId: activityId)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error {
            RZSLog.warning("\(task.taskDescription ?? "?"): background FIT download error \(error)")
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            if let handler = self.sessionCompletionHandler {
                self.sessionCompletionHandler = nil
                handler()
            }
        }
    }
}

/// Notification presentation and taps (`UNUserNotificationCenterDelegate`).
/// The server puts `activity_id` (its own id) in each "new activity" push, `mcp` in those
/// about connecting Claude.
@objc final class GCNotificationRouter: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    @objc static let shared = GCNotificationRouter()

    /// How long to keep trying to open a tapped activity that is not in the list yet
    static let focusTimeout: TimeInterval = 60

    // Seams for tests (GCTestNotifications): where the activity is looked up and opened
    var hasActivity: (String) -> Bool = { GCAppGlobal.organizer().activity(forId: $0) != nil }
    var openActivity: (String) -> Void = { GCAppGlobal.focus(onActivityId: $0) }
    var openClaude: (ConnectClaudePresenter.Push) -> Void = { push in MainActor.assumeIsolated { ConnectClaudePresenter.shared.open(push) } }
    var now: () -> Date = { Date() }

    // main thread only
    private(set) var pendingActivityId: String?
    private var pendingDeadline = Date.distantPast
    private var observers: [NSObjectProtocol] = []

    /// App activity id for the server's activity_id in a push payload
    static func activityId(from userInfo: [AnyHashable: Any]) -> String? {
        let raw: String?
        if let number = userInfo["activity_id"] as? NSNumber {
            raw = number.stringValue
        } else if let string = userInfo["activity_id"] as? String, !string.isEmpty {
            raw = string
        } else {
            raw = nil
        }
        guard let serviceId = raw else {
            return nil
        }
        return GCService(gcService.connectStats).activityId(fromServiceId: serviceId)
    }

    // Shown while the app is open: banner and list, the background sync refreshes the data
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    // Tap: open the activity
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let userInfo = response.notification.request.content.userInfo
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier, let push = ConnectClaudePresenter.Push(userInfo: userInfo) {
            // Only opens the screen: the server says what is waiting
            DispatchQueue.main.async {
                self.openClaude(push)
            }
        } else if response.actionIdentifier == UNNotificationDefaultActionIdentifier, let activityId = Self.activityId(from: userInfo) {
            DispatchQueue.main.async {
                self.focus(activityId: activityId)
            }
        }
        completionHandler()
    }

    /// Open the activity now if it is in the list, else when it arrives (load or refresh)
    func focus(activityId: String) {
        self.pendingActivityId = activityId
        self.pendingDeadline = self.now().addingTimeInterval(Self.focusTimeout)
        if !self.tryFocus() && self.observers.isEmpty {
            let center = NotificationCenter.default
            for name in [kNotifyOrganizerListChanged, kNotifyOrganizerLoadComplete] {
                self.observers.append(center.addObserver(forName: NSNotification.Name(name as String), object: nil, queue: .main) { [weak self] _ in
                    _ = self?.tryFocus()
                })
            }
            // the UI may simply not be up yet after a cold launch
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                _ = self?.tryFocus()
            }
            // past the deadline tryFocus gives up and removes the observers, even if no
            // organizer notification comes to trigger it
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.focusTimeout + 1.0) { [weak self] in
                _ = self?.tryFocus()
            }
        }
    }

    @discardableResult
    func tryFocus() -> Bool {
        guard let activityId = self.pendingActivityId else {
            self.stopObserving()
            return true
        }
        if self.now() > self.pendingDeadline {
            RZSLog.info("\(activityId): tapped activity never arrived")
            self.pendingActivityId = nil
            self.stopObserving()
            return true
        }
        guard self.hasActivity(activityId) else {
            return false
        }
        RZSLog.info("\(activityId): opening tapped activity")
        self.pendingActivityId = nil
        self.stopObserving()
        self.openActivity(activityId)
        return true
    }

    private func stopObserving() {
        for observer in self.observers {
            NotificationCenter.default.removeObserver(observer)
        }
        self.observers = []
    }
}
