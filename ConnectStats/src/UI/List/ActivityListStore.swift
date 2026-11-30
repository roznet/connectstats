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
import Observation
import RZUtils

/// State of the modern activity list: ordered ids plus a row model per id.
///
/// Observes the model through `ModelObserver`; on a change it rebuilds the rows off the
/// main thread and publishes them on main. A change to one existing activity rebuilds only
/// that row. See `designs/ui-modernization.md` §4.2.
@MainActor
@Observable
final class ActivityListStore {

    /// What the last update changed, so a UIKit host can do the minimum.
    enum Update: Equatable {
        /// The list itself (order, membership) may have changed.
        case list
        /// Same list; only these rows changed.
        case rows(Set<String>)
    }

    /// Unit system, locale, calendar and clock for a build. Read on main when a build starts.
    struct BuildEnvironment {
        var system: gcUnitSystem
        var locale: Locale
        var calendar: Calendar
        var now: Date

        static func current() -> BuildEnvironment {
            BuildEnvironment(system: GCUnit.getGlobalSystem(),
                        locale: .autoupdatingCurrent,
                        calendar: GCAppGlobal.calculationCalendar(),
                        now: Date())
        }

        func builder() -> ActivityRowBuilder {
            ActivityRowBuilder(system: system, locale: locale, calendar: calendar, now: now)
        }
    }

    private(set) var ids: [String] = []
    private(set) var rows: [String: ActivityRowModel] = [:]
    /// False until the first build has been published.
    private(set) var isLoaded = false

    @ObservationIgnored var onUpdate: ((Update) -> Void)?

    private let organizer: GCActivitiesOrganizer
    private let environment: () -> BuildEnvironment
    @ObservationIgnored private var observer: ModelObserver?
    @ObservationIgnored private var changesTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var builtForDay: Date?

    init(organizer: GCActivitiesOrganizer, environment: @escaping () -> BuildEnvironment = BuildEnvironment.current) {
        self.organizer = organizer
        self.environment = environment
    }

    deinit {
        changesTask?.cancel()
    }

    /// Start observing and do the first build. Idempotent.
    func start() {
        guard observer == nil else {
            return
        }
        let observer = ModelObserver(organizer: organizer)
        self.observer = observer
        let changes = observer.changes
        changesTask = Task { [weak self] in
            for await change in changes {
                guard let self = self else { return }
                self.handle(change)
            }
        }
        reload()
    }

    /// Stop observing. The observer detaches from the organizer when released.
    func stop() {
        changesTask?.cancel()
        changesTask = nil
        observer = nil
    }

    /// "Today" and "Yesterday" go stale after midnight: rebuild when the day changed.
    func refreshIfDayChanged() {
        let env = environment()
        if let built = builtForDay, env.calendar.isDate(built, inSameDayAs: env.now) {
            return
        }
        reload()
    }

    func handle(_ change: ModelChange) {
        switch change {
        case .activitiesChanged, .settingsChanged:
            reload()
        case .activityUpdated(let id):
            updateRow(id)
        case .webStatus, .derivedChanged:
            // Refresh status and derived data are not shown by the skeleton list.
            break
        }
    }

    // MARK: - Builds

    /// Rebuild every row off the main thread. Only the latest build is published.
    func reload() {
        generation += 1
        let generation = self.generation
        // Take the array on main: the organizer swaps it on its worker thread.
        let activities = organizer.activities
        let env = environment()
        Task.detached(priority: .userInitiated) { [weak self] in
            let built = ActivityListStore.build(activities, environment: env)
            await self?.publish(built, generation: generation, builtAt: env.now)
        }
    }

    /// The result of a full build, indexed off main so publishing is only an assignment.
    struct Built {
        var ids: [String]
        var rows: [String: ActivityRowModel]
    }

    /// Pure: what a reload computes off the main thread. Exposed for the performance test.
    nonisolated static func build(_ activities: [GCActivity], environment: BuildEnvironment) -> Built {
        let models = environment.builder().rows(for: ActivityRowInput.inputs(for: activities))
        var built = Built(ids: [], rows: [:])
        built.ids.reserveCapacity(models.count)
        built.rows.reserveCapacity(models.count)
        // An id appearing twice would break the diffable data source: keep the first.
        for row in models where built.rows[row.id] == nil {
            built.rows[row.id] = row
            built.ids.append(row.id)
        }
        return built
    }

    private func publish(_ built: Built, generation: Int, builtAt: Date) {
        guard generation == self.generation else {
            return
        }
        self.ids = built.ids
        self.rows = built.rows
        self.builtForDay = builtAt
        self.isLoaded = true
        onUpdate?(.list)
    }

    /// One activity changed: rebuild its row on main (one row is cheap). An id the list
    /// does not know yet is a new activity, so the whole list is rebuilt.
    private func updateRow(_ id: String) {
        guard rows[id] != nil, let activity = organizer.activity(forId: id) else {
            reload()
            return
        }
        var fields = ActivityRowInput.FieldLookup()
        let input = ActivityRowInput(activity: activity, fields: &fields)
        let row = environment().builder().row(for: input)
        guard row != rows[id] else {
            return
        }
        rows[id] = row
        onUpdate?(.rows([id]))
    }
}
