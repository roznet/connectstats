//  MIT License
//
//  Created on 03/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import Observation
import RZUtils

/// State of the track graph screen, and of the lap and swim lap screens, which are the
/// same screen with a lap (`designs/ui-modernization.md` §5.2).
///
/// The chart needs the trackpoints and can need calculated tracks (best rolling), so it is
/// read and built on `GCAppGlobal.worker()`, like the detail's map and chart, and published
/// on main if it is still the last build queued (`generation`).
@MainActor
@Observable
final class TrackGraphStore {

    private(set) var config: TrackGraphConfig
    private(set) var model: TrackGraphModel?
    private(set) var lap: LapDetailModel?
    private(set) var set: StrengthSetDetailModel?
    /// A build is running; the last model stays on screen meanwhile.
    private(set) var isBuilding = false
    /// The last build found nothing to draw (no track for the field).
    private(set) var isEmpty = false
    /// Empty because the server had no track file when last asked (#176).
    private(set) var isTrackUnavailable = false

    @ObservationIgnored let activity: GCActivity
    @ObservationIgnored private let compare: GCActivity?
    @ObservationIgnored private var observer: ModelObserver?
    @ObservationIgnored private var changesTask: Task<Void, Never>?
    @ObservationIgnored private(set) var generation = 0

    init(activity: GCActivity, compare: GCActivity?, config: TrackGraphConfig = TrackGraphConfig()) {
        self.activity = activity
        self.compare = compare
        self.config = config
    }

    deinit {
        changesTask?.cancel()
    }

    /// Observe the organizer (trackpoints arriving, settings) and build. Idempotent.
    func start(organizer: GCActivitiesOrganizer? = GCAppGlobal.organizer()) {
        if observer == nil, let organizer {
            let observer = ModelObserver(organizer: organizer, web: nil)
            self.observer = observer
            let changes = observer.changes
            changesTask = Task { [weak self] in
                for await change in changes {
                    guard let self else { return }
                    switch change {
                    case .activityUpdated(let id) where id == self.activity.activityId:
                        self.rebuild()
                    case .settingsChanged:
                        self.rebuild()
                    default:
                        break
                    }
                }
            }
        }
        if model == nil {
            rebuild()
        }
    }

    func update(_ change: (inout TrackGraphConfig) -> Void) {
        var next = config
        change(&next)
        guard next != config else { return }
        config = next
        rebuild()
    }

    /// The previous and next lap, or set on a set screen.
    var canGoToPreviousLap: Bool { (config.setIndex ?? config.lapIndex ?? 0) > 0 }
    var canGoToNextLap: Bool {
        if let index = config.setIndex {
            return index + 1 < (set?.count ?? 0)
        }
        guard let index = config.lapIndex else { return false }
        return index + 1 < Int(activity.lapCount())
    }

    func previousLap() {
        guard canGoToPreviousLap else { return }
        if let index = config.setIndex {
            update { $0.setIndex = index - 1 }
        }
        guard let index = config.lapIndex else { return }
        update { $0.lapIndex = index - 1 }
    }

    func nextLap() {
        guard canGoToNextLap else { return }
        if let index = config.setIndex {
            update { $0.setIndex = index + 1 }
        }
        guard let index = config.lapIndex else { return }
        update { $0.lapIndex = index + 1 }
    }

    // MARK: - Build

    private func rebuild() {
        generation += 1
        let gen = generation
        let activity = self.activity
        let compare = self.compare
        let config = self.config
        let locale = Locale.autoupdatingCurrent
        let system = GCUnit.getGlobalSystem()
        isBuilding = true
        GCAppGlobal.worker().async { [weak self] in
            // As the legacy lap screen: for a compound lap (laps sharing points, e.g. best
            // rolling), assign the shared trackpoints to this lap, so its band and summary
            // use them. It changes the activity's trackpoints and is never undone, also as
            // legacy. Needs the trackpoints, so load them first.
            if let lapIndex = config.lapIndex, activity.trackpointsReadyOrLoad() {
                activity.focus(onLapIndex: UInt(lapIndex))
            }
            let data = TrackGraphSource.data(activity: activity, config: config, compare: compare)
            let model = data.map { TrackGraphBuilder(locale: locale).model($0, config: config) }
            let lap = config.lapIndex.flatMap { LapDetailInput(activity: activity, lapIndex: $0) }
                .map { LapDetailBuilder(system: system, locale: locale).model(for: $0) }
            let set = config.setIndex.flatMap { index in
                StrengthSession(activity: activity).flatMap {
                    StrengthBuilder(system: system, locale: locale).detail(for: $0, index: index)
                }
            }
            let unavailable = data == nil && !activity.trackpointsReadyNoLoad() && activity.trackDownloadOnHold()
            Task { @MainActor [weak self] in
                self?.publish(model: model, lap: lap, set: set, trackUnavailable: unavailable, generation: gen)
            }
        }
    }

    /// Not private for tests, which replay a build that finishes late.
    func publish(model: TrackGraphModel?, lap: LapDetailModel?, set: StrengthSetDetailModel? = nil,
                 trackUnavailable: Bool = false, generation gen: Int) {
        guard gen == generation else { return }
        isBuilding = false
        self.model = model
        self.lap = lap
        self.set = set
        isEmpty = model?.spec == nil
        isTrackUnavailable = trackUnavailable
    }
}
