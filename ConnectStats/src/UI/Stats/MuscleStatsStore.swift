//  MIT License
//
//  Created on 26/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import Observation
import RZUtils

/// The muscles card of the Stats dashboard: the strength sessions of the period on screen. Shows what is
/// saved at once, then reads the sessions that never were, one at a time on the worker, from what the
/// phone has. The ones left need a download.
@MainActor
@Observable
final class MuscleStatsStore {

    /// What the card says about sessions it doesn't have.
    struct Reading: Equatable {
        /// Sessions of the period.
        var total = 0
        /// Not read yet, and could be.
        var unread = 0
        /// Without any record of their sets, and none to get.
        var unavailable = 0
        var isWorking = false
        /// Offer to download the unread ones.
        var canDownload = false
    }

    /// What it needs from the app, replaced in tests.
    struct Source {
        var worker: DispatchQueue
        var db: () -> FMDatabase?
        /// Off the main thread.
        var onPhone: (GCActivity) -> [StrengthSetMessage]? = { $0.strengthSetsOnPhone() }
        var isDownloadable: (GCActivity) -> Bool = { _ in false }
        /// Without being asked.
        var downloadsAlone: () -> Bool = { false }
        /// Returns once every request ended, well or not.
        var download: ([GCActivity]) async -> Void = { _ in }
    }

    /// Downloads in a row before looking at what came: as many as a refresh gets of missing details.
    static let batch = 15

    private(set) var model: MuscleModel?
    private(set) var reading = Reading()

    @ObservationIgnored private let source: Source
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var request: StatsSource.Request?
    /// Asked once since the app started: a file the server doesn't have isn't asked for again and again.
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private var isDownloading = false
    /// The last download brought nothing (offline, a server in trouble): only the user starts another.
    @ObservationIgnored private var gaveUp = false

    init(source: Source) {
        self.source = source
    }

    /// `nil`, or a type other than strength: no card.
    func rebuild(_ request: StatsSource.Request?) {
        generation += 1
        let gen = generation
        guard let request, StrengthPeriod.applies(to: request.controls) else {
            self.request = nil
            model = nil
            reading = Reading()
            return
        }
        self.request = request
        let source = self.source
        source.worker.async { [weak self] in
            let period = StrengthPeriod(activities: StrengthPeriod.activities(request), db: source.db())
            let model = MuscleStatsStore.model(period)
            Task { @MainActor [weak self] in self?.publish(period, model, left: period.unread, generation: gen) }
        }
    }

    nonisolated static func model(_ period: StrengthPeriod, table: MuscleTable = .shared) -> MuscleModel? {
        StrengthBuilder(system: GCUnit.getGlobalSystem(), locale: .autoupdatingCurrent)
            .muscles(for: period.sessions, table: table, isPartial: !period.unread.isEmpty)
    }

    /// - Parameter left: the unread ones that weren't looked for on the phone yet.
    private func publish(_ period: StrengthPeriod, _ model: MuscleModel?, left: [GCActivity], generation gen: Int) {
        guard gen == generation else { return }
        self.model = model
        let unread = period.unread
        let toDownload = unread.filter { source.isDownloadable($0) }
        let toAsk = toDownload.filter { !asked.contains($0.activityId) }
        reading = Reading(total: period.activities.count, unread: left.isEmpty ? toDownload.count : unread.count,
                          unavailable: left.isEmpty ? unread.count - toDownload.count : 0,
                          isWorking: !left.isEmpty || isDownloading,
                          canDownload: left.isEmpty && !isDownloading && !toDownload.isEmpty)
        if let next = left.first {
            read(next, in: period, left: Array(left.dropFirst()), generation: gen)
        } else if !toAsk.isEmpty, !isDownloading, !gaveUp, source.downloadsAlone() {
            download(toAsk)
        }
    }

    /// One activity per turn of the worker: a FIT file takes a while, and others wait for the queue.
    private func read(_ activity: GCActivity, in period: StrengthPeriod, left: [GCActivity], generation gen: Int) {
        let source = self.source
        source.worker.async { [weak self] in
            var period = period
            if let messages = source.onPhone(activity) {
                if let db = source.db() { StrengthPeriod.save(messages, for: activity, db: db) }
                period.add(messages, for: activity)
            }
            let updated = period
            let model = MuscleStatsStore.model(updated)
            Task { @MainActor [weak self] in self?.publish(updated, model, left: left, generation: gen) }
        }
    }

    // MARK: Download

    /// The user asked for the sessions that are left, also those that failed before.
    func downloadUnread() {
        guard !isDownloading, let request else { return }
        let source = self.source
        source.worker.async { [weak self] in
            let unread = StrengthPeriod(activities: StrengthPeriod.activities(request), db: source.db()).unread
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.download(unread.filter { source.isDownloadable($0) })
            }
        }
    }

    private func download(_ activities: [GCActivity]) {
        guard !isDownloading, !activities.isEmpty else { return }
        isDownloading = true
        reading.isWorking = true
        reading.canDownload = false
        Task { [weak self, source] in
            var rest = activities[...]
            while !rest.isEmpty {
                let batch = Array(rest.prefix(MuscleStatsStore.batch))
                rest = rest.dropFirst(MuscleStatsStore.batch)
                await source.download(batch)
                guard let self else { return }
                self.asked.formUnion(batch.map(\.activityId))
                // Not by the sets in memory: a file that has none leaves those as they were
                self.gaveUp = await withCheckedContinuation { done in
                    source.worker.async { done.resume(returning: batch.allSatisfy { source.onPhone($0) == nil }) }
                }
                if self.gaveUp { rest = [] }
                // Only what is still on screen: the user may have left, or chosen another period
                let request = self.request
                let wanted: Set<String> = await withCheckedContinuation { done in
                    source.worker.async {
                        done.resume(returning: Set(request.map { StrengthPeriod.activities($0).map(\.activityId) } ?? []))
                    }
                }
                rest = rest.filter { wanted.contains($0.activityId) }[...]
                if !rest.isEmpty { self.rebuild(self.request) }
            }
            guard let self else { return }
            self.isDownloading = false
            self.rebuild(self.request)
        }
    }
}

extension MuscleStatsStore {

    /// The activities and the services of the app.
    static func current(organizer: GCActivitiesOrganizer) -> MuscleStatsStore {
        var source = Source(worker: GCAppGlobal.worker(), db: { [weak organizer] in organizer?.db })
        source.isDownloadable = { activity in
            let profile = GCAppGlobal.profile()
            return activity.downloadMethod == .methodConnectStats
                && (profile.serviceSuccess(gcService.connectStats) || profile.configGetBool(CONFIG_CONNECTSTATS_ENABLE, defaultValue: false))
        }
        // The setting for the missing details of activities
        source.downloadsAlone = {
            GCAppGlobal.profile().configGetBool(CONFIG_WIFI_DOWNLOAD_DETAILS, defaultValue: false) && RZSystemInfo.wifiAvailable()
        }
        source.download = { [weak organizer] activities in
            let web = GCAppGlobal.web()
            let loaded = Set(activities.filter { $0.trackpointsReadyNoLoad() }.map(\.activityId))
            for activity in activities { web.connectStatsDownloadActivityTrackpoints(activity) }
            // The requests start on the next turn of the main thread, one after the other
            repeat {
                try? await Task.sleep(for: .seconds(1))
            } while web.isProcessing() && !Task.isCancelled
            // Their track is saved: a year of them doesn't have to stay in memory. Not the activity on
            // screen, nor one that was loaded before. The sets are read again from the track db
            let current = organizer?.currentActivity()
            let unneeded = activities.filter { $0 !== current && !loaded.contains($0.activityId) }
            // On the worker, after what the requests left there (parsing, saving, best efforts), which reads the tracks
            await withCheckedContinuation { done in
                GCAppGlobal.worker().async {
                    unneeded.forEach { $0.purgeCache() }
                    done.resume()
                }
            }
        }
        return MuscleStatsStore(source: source)
    }
}
