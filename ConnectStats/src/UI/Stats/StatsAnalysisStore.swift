//  MIT License
//
//  Created on 10/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import Observation
import RZUtils

/// State of one full analysis screen (`ui-modernization.md` §5.3, part 2 step 2): the
/// options of its kind, a build on the worker (`generation` drops stale builds), the
/// lookup of the activity behind a best rolling point, and the best rolling rebuild.
@MainActor
@Observable
final class StatsAnalysisStore {

    let kind: StatsAnalysisKind
    private(set) var model: StatsAnalysisScreenModel?
    private(set) var isBuilding = false
    private(set) var cumulative: StatsCumulativeScreenConfig
    private(set) var performance = StatsPerformanceScreenConfig()
    private(set) var bestRolling: StatsBestRollingScreenConfig
    private(set) var derivedHistory: StatsDerivedHistoryScreenConfig
    /// The best rolling point whose activity is being looked up ("x|period").
    private(set) var finding: String?
    /// No activity found for the point tapped.
    var notFound = false
    /// The best rolling rebuild, while it runs.
    private(set) var rebuildStage: gcModernRebuildStage = .idle

    @ObservationIgnored let controls: StatsControls
    @ObservationIgnored let config: GCStatsMultiFieldConfig
    @ObservationIgnored private let organizer: GCActivitiesOrganizer
    /// For HRV and resting HR under the Performance graph
    @ObservationIgnored private let healthDays: () -> [GarminHealthDay]
    @ObservationIgnored private(set) var generation = 0
    @ObservationIgnored private var observer: ModelObserver?
    @ObservationIgnored private var changesTask: Task<Void, Never>?
    @ObservationIgnored private var rebuild: GCModernBestRollingRebuild?

    /// Opens on what the card showed: its field (cumulative, best rolling and derived
    /// history share the card's best rolling field, as legacy).
    init(kind: StatsAnalysisKind, controls: StatsControls, config: GCStatsMultiFieldConfig,
         organizer: GCActivitiesOrganizer, cumulativeMetric: StatsMetric = .distance, bestRollingKey: String? = nil,
         healthDays: @escaping () -> [GarminHealthDay] = { [] }) {
        self.kind = kind
        self.controls = controls
        self.config = config
        self.organizer = organizer
        self.healthDays = healthDays
        var cumulative = StatsCumulativeScreenConfig()
        cumulative.metric = cumulativeMetric
        self.cumulative = cumulative
        var best = StatsBestRollingScreenConfig()
        best.fieldKey = bestRollingKey
        best.logX = GCAppGlobal.configGetBool(CONFIG_POWER_CURVE_LOG_SCALE, defaultValue: true)
        self.bestRolling = best
        var history = StatsDerivedHistoryScreenConfig()
        history.fieldKey = bestRollingKey
        self.derivedHistory = history
    }

    deinit {
        changesTask?.cancel()
    }

    /// Observe the organizer and the derived curves, and build. Idempotent.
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
                        // A rebuild publishes its own result when it is done.
                        if self.rebuildStage != .download && self.rebuildStage != .calculate {
                            self.rebuildModel()
                        }
                    case .healthChanged where self.kind == .performance:
                        if self.healthDays().isEmpty {
                            // Turned off, or another user: gone at once, not after the build
                            self.model?.health = nil
                        }
                        self.rebuildModel()
                    default:
                        break
                    }
                }
            }
        }
        if model == nil {
            rebuildModel()
        }
    }

    // MARK: Options

    func update(cumulative change: (inout StatsCumulativeScreenConfig) -> Void) {
        var next = cumulative
        change(&next)
        guard next != cumulative else { return }
        cumulative = next
        rebuildModel()
    }

    func update(performance change: (inout StatsPerformanceScreenConfig) -> Void) {
        var next = performance
        change(&next)
        guard next != performance else { return }
        performance = next
        rebuildModel()
    }

    func update(bestRolling change: (inout StatsBestRollingScreenConfig) -> Void) {
        var next = bestRolling
        change(&next)
        if next.fieldKey != bestRolling.fieldKey {
            // Another field has other months: back to the current one.
            next.month = nil
        }
        guard next != bestRolling else { return }
        bestRolling = next
        rebuildModel()
    }

    func update(derivedHistory change: (inout StatsDerivedHistoryScreenConfig) -> Void) {
        var next = derivedHistory
        change(&next)
        if next.fieldKey != derivedHistory.fieldKey {
            // The xs are a duration or a distance depending on the field.
            next.shortX = nil
            next.longX = nil
        }
        guard next != derivedHistory else { return }
        derivedHistory = next
        rebuildModel()
    }

    // MARK: Build

    func rebuildModel() {
        generation += 1
        let gen = generation
        let calendar = GCAppGlobal.calculationCalendar()
        let request = StatsAnalysisScreensSource.Request(kind: kind, controls: controls, config: config,
                                                         organizer: organizer, now: Date(), calendar: calendar,
                                                         cumulative: cumulative, performance: performance,
                                                         bestRolling: bestRolling, derivedHistory: derivedHistory,
                                                         healthDays: kind == .performance ? healthDays() : [])
        let locale = Locale.autoupdatingCurrent
        let system = GCUnit.getGlobalSystem()
        isBuilding = true
        GCAppGlobal.worker().async { [weak self] in
            let model = StatsAnalysisStore.build(request, system: system, locale: locale)
            Task { @MainActor [weak self] in
                self?.publish(model, generation: gen)
            }
        }
    }

    nonisolated static func build(_ request: StatsAnalysisScreensSource.Request, system: gcUnitSystem,
                                  locale: Locale) -> StatsAnalysisScreenModel {
        let builder = StatsAnalysisScreenBuilder(system: system, locale: locale, calendar: request.calendar)
        switch StatsAnalysisScreensSource.input(request) {
        case .cumulative(let input): return builder.cumulative(input, config: request.cumulative, now: request.now)
        case .performance(let input):
            var model = builder.performance(input)
            // The dates of the graph above. No graph, no health
            if model.spec != nil, let start = input.performance?.fitness.x.first {
                model.health = HealthStatsBuilder(locale: locale, calendar: request.calendar, now: request.now)
                    .trends(days: request.healthDays, from: Date(timeIntervalSince1970: start))
            }
            return model
        case .bestRolling(let input): return builder.bestRolling(input, config: request.bestRolling)
        case .derivedHistory(let input): return builder.derivedHistory(input)
        }
    }

    /// Not private for tests, which replay a build that finishes late.
    func publish(_ model: StatsAnalysisScreenModel, generation gen: Int) {
        guard gen == generation else { return }
        isBuilding = false
        self.model = model
    }

    // MARK: Best rolling: activity of a point

    /// The activity that set a curve's best at x (meters or seconds), then its detail. Reads
    /// the tracks of one month of activities, on the worker.
    func openActivity(period: StatsBestRollingPeriod, x: Double) {
        guard finding == nil, let model, let key = model.fieldKey, let month = model.month,
              let field = GCField(forKey: key, andActivityType: StatsSource.fieldTypeKey(controls)) else { return }
        let calendar = GCAppGlobal.calculationCalendar()
        let at: (period: gcDerivedPeriod, date: Date)
        switch period {
        case .month: at = (.month, month)
        case .previousMonth: at = (.month, calendar.date(byAdding: .month, value: -1, to: month) ?? month)
        case .year: at = (.year, month)
        case .previousYear: at = (.year, calendar.date(byAdding: .year, value: -1, to: month) ?? month)
        case .allTime: at = (.all, month)
        }
        finding = "\(x)|\(period.rawValue)"
        let activities = organizer.activities
        GCAppGlobal.worker().async { [weak self] in
            let found = GCModernStatsAnalysesBridge.bestRollingActivity(field: field, period: at.period, date: at.date,
                                                                        x: x, within: activities)
            let id = found?.activityId
            Task { @MainActor [weak self] in
                self?.finding = nil
                if let id {
                    GCAppGlobal.focus(onActivityId: id)
                } else {
                    self?.notFound = true
                }
            }
        }
    }

    // MARK: Best rolling: rebuild

    var isRebuilding: Bool { rebuildStage == .download || rebuildStage == .calculate }

    /// Rebuild the month shown, as the legacy "Rebuild Analysis" (after a confirmation).
    func rebuildMonth() {
        guard !isRebuilding, let model, let key = model.fieldKey, let month = model.month,
              let field = GCField(forKey: key, andActivityType: StatsSource.fieldTypeKey(controls)) else { return }
        let rebuild = GCModernBestRollingRebuild(field: field, month: month, activities: organizer.activities)
        rebuild.onStage = { [weak self] stage in
            // Called on main.
            MainActor.assumeIsolated {
                guard let self else { return }
                self.rebuildStage = stage
                if stage == .done {
                    self.rebuild = nil
                    self.rebuildModel()
                }
            }
        }
        self.rebuild = rebuild
        rebuild.start()
    }
}
