//  MIT License
//
//  Created on 30/11/2026 for ConnectStats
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

/// What changed in the model, as seen by a modern screen.
enum ModelChange: Hashable, Sendable {
    /// The list of activities, or many of them, changed: rebuild.
    case activitiesChanged
    /// One activity's data changed, or it was just added. Callers check which.
    case activityUpdated(String)
    /// `kNotifySettingsChange`: units, first day of week, ... may have changed.
    case settingsChanged
    /// Web connection progress (`GCWebConnect` notify), with its status string if any.
    case webStatus(String?)
    /// The web connection reported an error (`NOTIFY_ERROR`). Kept apart from
    /// `.webStatus` so coalescing, which keeps only the last status, never drops it.
    case webError
    /// The derived organizer (best rolling, history) finished a step.
    case derivedChanged
    /// Garmin's health days changed (`GarminHealth.didChange`).
    case healthChanged
}

/// Bridges the Obj-C model's change callbacks to Swift concurrency
/// (`designs/ui-modernization.md` §4.2).
///
/// Attaches as an `RZChildObject` to the organizer, web and derived organizer, observes
/// the settings and organizer notifications, and publishes a **coalesced**
/// `AsyncStream<ModelChange>`: changes arriving within `coalesceInterval` are merged into
/// one batch, `.activitiesChanged` absorbs any `.activityUpdated`, duplicates are dropped.
///
/// The RZUtils dependency lists do not retain their children, so the observer detaches in
/// `deinit`. Whoever owns it (a screen's store) must keep it alive while observing.
final class ModelObserver: NSObject, RZChildObject {

    let changes: AsyncStream<ModelChange>

    private let continuation: AsyncStream<ModelChange>.Continuation
    // Typed as the RZUtils parent so tests can drive the observer without a database.
    private let organizer: RZParentObject?
    private let web: RZParentObject?
    private let derived: RZParentObject?
    private let notificationCenter: NotificationCenter
    private let coalesceInterval: TimeInterval
    private var tokens: [NSObjectProtocol] = []

    // Pending batch. Only touched on the main queue.
    private var pending: [ModelChange] = []
    private var flushScheduled = false

    /// Notification names that mean "the activity list changed".
    static let listNotifications: [String] = [
        kNotifyOrganizerLoadComplete,
        kNotifyOrganizerListChanged,
        kNotifyOrganizerReset,
    ]

    /// - Parameters:
    ///   - organizer: usually `GCAppGlobal.organizer()`
    ///   - web: usually `GCAppGlobal.web()`, for refresh status
    ///   - derived: usually `GCAppGlobal.derived()`
    init(organizer: RZParentObject?,
         web: RZParentObject? = nil,
         derived: RZParentObject? = nil,
         notificationCenter: NotificationCenter = .default,
         coalesceInterval: TimeInterval = 0.1) {
        let (stream, continuation) = AsyncStream.makeStream(of: ModelChange.self, bufferingPolicy: .unbounded)
        self.changes = stream
        self.continuation = continuation
        self.organizer = organizer
        self.web = web
        self.derived = derived
        self.notificationCenter = notificationCenter
        self.coalesceInterval = coalesceInterval
        super.init()

        organizer?.attach(self)
        web?.attach(self)
        derived?.attach(self)

        for name in ModelObserver.listNotifications {
            observe(name) { .activitiesChanged }
        }
        observe(kNotifySettingsChange) { .settingsChanged }
        // A `near me` search depends on the current location: re-run it when one arrives.
        observe(kNotifyLocationRequestComplete) { .activitiesChanged }
        observe(GarminHealth.didChange.rawValue) { .healthChanged }
    }

    deinit {
        organizer?.detach(self)
        web?.detach(self)
        derived?.detach(self)
        for token in tokens {
            notificationCenter.removeObserver(token)
        }
        continuation.finish()
    }

    private func observe(_ name: String, change: @escaping () -> ModelChange) {
        let token = notificationCenter.addObserver(forName: Notification.Name(name), object: nil, queue: nil) { [weak self] _ in
            self?.receive(change())
        }
        tokens.append(token)
    }

    // MARK: - RZChildObject

    func notifyCallBack(_ theParent: Any!, info theInfo: RZDependencyInfo!) {
        let parent = theParent.map { $0 as AnyObject }
        let string = theInfo?.stringInfo
        if let organizer = organizer, parent === organizer {
            receive(ModelObserver.organizerChange(stringInfo: string))
        } else if let web = web, parent === web {
            receive(string == NOTIFY_ERROR ? .webError : .webStatus(string))
        } else if let derived = derived, parent === derived {
            receive(.derivedChanged)
        }
    }

    /// The organizer notifies with `nil` or a marker string for list changes, and with an
    /// activity id when one activity was updated or added.
    static func organizerChange(stringInfo: String?) -> ModelChange {
        guard let string = stringInfo, !string.isEmpty,
              string != NOTIFY_CHANGE, string != NOTIFY_END else {
            return .activitiesChanged
        }
        return .activityUpdated(string)
    }

    // MARK: - Coalescing

    /// Callbacks arrive on the main thread or a worker; batching happens on main.
    private func receive(_ change: ModelChange) {
        if Thread.isMainThread {
            enqueue(change)
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.enqueue(change)
            }
        }
    }

    private func enqueue(_ change: ModelChange) {
        pending.append(change)
        guard !flushScheduled else {
            return
        }
        flushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + coalesceInterval) { [weak self] in
            self?.flush()
        }
    }

    private func flush() {
        let batch = ModelObserver.coalesce(pending)
        pending.removeAll()
        flushScheduled = false
        for change in batch {
            continuation.yield(change)
        }
    }

    /// Merge a batch: order of first appearance, no duplicates, `.activitiesChanged`
    /// replaces every `.activityUpdated`, and only the latest `.webStatus` is kept.
    static func coalesce(_ changes: [ModelChange]) -> [ModelChange] {
        let fullReload = changes.contains(.activitiesChanged)
        let lastWeb = changes.last(where: { if case .webStatus = $0 { return true } else { return false } })
        var seen = Set<ModelChange>()
        var rv: [ModelChange] = []
        for change in changes {
            switch change {
            case .activityUpdated where fullReload:
                continue
            case .webStatus:
                if change != lastWeb { continue }
            default:
                break
            }
            if seen.insert(change).inserted {
                rv.append(change)
            }
        }
        return rv
    }
}
