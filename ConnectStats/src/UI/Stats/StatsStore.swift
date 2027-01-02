//  MIT License
//
//  Created on 03/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import Observation
import RZUtils
import RZChartSpec

/// A sport the type menu offers.
struct StatsTypeChoice: Hashable, Identifiable, Sendable {
    var id: String { key }
    let key: String
    let name: String
}

/// State of the modern stats screen (`ui-modernization.md` §5.3). The controls are kept
/// in a `GCStatsMultiFieldConfig`, so the legacy drill-down screens get the same slicing.
/// Only the view on screen is built, on the worker; `generation` drops stale builds.
@MainActor
@Observable
final class StatsStore {

    private(set) var controls: StatsControls
    private(set) var dashboard: StatsDashboardModel?
    private(set) var fieldSections: [StatsFieldSection] = []
    private(set) var calendarRows: [StatsCalendarRow] = []
    private(set) var calendarChart: ChartSpec?
    private(set) var typeChoices: [StatsTypeChoice] = []
    private(set) var isBuilding = false
    /// The list search, when the stats follow it (`useFilter`).
    private(set) var filterText: String?
    /// A best effort's activity is being looked up.
    private(set) var findingRecord: String?
    /// The analysis cards under the dashboard; nil until built ("Pending...").
    private(set) var analyses: StatsAnalysesModel?
    /// The field of the cumulative card (distance, duration, elevation).
    private(set) var cumulativeMetric: StatsMetric = .distance
    /// The field of the best rolling and derived history cards; the first available if nil.
    private(set) var bestRollingKey: String?

    /// Garmin's health data, a choice beside the sports. nil where it isn't offered
    let health: HealthStatsStore?
    /// Muscles of the strength sessions, under the header. nil where it isn't offered
    let muscles: MuscleStatsStore?

    @ObservationIgnored private(set) var config: GCStatsMultiFieldConfig
    @ObservationIgnored private(set) var allFields: [GCField] = []
    @ObservationIgnored private let organizer: GCActivitiesOrganizer
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var observer: ModelObserver?
    @ObservationIgnored private var changesTask: Task<Void, Never>?
    @ObservationIgnored private(set) var generation = 0
    @ObservationIgnored private var builtDay: Date?
    /// How the periods on screen were cut, and those of the build under way.
    @ObservationIgnored private var slicing: StatsPeriod.Slicing?
    @ObservationIgnored private var nextSlicing: StatsPeriod.Slicing?
    /// The start of the current period, of the tiles on screen.
    @ObservationIgnored private var currentStart: Date?
    @ObservationIgnored private(set) var analysesGeneration = 0
    /// What the cards on screen were built for: other sports or searches clear them.
    @ObservationIgnored private var analysesScope: String?

    init(organizer: GCActivitiesOrganizer, config: GCStatsMultiFieldConfig? = nil, health: HealthStatsStore? = nil,
         muscles: MuscleStatsStore? = nil, defaults: UserDefaults = .standard) {
        self.organizer = organizer
        self.defaults = defaults
        self.health = health
        self.muscles = muscles
        // Same start as the legacy tab: the current activity's sport. The period is the last
        // one chosen.
        var start = config.map { StatsControls(config: $0) } ?? StatsControls()
        if config == nil {
            if let current = organizer.currentActivity() {
                start.typeKey = current.activityTypeDetail.key
            }
            if let period = StatsControls.storedPeriod(in: defaults) {
                start.period = period
            }
        }
        start = start.normalized()
        self.controls = start
        self.config = start.config(from: config)
    }

    deinit {
        changesTask?.cancel()
    }

    /// Observe the organizer, the derived curves and the settings, and build. Idempotent.
    func start(derived: RZParentObject? = GCAppGlobal.derived()) {
        if observer == nil {
            let observer = ModelObserver(organizer: organizer, web: nil, derived: derived)
            self.observer = observer
            let changes = observer.changes
            changesTask = Task { [weak self] in
                for await change in changes {
                    guard let self else { return }
                    switch change {
                    case .activitiesChanged, .settingsChanged, .derivedChanged:
                        self.rebuild()
                    case .healthChanged:
                        self.health?.rebuild()
                    default:
                        break
                    }
                }
            }
        }
        if dashboard == nil && fieldSections.isEmpty && calendarRows.isEmpty {
            rebuild()
        } else {
            health?.rebuild()
        }
    }

    /// The day changed since the last build: "this week" moved.
    func refreshIfDayChanged(now: Date = Date()) {
        let calendar = GCAppGlobal.calculationCalendar()
        if let builtDay, !calendar.isDate(builtDay, inSameDayAs: now) {
            rebuild()
        }
    }

    func update(_ change: (inout StatsControls) -> Void) {
        var next = controls
        change(&next)
        next = next.normalized()
        guard next != controls else { return }
        let needsBuild = next.typeKey != controls.typeKey || next.matchPrimaryType != controls.matchPrimaryType
            || next.view != controls.view || next.period != controls.period || next.lookback != controls.lookback
            || next.periodType != controls.periodType || next.useFilter != controls.useFilter
            || next.comparison != controls.comparison
        if next.period != controls.period {
            StatsControls.store(period: next.period, in: defaults)
        }
        controls = next
        config = next.config(from: config)
        if needsBuild {
            rebuild()
        }
    }

    // MARK: - Build

    func rebuild() {
        // Another profile, unit or day
        health?.rebuild()
        generation += 1
        let gen = generation
        let controls = self.controls
        let now = Date()
        builtDay = now
        let calendarConfig = config.calendarConfig
        let request = StatsSource.Request(
            controls: controls,
            activities: controls.useFilter ? organizer.filteredActivities() : organizer.activities,
            now: now,
            calendar: GCAppGlobal.calculationCalendar(),
            referenceDate: calendarConfig?.referenceDate,
            cutOff: calendarConfig?.cutOff)
        nextSlicing = StatsPeriod.Slicing(controls: controls, referenceDate: request.referenceDate, cutOff: request.cutOff)
        filterText = controls.useFilter ? organizer.lastSearchString : nil
        let locale = Locale.autoupdatingCurrent
        let system = GCUnit.getGlobalSystem()
        isBuilding = true
        GCAppGlobal.worker().async { [weak self] in
            let built = StatsStore.build(request, system: system, locale: locale)
            Task { @MainActor [weak self] in
                self?.publish(built, generation: gen)
            }
        }
        // Queued after the dashboard on the serial worker: the dashboard renders first.
        muscles?.rebuild(controls.view == .dashboard ? request : nil)
        rebuildAnalyses()
    }

    // MARK: - Analyses

    func selectCumulative(_ metric: StatsMetric) {
        guard metric != cumulativeMetric else { return }
        cumulativeMetric = metric
        rebuildAnalyses()
    }

    func selectBestRolling(_ key: String) {
        guard key != (analyses?.bestRollingKey ?? bestRollingKey) else { return }
        bestRollingKey = key
        rebuildAnalyses()
    }

    /// The four analysis cards, read through the legacy engine on the worker. Only for
    /// the dashboard, which shows them.
    func rebuildAnalyses() {
        guard controls.view == .dashboard else { return }
        analysesGeneration += 1
        let gen = analysesGeneration
        let scope = "\(controls.typeKey)|\(controls.matchPrimaryType)|\(controls.useFilter ? (organizer.lastSearchString ?? "") : "")"
        if scope != analysesScope {
            analyses = nil
            analysesScope = scope
        }
        let request = StatsAnalysesSource.Request(controls: controls, config: config, organizer: organizer,
                                                  now: Date(), calendar: GCAppGlobal.calculationCalendar(),
                                                  cumulative: cumulativeMetric, bestRollingKey: bestRollingKey)
        let locale = Locale.autoupdatingCurrent
        GCAppGlobal.worker().async { [weak self] in
            let model = StatsStore.buildAnalyses(request, locale: locale)
            Task { @MainActor [weak self] in
                self?.publishAnalyses(model, generation: gen)
            }
        }
    }

    nonisolated static func buildAnalyses(_ request: StatsAnalysesSource.Request, locale: Locale) -> StatsAnalysesModel {
        let input = StatsAnalysesSource.input(request)
        return StatsAnalysesBuilder(locale: locale, calendar: request.calendar)
            .model(input, now: request.now, bestRollingKey: request.bestRollingKey)
    }

    /// Not private for tests, which replay a build that finishes late.
    func publishAnalyses(_ model: StatsAnalysesModel, generation gen: Int) {
        guard gen == analysesGeneration else { return }
        analyses = model
    }

    /// What one build produced: only the view on screen is filled.
    struct Built {
        var dashboard: StatsDashboardModel?
        var currentStart: Date?
        var fieldSections: [StatsFieldSection] = []
        var allFields: [GCField] = []
        var calendarRows: [StatsCalendarRow] = []
        var calendarChart: ChartSpec?
        var typeChoices: [StatsTypeChoice] = []
    }

    /// Worker. `nonisolated static` so the performance test can time it.
    nonisolated static func build(_ request: StatsSource.Request, system: gcUnitSystem, locale: Locale) -> Built {
        var built = Built()
        let calendar = request.calendar
        switch request.controls.view {
        case .dashboard:
            let input = StatsSource.dashboard(request)
            built.currentStart = input.currentStart
            built.dashboard = StatsDashboardBuilder(system: system, locale: locale, calendar: calendar).model(input)
        case .fields:
            let fields = StatsSource.fields(request)
            built.fieldSections = StatsFieldsBuilder(system: system, locale: locale).sections(fields.sections)
            built.allFields = fields.allFields
        case .calendar:
            let period: StatsControls.Period = request.controls.period == .all ? .year : request.controls.period
            let buckets = StatsSource.buckets(request, period: period)
            let start = request.controls.lookbackStart(before: request.now, calendar: calendar)
            let shown = start.map { from in buckets.filter { $0.start >= from } } ?? buckets
            built.calendarRows = StatsCalendarBuilder(system: system, locale: locale, calendar: calendar)
                .rows(shown, period: period, comparison: request.controls.comparison)
            let dashboard = StatsDashboardBuilder(system: system, locale: locale, calendar: calendar)
            let current = calendar.dateInterval(of: dashboard.component(period), for: request.now)?.start ?? request.now
            built.calendarChart = dashboard.periodChart(buckets, period: period, from: start, through: current)
        }
        let types = GCActivityTypeSelection(activityType: GC_TYPE_ALL).activityTypeList(in: request.activities)
        built.typeChoices = types.map { StatsTypeChoice(key: $0.key, name: $0.displayName()) }
            .sorted { ($0.key == GC_TYPE_ALL ? 0 : 1, $0.name) < ($1.key == GC_TYPE_ALL ? 0 : 1, $1.name) }
        return built
    }

    /// Not private for tests, which replay a build that finishes late.
    func publish(_ built: Built, generation gen: Int) {
        guard gen == generation else { return }
        isBuilding = false
        slicing = nextSlicing
        currentStart = built.currentStart
        dashboard = built.dashboard
        fieldSections = built.fieldSections
        allFields = built.allFields
        calendarRows = built.calendarRows
        calendarChart = built.calendarChart
        if !built.typeChoices.isEmpty {
            typeChoices = built.typeChoices
        }
    }

    // MARK: - Numbers

    /// The period of a bar or of a row.
    func period(starting start: Date) -> StatsPeriod? {
        slicing?.starting(start)
    }

    /// A tile of the dashboard: always the calendar period, whatever the bars show.
    func tileNumber(_ tile: StatsTile) -> NumberRef? {
        guard let currentStart, let slicing, let metric = StatsMetric(rawValue: tile.id) else { return nil }
        return StatsPeriod.Slicing(controls: slicing.controls, periodType: .calendar, referenceDate: nil, cutOff: nil)
            .starting(currentStart).number(metric)
    }

    /// The field of the trend card, and the choices that show its periods laid over each other.
    func trendStats() -> (field: GCField, controls: StatsControls)? {
        guard let slicing, let metric = dashboard?.trendMetric else { return nil }
        var shown = slicing.controls
        guard let field = GCField(for: metric.flag, andActivityType: StatsSource.fieldTypeKey(shown)) else { return nil }
        shown.graph = .cumulative
        shown.periodType = .calendar
        return (field, shown)
    }

    // MARK: - Records

    /// The activity of a record: known for the maxima, looked up for a best effort (it reads
    /// the tracks of one month of activities), then shown in the detail.
    func openRecord(_ record: StatsRecord) {
        if let id = record.activityId {
            GCAppGlobal.focus(onActivityId: id)
            return
        }
        guard let key = record.bestEffort, findingRecord == nil else { return }
        findingRecord = record.id
        let activities = organizer.activities
        GCAppGlobal.worker().async { [weak self] in
            let found = GCModernStatsBridge.bestRollingActivity(flag: key.flag, activityType: key.typeKey,
                                                                x: key.x, within: activities)
            let id = found?.activityId
            Task { @MainActor [weak self] in
                self?.findingRecord = nil
                if let id {
                    GCAppGlobal.focus(onActivityId: id)
                }
            }
        }
    }

    func field(forKey key: String) -> GCField? {
        allFields.first { $0.key == key }
    }
}
