//  MIT License
//
//  Created on 10/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import Observation
import RZUtils

/// State of the modern one-field screen (replaces `GCStatsOneFieldViewController`): the
/// config the user picks, and the model built from it on the worker. `generation` drops
/// stale builds, as `StatsStore`.
@MainActor
@Observable
final class OneFieldStore {

    private(set) var config: OneFieldConfig
    private(set) var model: OneFieldModel?
    private(set) var isBuilding = false

    @ObservationIgnored let field: GCField
    /// For the x picker. `nil` until read, when the screen wasn't opened from the Fields view.
    @ObservationIgnored private(set) var allFields: [GCField]?
    @ObservationIgnored private let organizer: GCActivitiesOrganizer
    /// The legacy config the stats screen had, for what the controls do not hold.
    @ObservationIgnored private var base: GCStatsMultiFieldConfig?
    @ObservationIgnored private var observer: ModelObserver?
    @ObservationIgnored private var changesTask: Task<Void, Never>?
    @ObservationIgnored private(set) var generation = 0

    /// - Parameters:
    ///   - controls: the stats screen's controls (the Fields view).
    ///   - allFields: the fields of the Fields view, for the x picker.
    init(field: GCField, allFields: [GCField], controls: StatsControls, base: GCStatsMultiFieldConfig?,
         organizer: GCActivitiesOrganizer) {
        self.field = field
        self.allFields = allFields
        self.organizer = organizer
        self.base = base
        let x = GCModernOneFieldBridge.defaultXField(for: field, allFields: allFields)
        self.config = OneFieldConfig(fields: controls, fieldKey: field.key, xFieldKey: x?.key)
    }

    /// The stats of a field for its sport, from anywhere: on the period last chosen in the stats,
    /// over a year. The fields for the x picker are read first, on the worker.
    init(field: GCField, organizer: GCActivitiesOrganizer, defaults: UserDefaults = .standard) {
        self.field = field
        self.organizer = organizer
        var controls = StatsControls()
        controls.typeKey = field.activityType
        controls.view = .fields
        controls.period = StatsControls.storedPeriod(in: defaults) ?? controls.period
        self.config = OneFieldConfig(fields: controls, fieldKey: field.key, xFieldKey: nil)
    }

    deinit {
        changesTask?.cancel()
    }

    /// Observe the organizer and the settings, and build. Idempotent.
    func start() {
        if observer == nil {
            let observer = ModelObserver(organizer: organizer)
            self.observer = observer
            let changes = observer.changes
            changesTask = Task { [weak self] in
                for await change in changes {
                    guard let self else { return }
                    switch change {
                    case .activitiesChanged, .settingsChanged:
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

    func update(_ change: (inout OneFieldConfig) -> Void) {
        var next = config
        change(&next)
        next = next.normalized()
        guard next != config else { return }
        config = next
        rebuild()
    }

    var legacyConfig: GCStatsMultiFieldConfig {
        config.controls.config(from: base)
    }

    func xField(forKey key: String?) -> GCField? {
        guard let key else { return nil }
        return allFields?.first { $0.key == key }
    }

    // MARK: - Build

    func rebuild() {
        generation += 1
        let gen = generation
        guard let allFields else {
            loadFields(generation: gen)
            return
        }
        let legacy = legacyConfig
        let request = OneFieldSource.Request(config: config, legacy: legacy, field: field,
                                             xField: xField(forKey: config.xFieldKey), allFields: allFields,
                                             organizer: organizer,
                                             // Reads the app's organizer and profile: on main.
                                             cutOff: legacy.calendarConfig.cutOff,
                                             // Every iPhone the app runs on is wider than 320 points.
                                             histogramBuckets: 24, now: Date(),
                                             calendar: GCAppGlobal.calculationCalendar())
        let builder = OneFieldBuilder(system: GCUnit.getGlobalSystem(), locale: Locale.autoupdatingCurrent,
                                      calendar: GCAppGlobal.calculationCalendar())
        let config = self.config
        isBuilding = true
        GCAppGlobal.worker().async { [weak self] in
            let model = builder.model(OneFieldSource.input(request), config: config, now: Date())
            Task { @MainActor [weak self] in
                self?.publish(model, generation: gen)
            }
        }
    }

    /// The fields the Fields view would have for the sport, then the build.
    private func loadFields(generation gen: Int) {
        var controls = config.controls
        controls.view = .fields
        controls.period = .all
        let request = StatsSource.Request(controls: controls, activities: organizer.activities, now: Date(),
                                          calendar: GCAppGlobal.calculationCalendar(), referenceDate: nil, cutOff: nil)
        let field = self.field
        isBuilding = true
        GCAppGlobal.worker().async { [weak self] in
            let fields = StatsSource.fields(request).allFields
            let x = GCModernOneFieldBridge.defaultXField(for: field, allFields: fields)
            Task { @MainActor [weak self] in
                guard let self, self.generation == gen else { return }
                self.allFields = fields
                self.config.xFieldKey = x?.key
                self.rebuild()
            }
        }
    }

    /// Not private for tests, which replay a build that finishes late.
    func publish(_ model: OneFieldModel, generation gen: Int) {
        guard gen == generation else { return }
        isBuilding = false
        self.model = model
    }
}
