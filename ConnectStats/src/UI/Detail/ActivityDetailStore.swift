//  MIT License
//
//  Created on 01/12/2026 for ConnectStats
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
import Observation
import RZUtils

/// State of the modern detail screen: the organizer's current activity, its summary
/// model, and the track-based map and chart models. With an `activityId`, always that
/// activity (the preview of the list).
///
/// - The summary (`model`) is read and built on main: it is small and the legacy detail
///   does the same. The map and chart need the trackpoints, which can mean a database
///   read or a download, so they are read and built on `GCAppGlobal.worker()`, as the
///   legacy detail does, and published on main if still current (`generation`).
/// - Observes the organizer through `ModelObserver`: a change of the current activity
///   switches to it, an update of the shown or compare activity (trackpoints arrived,
///   renamed, ...) rebuilds, settings (units) rebuild.
@MainActor
@Observable
final class ActivityDetailStore {

    private(set) var model: ActivityDetailModel?
    private(set) var map: ActivityMapModel?
    private(set) var chart: TrackChartModel?
    /// The library photos of the shown activity, `nil` unless the user turned them on.
    private(set) var photos: ActivityPhotosModel?
    private(set) var isRefreshing = false
    /// The field the chart shows, chosen by the user; `nil` = default.
    private(set) var chartFieldKey: String?

    @ObservationIgnored private let organizer: GCActivitiesOrganizer
    /// The one activity to show, `nil` to follow the organizer's current activity.
    @ObservationIgnored private let activityId: String?
    @ObservationIgnored private let web: GCWebConnect?
    /// Asked for the weather of an opened activity that has none.
    @ObservationIgnored private let weatherFallback: WeatherFallback?
    /// The photo library, `nil` in the UI test fixture unless the test asks for drawn photos.
    @ObservationIgnored let photoSource: ActivityPhotoSource?
    /// Number of the last photo lookup queued: only that one is published.
    @ObservationIgnored private var photoGeneration = 0
    @ObservationIgnored private var observer: ModelObserver?
    @ObservationIgnored private var changesTask: Task<Void, Never>?
    /// Number of the last track build queued: only that one is published.
    @ObservationIgnored private(set) var generation = 0
    /// Compare activity of the last track build queued.
    @ObservationIgnored private var queuedCompareId: String?
    @ObservationIgnored private(set) var activity: GCActivity?
    @ObservationIgnored private var autoLapChoices: GCActivityAutoLapChoices?
    @ObservationIgnored private var refreshWaitsForWeb = false
    @ObservationIgnored private var refreshToken = 0
    @ObservationIgnored private var refreshWaiters: [CheckedContinuation<Void, Never>] = []

    init(organizer: GCActivitiesOrganizer, web: GCWebConnect? = nil, weatherFallback: WeatherFallback? = nil,
         photoSource: ActivityPhotoSource? = nil, activityId: String? = nil) {
        self.activityId = activityId
        self.photoSource = photoSource
        self.weatherFallback = weatherFallback
        self.organizer = organizer
        self.web = web
    }

    deinit {
        changesTask?.cancel()
        // Never leave a pull to refresh suspended.
        refreshWaiters.forEach { $0.resume() }
    }

    /// Start observing and show the current activity. Idempotent.
    func start() {
        guard observer == nil else {
            showCurrentActivity()
            return
        }
        let observer = ModelObserver(organizer: organizer, web: web)
        self.observer = observer
        let changes = observer.changes
        changesTask = Task { [weak self] in
            for await change in changes {
                guard let self = self else { return }
                self.handle(change)
            }
        }
        showCurrentActivity()
    }

    func handle(_ change: ModelChange) {
        switch change {
        case .activitiesChanged:
            showCurrentActivity(forceTrack: true)
        case .activityUpdated(let id):
            if id == activity?.activityId || id == compareActivity()?.activityId {
                rebuild()
            } else if shownActivity()?.activityId != activity?.activityId {
                showCurrentActivity()
            }
        case .settingsChanged:
            rebuild()
        case .webStatus(let status):
            if isRefreshing && status == NOTIFY_END {
                // Ends at the next track publish, once the downloaded track is shown.
                refreshWaitsForWeb = false
                rebuild()
            }
        case .webError:
            if isRefreshing {
                endRefresh()
                rebuild()
            }
        case .derivedChanged, .healthChanged:
            break
        }
    }

    /// `GCAppGlobal.focusOnActivityId` and friends: the organizer's current activity
    /// changed, or the screen appears. Coming back to the same activity (from the map, a
    /// graph, a lap) keeps the map and chart already shown, unless `forceTrack`.
    func showCurrentActivity(forceTrack: Bool = false) {
        let current = shownActivity()
        if current?.activityId != activity?.activityId {
            activity = current
            if isRefreshing {
                endRefresh()
            }
            autoLapChoices = nil
            chartFieldKey = nil
            map = nil
            chart = nil
            photos = nil
        }
        let trackShown = chart != nil && queuedCompareId == compareActivity()?.activityId
        rebuild(withTrack: forceTrack || !trackShown)
        if !forceTrack && trackShown {
            // Back on the screen: photos may have been taken, deleted or selected since. Else
            // the track publish looks them up.
            loadPhotos()
        }
        if let activity {
            weatherFallback?.activityOpened(activity)
        }
    }

    private func shownActivity() -> GCActivity? {
        if let activityId {
            return organizer.activity(forId: activityId)
        }
        return organizer.currentActivity()
    }

    func compareActivity() -> GCActivity? {
        guard let activity = activity else { return nil }
        return organizer.validCompareActivity(for: activity)
    }

    // MARK: - Actions

    /// Pull to refresh: reload the trackpoints (`forceReloadTrackPoints`), as the legacy
    /// detail. Returns when the reload is shown, so the spinner stays until then: at the
    /// end of the download when one runs (web status end or error), else at the next
    /// track publish (the local reload happens on the worker).
    func refresh() async {
        guard let activity = activity else { return }
        isRefreshing = true
        activity.forceReloadTrackPoints()
        refreshWaitsForWeb = web?.isProcessing() == true
        rebuild()
        // The reload cleared the weather.
        weatherFallback?.activityOpened(activity)
        guard isRefreshing else { return }
        // Safety net: a download whose end is never notified must not hold the spinner.
        refreshToken += 1
        let token = refreshToken
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(ActivityDetailStore.refreshTimeout))
            if let self, self.isRefreshing, self.refreshToken == token {
                self.endRefresh()
            }
        }
        await withCheckedContinuation { refreshWaiters.append($0) }
    }

    static let refreshTimeout: Double = 60

    private func endRefresh() {
        isRefreshing = false
        refreshWaitsForWeb = false
        let waiters = refreshWaiters
        refreshWaiters = []
        waiters.forEach { $0.resume() }
    }

    func selectChartField(_ key: String) {
        guard key != chartFieldKey else { return }
        chartFieldKey = key
        // Summary too: this supersedes a build that would have rebuilt it on becoming ready.
        rebuild()
    }

    /// Change the auto-lap choice (recorded, accumulated, zones, best rolling, ...).
    /// Recomputes the activity's laps on main, as the legacy entry list does.
    func selectLapChoice(_ index: Int) {
        guard let choices = autoLapChoices, index >= 0, index < Int(choices.count) else { return }
        choices.changeSelected(to: UInt(index))
        rebuild()
    }

    // MARK: - Build

    /// - Parameter withTrack: also rebuild the map and chart (off main).
    private func rebuild(withTrack: Bool = true) {
        guard let activity = activity else {
            generation += 1
            model = nil
            map = nil
            chart = nil
            photos = nil
            if isRefreshing {
                endRefresh()
            }
            return
        }
        if activity.trackpointsReadyNoLoad() {
            if autoLapChoices == nil {
                autoLapChoices = GCActivityAutoLapChoices(activity: activity)
            }
        }
        let input = ActivityDetailInput(activity: activity, autoLapChoices: autoLapChoices)
        model = ActivityDetailStore.builder().model(for: input)
        if withTrack {
            rebuildTrack()
        }
    }

    /// Map and chart, on the worker. Loads the trackpoints if needed; when they come
    /// from a download the organizer notifies the id later and this runs again.
    private func rebuildTrack() {
        guard let activity = activity else { return }
        generation += 1
        let gen = generation
        let fieldKey = chartFieldKey
        let compare = compareActivity()
        queuedCompareId = compare?.activityId
        let system = GCUnit.getGlobalSystem()
        let locale = Locale.autoupdatingCurrent
        // As of the summary on screen, so also right when an earlier build, superseded by this
        // one, was the one that loaded them.
        let wasReady = activity.trackpointsReadyNoLoad()
        let hadSets = activity.strengthSetRows != nil
        GCAppGlobal.worker().async { [weak self] in
            _ = activity.trackpointsReadyOrLoad()
            // An activity saved before the app read sets
            activity.readStrengthSetsFromCachedFile()
            let readSets = !hadSets && activity.strengthSetRows != nil
            let gradient = fieldKey.flatMap { key in
                ActivityMapModel.gradientFields(for: activity).first(where: { $0.key == key })
            } ?? TrackChartBuilder.defaultField(in: ActivityMapModel.gradientFields(for: activity),
                                                activityType: activity.activityType)
            let map = activity.validCoordinate()
                ? ActivityMapModel.make(activity: activity, field: gradient, compare: compare, system: system, locale: locale)
                : nil
            let chart = TrackChartBuilder.make(activity: activity, fieldKey: fieldKey, compare: compare)
            let nowReady = activity.trackpointsReadyNoLoad()
            Task { @MainActor [weak self] in
                self?.publishTrack(map: map, chart: chart, generation: gen, activity: activity,
                                   becameReady: (!wasReady && nowReady) || readSets)
            }
        }
    }

    /// Not private for tests, which replay a build that finishes late.
    func publishTrack(map: ActivityMapModel?, chart: TrackChartModel?, generation gen: Int,
                              activity built: GCActivity, becameReady: Bool) {
        guard generation == gen, activity === built else { return }
        self.map = map
        self.chart = chart
        if isRefreshing && !refreshWaitsForWeb {
            endRefresh()
        }
        if becameReady {
            // Laps, sets and graphable groups need the track: rebuild the summary once.
            rebuild(withTrack: false)
        }
        loadPhotos()
    }

    // MARK: - Photos

    /// Looks up the photos of the activity on the worker, once the track is there or known to be
    /// missing. Nothing is read unless the user turned photos on, and nothing is stored.
    func loadPhotos() {
        photoGeneration += 1
        let gen = photoGeneration
        guard let activity = activity, let source = photoSource, let access = source.readableAccess,
              activity.activityType != GC_TYPE_DAY else {
            photos = nil
            return
        }
        let activityId = activity.activityId
        let formatter = MetricFormatter.current()
        let unit = activity.distanceDisplayUnit.forGlobalSystem()
        let calendar = GCAppGlobal.calculationCalendar()
        GCAppGlobal.worker().async { [weak self] in
            let input = PhotoMatchInput.make(activity: activity)
            let found = source.photos(in: ActivityPhotoMatcher.window(input))
            let built = ActivityPhotosBuilder(formatter: formatter, distanceUnit: unit, calendar: calendar)
                .model(activityId: activityId, candidates: found, input: input, isLimited: access == .limited)
            Task { @MainActor [weak self] in
                guard let self, self.photoGeneration == gen else { return }
                let shown = built.isEmpty ? nil : built
                if self.photos != shown {
                    self.photos = shown
                }
            }
        }
    }

    static func builder() -> ActivityDetailBuilder {
        ActivityDetailBuilder(system: GCUnit.getGlobalSystem(),
                              locale: .autoupdatingCurrent,
                              calendar: GCAppGlobal.calculationCalendar())
    }
}
