//  MIT License
//
//  Created on 04/12/2026 for ConnectStats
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

/// State of the modern calendar screen (`designs/ui-modernization.md` §4.7, §5.4): the
/// visible month's dots, the selected day's activities and stats, the sport filter.
@MainActor
@Observable
final class CalendarStore {

    enum Segment: Int, CaseIterable, Sendable {
        case activities = 0
        case stats = 1
    }

    private(set) var visibleMonth: Date
    private(set) var selectedDay: Date
    /// Primary activity type key, `GC_TYPE_ALL` for every sport.
    private(set) var typeKey: String = GC_TYPE_ALL
    private(set) var typeChoices: [StatsTypeChoice] = []
    private(set) var markers: [DateComponents: DayMarkers] = [:]
    /// Bumped with every new set of markers, so the month view reloads its decorations.
    private(set) var markersGeneration = 0
    private(set) var dayRows: [ActivityRowModel] = []
    private(set) var stats: [CalendarStatsRow] = []
    /// The night of the selected day, when Garmin has anything for that day. Opens its Day screen.
    private(set) var night: (date: String, row: NightRowModel)?
    private(set) var compareId: String?
    var segment: Segment {
        didSet {
            GCAppGlobal.configSet(CONFIG_CALENDAR_SEGMENT, intVal: segment.rawValue)
            GCAppGlobal.saveSettings()
        }
    }
    private(set) var comparison: StatsControls.Comparison

    @ObservationIgnored private let organizer: GCActivitiesOrganizer
    @ObservationIgnored private var observer: ModelObserver?
    @ObservationIgnored private var changesTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    @ObservationIgnored private let health: () -> [GarminHealthDay]

    init(organizer: GCActivitiesOrganizer, now: Date = Date(), health: @escaping () -> [GarminHealthDay] = { [] }) {
        self.organizer = organizer
        self.health = health
        let day = organizer.currentActivity()?.date ?? now
        self.visibleMonth = day
        self.selectedDay = day
        self.segment = Segment(rawValue: GCAppGlobal.configGetInt(CONFIG_CALENDAR_SEGMENT, defaultValue: 0)) ?? .activities
        let index = GCAppGlobal.configGetInt(CONFIG_CALENDAR_COMPARISON, defaultValue: 0)
        let choices = CalendarStatsBuilder.comparisons
        self.comparison = choices[index >= 0 && index < choices.count ? index : 0]
    }

    deinit {
        changesTask?.cancel()
    }

    var calendar: Calendar { GCAppGlobal.calculationCalendar() }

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
                    case .activitiesChanged, .settingsChanged, .activityUpdated, .healthChanged:
                        self.rebuild()
                    default:
                        break
                    }
                }
            }
        }
        rebuild()
    }

    // MARK: - User actions

    func showMonth(containing date: Date) {
        guard !calendar.isDate(date, equalTo: visibleMonth, toGranularity: .month) else { return }
        visibleMonth = date
        rebuild()
    }

    func select(day: Date) {
        guard !calendar.isDate(day, inSameDayAs: selectedDay) else { return }
        selectedDay = day
        if !calendar.isDate(day, equalTo: visibleMonth, toGranularity: .month) {
            visibleMonth = day
        }
        rebuild()
    }

    func selectType(_ key: String) {
        guard key != typeKey else { return }
        typeKey = key
        rebuild()
    }

    /// Tap on a comparison: percent, difference, value, and round again. Remembered.
    func cycleComparison() {
        comparison = CalendarStatsBuilder.next(after: comparison)
        if let index = CalendarStatsBuilder.comparisons.firstIndex(of: comparison) {
            GCAppGlobal.configSet(CONFIG_CALENDAR_COMPARISON, intVal: index)
            GCAppGlobal.saveSettings()
        }
        rebuild()
    }

    /// Mark or clear the compare activity, as the list's swipe action.
    func toggleCompare(_ id: String) {
        let activities = organizer.activities
        guard let index = activities.firstIndex(where: { $0.activityId == id }) else { return }
        if organizer.hasCompareActivity && organizer.selectedCompareActivityIndex == UInt(index) {
            organizer.hasCompareActivity = false
        } else {
            organizer.selectedCompareActivityIndex = UInt(index)
            organizer.hasCompareActivity = true
        }
        compareId = organizer.compareActivity()?.activityId
    }

    /// Ignore or use the activity in stats (`skipAlways`), as the list's swipe action.
    func toggleIgnore(_ id: String) {
        guard let activity = organizer.activity(forId: id) else { return }
        activity.skipAlways = !activity.skipAlways
        if let db = activity.db {
            activity.save(toDb: db)
        }
        rebuild()
    }

    func isIgnored(_ id: String) -> Bool {
        dayRows.first { $0.id == id }?.isSkipped ?? false
    }

    // MARK: - Build

    struct Request {
        var activities: [GCActivity]
        var typeKey: String
        var month: Date
        var day: Date
        var comparison: StatsControls.Comparison
        var calendar: Calendar
        var system: gcUnitSystem
        var locale: Locale
        var now: Date
    }

    struct Built {
        var markers: [DateComponents: DayMarkers] = [:]
        var typeChoices: [StatsTypeChoice] = []
        var dayRows: [ActivityRowModel] = []
        var stats: [CalendarStatsRow] = []
    }

    func rebuild() {
        generation += 1
        let gen = generation
        compareId = organizer.compareActivity()?.activityId
        night = readNight()
        let request = Request(activities: organizer.activities, typeKey: typeKey, month: visibleMonth,
                              day: selectedDay, comparison: comparison, calendar: calendar,
                              system: GCUnit.getGlobalSystem(), locale: .autoupdatingCurrent, now: Date())
        GCAppGlobal.worker().async { [weak self] in
            let built = CalendarStore.build(request)
            Task { @MainActor [weak self] in
                self?.publish(built, generation: gen)
            }
        }
    }

    /// Not while a sport is chosen: a night is none.
    private func readNight() -> (date: String, row: NightRowModel)? {
        guard typeKey == GC_TYPE_ALL else { return nil }
        let date = GarminHealthDate.string(selectedDay, in: calendar.timeZone)
        guard let day = health().first(where: { $0.date == date }), day.hasData || day.night == .notSynced else { return nil }
        return (date, NightRowBuilder(locale: .autoupdatingCurrent, calendar: calendar, now: Date()).row(for: day))
    }

    /// Worker. `nonisolated static` so tests can call it.
    nonisolated static func build(_ request: Request) -> Built {
        var built = Built()
        let calendar = request.calendar
        let markersBuilder = DayMarkersBuilder(calendar: calendar)
        guard let monthInterval = markersBuilder.monthInterval(containing: request.month) else { return built }

        let activities = request.activities.filter { $0.activityType != GC_TYPE_DAY }
        let inMonth = activities.filter { monthInterval.containsHalfOpen($0.date) }
        // The menu offers the sports of the visible month (as the legacy button did), plus
        // the selected one so it never disappears from under the user.
        var types = Set(GCActivityTypeSelection(activityType: GC_TYPE_ALL).activityTypeList(in: inMonth).map(\.key))
        types.insert(request.typeKey)
        built.typeChoices = types.map { StatsTypeChoice(key: $0, name: GCActivityType(forKey: $0).displayName() ?? $0) }
            .sorted { ($0.key == GC_TYPE_ALL ? 0 : 1, $0.name) < ($1.key == GC_TYPE_ALL ? 0 : 1, $1.name) }

        let selected = GCActivityTypeSelection(activityType: request.typeKey).selected(activities: activities)
        built.markers = markersBuilder.markers(for: DayMarkerInput.inputs(for: selected.filter { monthInterval.containsHalfOpen($0.date) }),
                                               in: monthInterval)

        if let dayInterval = calendar.dateInterval(of: .day, for: request.day) {
            let ofDay = selected.filter { dayInterval.containsHalfOpen($0.date) }.sorted { $0.date < $1.date }
            built.dayRows = ActivityRowBuilder(system: request.system, locale: request.locale,
                                               calendar: calendar, now: request.now)
                .rows(for: ActivityRowInput.inputs(for: ofDay))
        }

        let buckets = CalendarSource.periodBuckets(activities: selected, fieldTypeKey: request.typeKey,
                                                   day: request.day, calendar: calendar)
        built.stats = CalendarStatsBuilder(system: request.system, locale: request.locale, calendar: calendar)
            .rows(buckets, day: request.day, comparison: request.comparison)
        return built
    }

    /// Not private for tests, which replay a build that finishes late.
    func publish(_ built: Built, generation gen: Int) {
        guard gen == generation else { return }
        if built.markers != markers {
            markers = built.markers
            markersGeneration += 1
        }
        typeChoices = built.typeChoices
        dayRows = built.dayRows
        stats = built.stats
    }
}

extension DateInterval {
    /// `start <= date < end`: an activity at midnight belongs to the day it starts.
    func containsHalfOpen(_ date: Date) -> Bool {
        date >= start && date < end
    }
}
