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
import RZUtilsSwift

/// State of the modern activity list: the search and quick filter, the ordered ids of the
/// activities they match, a row model per id, the header (sport chips, "this week" card),
/// the compare marker and the refresh state.
///
/// Observes the model through `ModelObserver`; on a change it filters and rebuilds the
/// rows off the main thread and publishes them on main. A change to one existing activity
/// rebuilds only that row. See `designs/ui-modernization.md` §4.2 and §5.1.
///
/// **The organizer's filter follows this store.** Stats ("use filter") and the calendar
/// read `organizer.filteredActivities`, so every published build pushes the same filter
/// into the organizer, by activity id. The legacy list does not touch the filter while
/// the modern list is on (`GCActivityListViewController.modernListActive`).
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

    /// Things the screen presents once (alerts, the refresh control).
    enum Event: Equatable {
        case refreshStarted
        /// The web status text, shown under the spinner.
        case refreshStatus(String?)
        case refreshEnded
        case serviceError(ServiceErrorReport)
        /// The service says the current activity no longer exists: offer to delete it.
        case deletedRemotely(activityId: String)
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

    /// What a build needs besides the activities and the environment.
    struct Request {
        var filter = ListFilter()
        /// `filter.parsedSearch()`, parsed on main.
        var search: ListSearch?
        /// Chips and "this week" card. Off only in tests that time the rows alone.
        var withHeader = true
        /// `organizer.loadCompleted()`. Before that, elevation and the ignored flag are
        /// missing for some activities, so the card shows no totals.
        var detailsLoaded = true
        /// The nights that may have a row between the activities.
        var nights: [GarminHealthDay] = []
    }

    /// The activities, and nothing else: filters, stats, compare and the empty state go by these.
    private(set) var ids: [String] = []
    /// What the list shows: `ids`, with the night rows between them while nothing narrows the list.
    private(set) var items: [String] = []
    private(set) var rows: [String: ActivityRowModel] = [:]
    /// False until the first build has been published.
    private(set) var isLoaded = false
    private(set) var header = ListHeaderModel(chips: [], selectedChip: nil, summary: nil)
    /// The applied search text, trimmed. Empty means no search.
    private(set) var query = ""
    /// The organizer's compare activity, if it is set and still exists.
    private(set) var compareId: String?
    /// The history has day summaries and activities, so the quick filter means something.
    private(set) var isQuickFilterApplicable = false
    /// `CONFIG_QUICK_FILTER`, shared with the legacy list.
    private(set) var isQuickFilterOn = false
    private(set) var isRefreshing = false

    /// The list is narrowed by a search or the quick filter: empty then means "no match".
    var isFiltered: Bool { !query.isEmpty || (isQuickFilterOn && isQuickFilterApplicable) }

    @ObservationIgnored var onUpdate: ((Update) -> Void)?
    @ObservationIgnored var onEvent: ((Event) -> Void)?

    private let organizer: GCActivitiesOrganizer
    private let web: GCWebConnect?
    private let environment: () -> BuildEnvironment
    private let nights: () -> [GarminHealthDay]
    @ObservationIgnored private var nightDays: [String: GarminHealthDay] = [:]
    @ObservationIgnored private var nightBuilder: NightRowBuilder?
    @ObservationIgnored private var observer: ModelObserver?
    @ObservationIgnored private var changesTask: Task<Void, Never>?
    @ObservationIgnored private var queryTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var builtForDay: Date?
    @ObservationIgnored private var chipKeys: [String] = []
    /// Every activity id at the last build, matched or not.
    @ObservationIgnored private var knownIds: Set<String> = []

    /// - Parameters:
    ///   - web: `GCAppGlobal.web()` for refresh status and errors; `nil` in tests.
    ///   - nights: the health days to place between the activities. None by default.
    init(organizer: GCActivitiesOrganizer,
         web: GCWebConnect? = nil,
         environment: @escaping () -> BuildEnvironment = BuildEnvironment.current,
         nights: @escaping () -> [GarminHealthDay] = { [] }) {
        self.organizer = organizer
        self.web = web
        self.environment = environment
        self.nights = nights
    }

    /// The row of a night in `items`, built when its cell shows.
    func nightRow(_ id: String) -> NightRowModel? {
        nightDays[id].flatMap { nightBuilder?.row(for: $0) }
    }

    deinit {
        changesTask?.cancel()
        queryTask?.cancel()
    }

    /// Start observing and do the first build. Idempotent. Picks up a search the legacy
    /// list left in the organizer, so stats and the list keep agreeing after a switch.
    func start() {
        guard observer == nil else {
            return
        }
        query = ListQuery.normalized(organizer.lastSearchString)
        let observer = ModelObserver(organizer: organizer, web: web)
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

    /// "Today" and "this week" go stale after midnight: rebuild when the day changed.
    func refreshIfDayChanged() {
        let env = environment()
        if let built = builtForDay, env.calendar.isDate(built, inSameDayAs: env.now) {
            return
        }
        reload()
    }

    func handle(_ change: ModelChange) {
        switch change {
        case .activitiesChanged, .settingsChanged, .healthChanged:
            reload()
        case .activityUpdated(let id):
            updateRow(id)
        case .webStatus(let status):
            handleWebStatus(status)
        case .webError:
            handleWebError()
        case .derivedChanged:
            break
        }
    }

    // MARK: - Search, chips and quick filter

    /// Apply a search. From the search bar, `debounce` waits for a pause in typing.
    func setQuery(_ text: String?, debounce: Bool = false) {
        let normalized = ListQuery.normalized(text)
        guard normalized != query else {
            return
        }
        query = normalized
        queryTask?.cancel()
        queryTask = nil
        if debounce {
            queryTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                self?.reload()
                self?.publishSearchEvent()
            }
        } else {
            reload()
            publishSearchEvent()
        }
    }

    /// A chip was tapped: compose it with the search. Returns the new search text, for
    /// the search bar.
    @discardableResult
    func toggleChip(_ chip: SportChip) -> String {
        setQuery(ListQuery.toggling(chip.typeKey, in: query, chipKeys: chipKeys))
        return query
    }

    func toggleQuickFilter() {
        _ = GCAppGlobal.configToggleBool(CONFIG_QUICK_FILTER)
        GCAppGlobal.saveSettings()
        reload()
    }

    private func publishSearchEvent() {
        if !query.isEmpty {
            GCAppGlobal.publishEvent(EVENT_LIST_SEARCH)
        }
    }

    private func currentFilter() -> ListFilter {
        isQuickFilterApplicable = organizer.isQuickFilterApplicable()
        isQuickFilterOn = GCAppGlobal.configGetBool(CONFIG_QUICK_FILTER, defaultValue: false)
        return ListFilter(query: query, quickFilter: isQuickFilterApplicable && isQuickFilterOn)
    }

    /// Push the published filter into the organizer, by id, so stats ("use filter") and
    /// the calendar see the same activities as the list.
    private func applyToOrganizer(_ filter: ListFilter, matched: Set<String>?) {
        guard let matched = matched, !filter.isEmpty else {
            if organizer.hasFilter() {
                organizer.clearFilter()
            }
            return
        }
        if filter.query.isEmpty {
            // Exactly the legacy quick filter.
            organizer.filterForQuickFilter()
        } else {
            organizer.filter(matching: { activity in matched.contains(activity.activityId) })
            // Stats show it as the title of a filtered view.
            organizer.lastSearchString = filter.query
        }
        // Consumed by the stats drill-down consistency log in filterForSearchString,
        // which this path bypasses: clear it so it cannot fire on a later search.
        GCAppGlobal.debugStateClear()
    }

    // MARK: - Row actions

    func isIgnored(_ id: String) -> Bool {
        rows[id]?.isSkipped ?? false
    }

    /// Mark or clear the compare activity (the legacy cell's right button).
    func toggleCompare(_ id: String) {
        let activities = organizer.activities
        guard let index = activities.firstIndex(where: { $0.activityId == id }) else {
            return
        }
        if organizer.hasCompareActivity && organizer.selectedCompareActivityIndex == UInt(index) {
            organizer.hasCompareActivity = false
        } else {
            organizer.selectedCompareActivityIndex = UInt(index)
            organizer.hasCompareActivity = true
        }
        let old = compareId
        compareId = readCompareId()
        onUpdate?(.rows(Set([old, compareId, id].compactMap { $0 })))
    }

    /// Ignore or use the activity in stats (`skipAlways`, the legacy cell's left button).
    func toggleIgnore(_ id: String) {
        guard let activity = organizer.activity(forId: id) else {
            return
        }
        activity.skipAlways = !activity.skipAlways
        if let db = activity.db {
            activity.save(toDb: db)
        }
        // Full rebuild, not one row: the "this week" card excludes ignored activities, and
        // the quick filter hides them (as the legacy one does).
        reload()
    }

    /// The organizer's compare activity: it also drops the marker when it is the current
    /// activity, so the card's "Compare" tag matches what the detail screen compares with.
    private func readCompareId() -> String? {
        organizer.compareActivity()?.activityId
    }

    // MARK: - Refresh

    /// Pull to refresh: download recent activities from the enabled services.
    func refresh() {
        beginRefreshing()
        GCAppGlobal.worker().async {
            GCAppGlobal.searchRecentActivities()
        }
    }

    /// Match the spinner to the web connection, e.g. when the screen appears during the
    /// startup refresh.
    func syncRefreshState() {
        if web?.isProcessing() == true {
            beginRefreshing()
        } else {
            endRefreshing()
        }
    }

    func beginRefreshing() {
        guard !isRefreshing else {
            return
        }
        isRefreshing = true
        onEvent?(.refreshStarted)
    }

    private func endRefreshing() {
        guard isRefreshing else {
            return
        }
        isRefreshing = false
        onEvent?(.refreshEnded)
    }

    private func handleWebStatus(_ status: String?) {
        guard let web = web else {
            return
        }
        if status == NOTIFY_END {
            endRefreshing()
            return
        }
        // Only the title follows the web: the spinner starts on a refresh (pull, login,
        // beginRefreshing) or when the screen appears during one, as in the legacy list,
        // not for every track download.
        guard isRefreshing else {
            return
        }
        onEvent?(.refreshStatus(web.currentDescription()))
    }

    private func handleWebError() {
        guard let web = web else {
            return
        }
        endRefreshing()
        if web.status == .resourceNotFound {
            if let id = organizer.currentActivity()?.activityId {
                onEvent?(.deletedRemotely(activityId: id))
            }
        } else if let report = ServiceErrorReport.current(web: web) {
            onEvent?(.serviceError(report))
        }
    }

    /// The user confirmed deleting an activity the service no longer has.
    func deleteActivity(_ id: String) {
        organizer.deleteActivityId(id)
    }

    // MARK: - Builds

    /// Filter and rebuild every row off the main thread. Only the latest build is published.
    func reload() {
        generation += 1
        let generation = self.generation
        // Take the array on main: the organizer swaps it on its worker thread.
        let activities = organizer.activities
        let env = environment()
        let filter = currentFilter()
        let request = Request(filter: filter, search: filter.parsedSearch(),
                              detailsLoaded: organizer.loadCompleted(), nights: nights())
        Task.detached(priority: .userInitiated) { [weak self] in
            let built = ActivityListStore.build(activities, environment: env, request: request)
            await self?.publish(built, generation: generation, environment: env)
        }
    }

    /// The result of a full build, indexed off main so publishing is only assignments.
    struct Built {
        var ids: [String] = []
        /// `ids` with the night rows
        var items: [String] = []
        var nights: [String: GarminHealthDay] = [:]
        var rows: [String: ActivityRowModel] = [:]
        /// The ids that pass the filter, `nil` when there is no filter.
        var matched: Set<String>?
        var allIds: Set<String> = []
        var filter = ListFilter()
        var header = ListHeaderModel(chips: [], selectedChip: nil, summary: nil)
        var chipKeys: [String] = []
    }

    /// Pure: what a reload computes off the main thread. Exposed for the tests.
    nonisolated static func build(_ activities: [GCActivity],
                                  environment: BuildEnvironment,
                                  request: Request = Request()) -> Built {
        var built = Built()
        built.filter = request.filter

        let keys = request.withHeader || request.search != nil
            ? ListQuery.chipKeys(forTypeKeys: activities.map { $0.activityType }) : []
        let selected = ListQuery.selectedChip(in: request.filter.query, chipKeys: keys)

        var shown = activities
        if !request.filter.isEmpty {
            let quick = request.filter.quickFilter
            let matches = request.search?.predicate(selectedChip: selected)
            shown = activities.filter { activity in
                (!quick || ListFilter.passesQuickFilter(activity)) && (matches?(activity) ?? true)
            }
        }

        let models = environment.builder().rows(for: ActivityRowInput.inputs(for: shown))
        built.ids.reserveCapacity(models.count)
        built.rows.reserveCapacity(models.count)
        // An id appearing twice would break the diffable data source: keep the first.
        for row in models where built.rows[row.id] == nil {
            built.rows[row.id] = row
            built.ids.append(row.id)
        }
        built.items = built.ids
        // A search, a chip or the quick filter asks for some activities: nights would only be in the way.
        if request.filter.isEmpty, !request.nights.isEmpty {
            var places: [(id: String, moment: Date)] = []
            for day in request.nights {
                if let moment = NightPlacement.moment(of: day, now: environment.now, calendar: environment.calendar) {
                    let id = NightPlacement.id(day)
                    places.append((id: id, moment: moment))
                    built.nights[id] = day
                }
            }
            var seen = Set<String>()
            let dated = shown.compactMap { activity -> (id: String, date: Date)? in
                seen.insert(activity.activityId).inserted ? (id: activity.activityId, date: activity.date) : nil
            }
            built.items = NightPlacement.items(activities: dated, nights: places)
        }
        built.matched = request.filter.isEmpty ? nil : Set(built.ids)
        built.allIds = Set(activities.map { $0.activityId })

        if request.withHeader {
            let bundle = L10n.bundle(for: environment.locale)
            let chips = ListQuery.chips(forKeys: keys, allTitle: L10n.string("ui.chip.all", bundle: bundle))
            let sportName = selected.flatMap { key in chips.first { $0.typeKey == key }?.title }
            let summaryBuilder = PeriodSummaryBuilder(system: environment.system, locale: environment.locale)
            let summary: PeriodSummary
            if request.detailsLoaded {
                let totals = PeriodTotals.week(containing: environment.now, activities: activities,
                                               typeKey: selected, calendar: environment.calendar)
                summary = summaryBuilder.weekSummary(totals, sportName: sportName)
            } else {
                summary = summaryBuilder.loadingWeekSummary(sportName: sportName)
            }
            built.header = ListHeaderModel(chips: chips, selectedChip: selected, summary: summary)
            built.chipKeys = keys
        }
        return built
    }

    private func publish(_ built: Built, generation: Int, environment env: BuildEnvironment) {
        guard generation == self.generation else {
            return
        }
        self.ids = built.ids
        self.items = built.items
        self.nightDays = built.nights
        self.nightBuilder = built.nights.isEmpty ? nil
            : NightRowBuilder(locale: env.locale, calendar: env.calendar, now: env.now)
        self.rows = built.rows
        self.knownIds = built.allIds
        self.header = built.header
        self.chipKeys = built.chipKeys
        applyToOrganizer(built.filter, matched: built.matched)
        self.compareId = readCompareId()
        self.builtForDay = env.now
        self.isLoaded = true
        onUpdate?(.list)
    }

    /// One activity changed: rebuild its row on main (one row is cheap). The whole list
    /// is rebuilt instead when the change can reach beyond the row: an id the list has
    /// never seen (a new activity), an activity whose match against the filter changed
    /// (the organizer filter, which stats read, must follow), or one in this week (the
    /// "this week" card would show stale totals).
    private func updateRow(_ id: String) {
        // The organizer registers a new activity before notifying with its id, so it is
        // found below: what tells a new activity apart is the last build not knowing it.
        guard knownIds.contains(id) else {
            reload()
            return
        }
        guard let activity = organizer.activity(forId: id) else {
            return
        }
        let filter = currentFilter()
        if !filter.isEmpty {
            let selected = ListQuery.selectedChip(in: filter.query, chipKeys: chipKeys)
            let matches = filter.parsedSearch()?.predicate(selectedChip: selected)
            let passes = (!filter.quickFilter || ListFilter.passesQuickFilter(activity))
                && (matches?(activity) ?? true)
            if passes != (rows[id] != nil) {
                reload()
                return
            }
        }
        guard rows[id] != nil else {
            return
        }
        let env = environment()
        if let week = env.calendar.dateInterval(of: .weekOfYear, for: env.now), week.contains(activity.date) {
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

/// The alert after a failed refresh, one line per service in error (same text as the
/// legacy list's `reportServiceError`).
struct ServiceErrorReport: Equatable {
    let title: String
    let message: String

    struct Line {
        let service: String
        let status: GCWebStatus
        let description: String?
    }

    /// `nil` when there is nothing to say. The legacy list showed an empty alert then.
    static func build(lines: [Line], lastError: String?, bundle: Bundle = .main) -> ServiceErrorReport? {
        var messages: [String] = []
        var messageOnly = true
        for line in lines where line.status != .OK {
            if line.status != .customMessage {
                messageOnly = false
            }
            messages.append("\(line.service): \(line.description ?? "")")
        }
        if messages.isEmpty, let lastError = lastError {
            messages.append(lastError)
        }
        guard !messages.isEmpty else {
            // The legacy list showed an empty alert here; keep a trace for bug reports.
            RZSLog.info("Refresh error with no service status and no last error: no alert")
            return nil
        }
        let title = L10n.string(messageOnly ? "Message" : "Error updating", bundle: bundle)
        return ServiceErrorReport(title: title, message: messages.joined(separator: "\n"))
    }

    static func current(web: GCWebConnect) -> ServiceErrorReport? {
        let services: [gcWebService] = [.garmin, .connectStats, .strava]
        let lines = services.map { service in
            Line(service: web.webServiceDescription(service) ?? "",
                 status: web.status(for: service),
                 description: web.statusDescription(for: service))
        }
        return build(lines: lines, lastError: web.lastError?.localizedDescription)
    }
}
