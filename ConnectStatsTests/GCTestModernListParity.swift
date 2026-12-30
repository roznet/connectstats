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

import XCTest
@testable import ConnectStats
import RZUtils

/// Activity list parity (issue #121): search and sport chips, quick filter, the
/// "this week" summary and the refresh error report. Activities are invented, no database.
class GCTestModernListParity: XCTestCase {

    let en = Locale(identifier: "en_GB")
    let fr = Locale(identifier: "fr_FR")

    // MARK: - Query and chips

    func testQueryTermsKeepQuotedPhrases() {
        XCTAssertEqual(ListQuery.terms("  running  \"col du galibier\" dist > 10 km "),
                       ["running", "\"col du galibier\"", "dist", ">", "10", "km"])
        XCTAssertEqual(ListQuery.terms(""), [])
        XCTAssertEqual(ListQuery.normalized("  weekof 30/11/2026 \n"), "weekof 30/11/2026")
        XCTAssertEqual(ListQuery.normalized(nil), "")
    }

    func testChipStateIsDerivedFromTheSearch() {
        let keys = [GC_TYPE_RUNNING, GC_TYPE_CYCLING]
        XCTAssertNil(ListQuery.selectedChip(in: "", chipKeys: keys))
        XCTAssertNil(ListQuery.selectedChip(in: "dist > 10 km", chipKeys: keys))
        XCTAssertEqual(ListQuery.selectedChip(in: "dist > 10 km cycling", chipKeys: keys), GC_TYPE_CYCLING)
        // The search is case insensitive, so is the chip.
        XCTAssertEqual(ListQuery.selectedChip(in: "Running weekof 30/11/2026", chipKeys: keys), GC_TYPE_RUNNING)
        // Inside a quoted phrase it is text, not a type.
        XCTAssertNil(ListQuery.selectedChip(in: "\"running club\"", chipKeys: keys))
        // A type with no chip (no such activity) is just text.
        XCTAssertNil(ListQuery.selectedChip(in: "swimming", chipKeys: keys))
    }

    func testChipComposesWithTheSearch() {
        let keys = [GC_TYPE_RUNNING, GC_TYPE_CYCLING]
        var query = "dist > 10 km"
        query = ListQuery.toggling(GC_TYPE_RUNNING, in: query, chipKeys: keys)
        XCTAssertEqual(query, "running dist > 10 km")
        // Another chip replaces the type, keeps the rest.
        query = ListQuery.toggling(GC_TYPE_CYCLING, in: query, chipKeys: keys)
        XCTAssertEqual(query, "cycling dist > 10 km")
        XCTAssertEqual(ListQuery.selectedChip(in: query, chipKeys: keys), GC_TYPE_CYCLING)
        // The selected chip again clears it.
        query = ListQuery.toggling(GC_TYPE_CYCLING, in: query, chipKeys: keys)
        XCTAssertEqual(query, "dist > 10 km")
        // "All" removes any type, typed by hand or not.
        XCTAssertEqual(ListQuery.toggling(nil, in: "Running \"col\" 2026", chipKeys: keys), "\"col\" 2026")
        XCTAssertEqual(ListQuery.toggling(GC_TYPE_RUNNING, in: "", chipKeys: keys), "running")
    }

    func testChipsOrderedByFrequencyWithoutDays() {
        let types = [GC_TYPE_CYCLING, GC_TYPE_RUNNING, GC_TYPE_DAY, GC_TYPE_RUNNING, GC_TYPE_DAY, GC_TYPE_DAY,
                     GC_TYPE_SWIMMING, GC_TYPE_CYCLING, GC_TYPE_RUNNING, GC_TYPE_HIKING]
        XCTAssertEqual(ListQuery.chipKeys(forTypeKeys: types),
                       [GC_TYPE_RUNNING, GC_TYPE_CYCLING, GC_TYPE_HIKING, GC_TYPE_SWIMMING])
        let chips = ListQuery.chips(forKeys: [GC_TYPE_RUNNING], allTitle: "All")
        XCTAssertEqual(chips.map(\.typeKey), [nil, GC_TYPE_RUNNING])
        XCTAssertEqual(chips[1].sport, .running)
        XCTAssertFalse(ListHeaderModel(chips: chips, selectedChip: nil, summary: nil).showsChips,
                       "one sport: chips would not filter anything")
    }

    // MARK: - Invented activities

    /// The calculation calendar: the one `GCHistoryAggregatedStats` buckets with.
    var calendar: Calendar { GCAppGlobal.calculationCalendar() }

    /// Wednesday noon of a fixed week, in the calculation calendar's time zone.
    var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 12))!
    }

    func activity(_ id: String, _ type: GCActivityType, _ date: Date,
                  name: String = "Activity", distance: Double? = 10_000, duration: Double = 3_000,
                  elevation: Double? = nil, skip: Bool = false) -> GCActivity {
        let act = GCActivity()
        act.activityId = id
        act.activityName = name
        act.date = date
        act.changeActivityType(type)
        // A real summaryData: with none, the first field read starts the lazy
        // loadSummaryData, which finds nothing in the db for an invented id and
        // replaces metaData (wiping skipAlways). setSummaryField also ignores elevation.
        var values: [GCField: GCActivitySummaryValue] = [:]
        func set(_ flag: gcFieldFlag, _ unit: GCUnit, _ value: Double) {
            let field = GCField(for: flag, andActivityType: act.activityType)!
            values[field] = GCActivitySummaryValue(for: field, value: GCNumberWithUnit(unit: unit, andValue: value))
        }
        if let distance = distance {
            set(.sumDistance, GCUnit.meter(), distance)
            set(.weightedMeanSpeed, GCUnit.mps(), distance / duration)
        }
        set(.sumDuration, GCUnit.second(), duration)
        if let elevation = elevation {
            set(.altitudeMeters, GCUnit.meter(), elevation)
        }
        act.updateSummaryData(values)
        if skip {
            act.skipAlways = true
        }
        return act
    }

    func meters(_ number: GCNumberWithUnit?) -> Double? {
        number?.convert(to: GCUnit.meter()).value
    }

    func seconds(_ number: GCNumberWithUnit?) -> Double? {
        number?.convert(to: GCUnit.second()).value
    }

    /// Newest first, like the organizer.
    func weekActivities() -> [GCActivity] {
        let start = calendar.dateInterval(of: .weekOfYear, for: now)!.start
        return [
            activity("run-2", GCActivityType.running(), start.addingTimeInterval(2 * 86_400 + 3_600), name: "Tempo run",
                     distance: 12_000, duration: 3_600, elevation: 120),
            activity("day-1", GCActivityType.day(), start.addingTimeInterval(86_400 + 7_200), distance: 8_000, duration: 86_000),
            activity("bike-1", GCActivityType.cycling(), start.addingTimeInterval(86_400 + 3_600), name: "Commute",
                     distance: 30_000, duration: 4_000, elevation: 300),
            activity("skip-1", GCActivityType.running(), start.addingTimeInterval(86_400), name: "Treadmill",
                     distance: 5_000, duration: 1_500, skip: true),
            activity("run-1", GCActivityType.running(), start.addingTimeInterval(3_600), name: "Easy run",
                     distance: 8_000, duration: 2_700, elevation: 40),
            // Last week: never in "this week".
            activity("run-0", GCActivityType.running(), start.addingTimeInterval(-3_600), name: "Tempo run",
                     distance: 21_000, duration: 6_300),
        ]
    }

    // MARK: - This week

    func testWeekTotalsMatchHandCalculation() throws {
        let activities = weekActivities()

        let all = PeriodTotals.week(containing: now, activities: activities, typeKey: nil, calendar: calendar)
        // Hand calculation: run-2 + bike-1 + run-1. Not the day summary, not the ignored
        // treadmill run, not last week's run.
        XCTAssertEqual(all.count, 3)
        XCTAssertEqual(try XCTUnwrap(meters(all.distance)), 12_000 + 30_000 + 8_000, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(seconds(all.duration)), 3_600 + 4_000 + 2_700, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(meters(all.elevationGain)), 120 + 300 + 40, accuracy: 0.5)

        let running = PeriodTotals.week(containing: now, activities: activities, typeKey: GC_TYPE_RUNNING, calendar: calendar)
        XCTAssertEqual(running.count, 2)
        XCTAssertEqual(try XCTUnwrap(meters(running.distance)), 12_000 + 8_000, accuracy: 0.5)

        let swimming = PeriodTotals.week(containing: now, activities: activities, typeKey: GC_TYPE_SWIMMING, calendar: calendar)
        XCTAssertEqual(swimming.count, 0)
    }

    func testWeekStartFollowsSettings() throws {
        let saved = GCAppGlobal.configGetInt(CONFIG_FIRST_DAY_WEEK, defaultValue: 1)
        defer { GCAppGlobal.configSet(CONFIG_FIRST_DAY_WEEK, intVal: saved) }

        // Sunday noon before the Wednesday `now`.
        GCAppGlobal.configSet(CONFIG_FIRST_DAY_WEEK, intVal: 2)
        let sunday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 12))!
        let activities = [activity("sun", GCActivityType.running(), sunday)]

        let monday = calendar
        XCTAssertEqual(monday.firstWeekday, 2)
        XCTAssertEqual(PeriodTotals.week(containing: now, activities: activities, typeKey: nil, calendar: monday).count, 0,
                       "Monday start: Sunday is last week")

        GCAppGlobal.configSet(CONFIG_FIRST_DAY_WEEK, intVal: 1)
        let sundayStart = calendar
        XCTAssertEqual(sundayStart.firstWeekday, 1)
        XCTAssertEqual(PeriodTotals.week(containing: now, activities: activities, typeKey: nil, calendar: sundayStart).count, 1,
                       "Sunday start: Sunday is this week")
    }

    func testWeekSummaryText() {
        let builder = PeriodSummaryBuilder(system: .metric, locale: en)
        let totals = PeriodTotals(count: 3,
                                  distance: GCNumberWithUnit(name: "kilometer", andValue: 50),
                                  duration: GCNumberWithUnit(name: "second", andValue: 10_300),
                                  elevationGain: GCNumberWithUnit(name: "meterelevation", andValue: 460))
        let summary = builder.weekSummary(totals, sportName: nil)
        XCTAssertFalse(summary.isEmpty)
        XCTAssertEqual(summary.countText, "3 activities")
        XCTAssertTrue(summary.kicker.hasPrefix("This week · 3 activities · "), summary.kicker)
        XCTAssertEqual(summary.metrics.count, 2)
        XCTAssertTrue(summary.headline.contains(" · "), summary.headline)
        XCTAssertNotNil(summary.elevationGain)

        let one = builder.weekSummary(PeriodTotals(count: 1, distance: nil,
                                                   duration: GCNumberWithUnit(name: "second", andValue: 1_800),
                                                   elevationGain: nil),
                                      sportName: "Fitness")
        XCTAssertEqual(one.countText, "1 activity")
        XCTAssertTrue(one.kicker.hasPrefix("This week · Fitness · "), one.kicker)
        XCTAssertEqual(one.metrics.count, 1, "no distance: duration only, never 0 km")
        XCTAssertNil(one.elevationGain)

        let empty = builder.weekSummary(.empty, sportName: "Running")
        XCTAssertTrue(empty.isEmpty)
        XCTAssertEqual(empty.headline, "No activities yet this week")
        XCTAssertNil(empty.countText)

        let french = PeriodSummaryBuilder(system: .metric, locale: fr).weekSummary(totals, sportName: nil)
        XCTAssertEqual(french.countText, "3 séances")
        XCTAssertTrue(french.kicker.hasPrefix("Cette semaine"), french.kicker)
        XCTAssertTrue(french.metrics[0].value.contains(","), "French decimal comma: \(french.metrics[0].value)")
    }

    // MARK: - Store build with a filter

    func environment() -> ActivityListStore.BuildEnvironment {
        ActivityListStore.BuildEnvironment(system: .metric, locale: en, calendar: calendar, now: now)
    }

    func build(query: String = "", quickFilter: Bool = false, detailsLoaded: Bool = true,
               adding more: [GCActivity] = []) -> ActivityListStore.Built {
        let filter = ListFilter(query: query, quickFilter: quickFilter)
        return ActivityListStore.build(weekActivities() + more, environment: environment(),
                                       request: .init(filter: filter, search: filter.parsedSearch(),
                                                      detailsLoaded: detailsLoaded))
    }

    func testBuildWithoutFilterShowsEverything() {
        let built = build()
        XCTAssertEqual(built.ids, ["run-2", "day-1", "bike-1", "skip-1", "run-1", "run-0"])
        XCTAssertNil(built.matched)
        XCTAssertEqual(built.allIds.count, 6)
        XCTAssertEqual(built.header.chips.map(\.typeKey), [nil, GC_TYPE_RUNNING, GC_TYPE_CYCLING])
        XCTAssertNil(built.header.selectedChip)
        XCTAssertEqual(built.header.summary?.countText, "3 activities")
        XCTAssertTrue(built.rows["skip-1"]?.isSkipped ?? false)
    }

    func testBuildWithSearchAndChip() {
        let text = build(query: "tempo")
        XCTAssertEqual(text.ids, ["run-2", "run-0"])
        XCTAssertEqual(text.matched, ["run-2", "run-0"])
        XCTAssertEqual(text.allIds.count, 6, "known ids include the filtered out ones")

        let chip = build(query: "cycling")
        XCTAssertEqual(chip.ids, ["bike-1"])
        XCTAssertEqual(chip.header.selectedChip, GC_TYPE_CYCLING)
        let cyclingTitle = chip.header.chips.first { $0.typeKey == GC_TYPE_CYCLING }?.title ?? "?"
        XCTAssertTrue(chip.header.summary?.kicker.contains(cyclingTitle) ?? false, chip.header.summary?.kicker ?? "")
        XCTAssertEqual(chip.header.summary?.countText, "1 activity")
    }

    /// Issue #226: the chip selects by type, as the card does, not by a word in the name.
    func testChipMatchesTheTypeNotTheText() {
        let errands = activity("hike-1", GCActivityType.hiking(), now.addingTimeInterval(-3_600), name: "Running errands")

        let chip = build(query: "running", quickFilter: true, adding: [errands])
        XCTAssertEqual(chip.header.selectedChip, GC_TYPE_RUNNING)
        XCTAssertEqual(chip.ids, ["run-2", "run-1", "run-0"], "the hike is no run, whatever its name")
        // run-0 is last week's.
        XCTAssertEqual(chip.header.summary?.countText, "2 activities")

        XCTAssertEqual(build(query: "Running", adding: [errands]).ids, ["run-2", "skip-1", "run-1", "run-0"],
                       "typed by hand it lights the chip, so it is the chip; an ignored run stays in the list")
        XCTAssertEqual(build(query: "running tempo", adding: [errands]).ids, ["run-2", "run-0"],
                       "the rest of the search still applies")
        XCTAssertEqual(build(query: "running errands", adding: [errands]).ids, [])

        let quoted = build(query: "\"running\" errands", adding: [errands])
        XCTAssertNil(quoted.header.selectedChip)
        XCTAssertEqual(quoted.ids, ["hike-1"], "in quotes it is text")
    }

    func testTypeWithoutChipIsText() {
        let pool = activity("hike-2", GCActivityType.hiking(), now.addingTimeInterval(-3_600), name: "Swimming pool and back")
        let built = build(query: "swimming", adding: [pool])
        XCTAssertNil(built.header.selectedChip)
        XCTAssertEqual(built.ids, ["hike-2"])
    }

    /// Issue #226: before the details are loaded the totals would be partial.
    func testNoTotalsUntilTheDetailsAreLoaded() throws {
        let loading = build(query: "running", detailsLoaded: false)
        XCTAssertEqual(loading.ids, ["run-2", "skip-1", "run-1", "run-0"], "the list itself doesn't wait")
        let summary = try XCTUnwrap(loading.header.summary)
        XCTAssertTrue(summary.isEmpty)
        XCTAssertEqual(summary.headline, "Loading…")
        XCTAssertNil(summary.countText)
        XCTAssertNil(summary.elevationGain)
        XCTAssertEqual(summary.metrics.count, 0)
        XCTAssertTrue(summary.kicker.hasPrefix("This week · "), "still says which sport: \(summary.kicker)")

        XCTAssertEqual(PeriodSummaryBuilder(system: .metric, locale: fr).loadingWeekSummary(sportName: nil).headline,
                       "Chargement…")
    }

    func testQuickFilterHidesDaysAndIgnoredAndComposes() {
        let quick = build(quickFilter: true)
        XCTAssertEqual(quick.ids, ["run-2", "bike-1", "run-1", "run-0"])
        XCTAssertEqual(quick.matched, Set(quick.ids))

        let both = build(query: "run", quickFilter: true)
        XCTAssertEqual(both.ids, ["run-2", "run-1", "run-0"], "skip-1 is a run but ignored")
    }

    // MARK: - New activity after a refresh

    @MainActor
    func makeStore(_ name: String) -> (ActivityListStore, GCActivitiesOrganizer, FMDatabase) {
        RZFileOrganizer.removeEditableFile(name)
        let db = FMDatabase(path: RZFileOrganizer.writeableFilePath(name))
        db.open()
        GCActivitiesOrganizer.ensureDbStructure(db)
        let organizer = GCActivitiesOrganizer(testModeWithDb: db)
        organizer.activities = weekActivities()
        let env = environment()
        let store = ActivityListStore(organizer: organizer, environment: { env })
        return (store, organizer, db)
    }

    /// Waits for the next published build that shows `id`.
    @MainActor
    func expectList(_ store: ActivityListStore, toShow id: String) -> XCTestExpectation {
        let shown = expectation(description: "list shows \(id)")
        shown.assertForOverFulfill = false
        store.onUpdate = { [weak store] update in
            if update == .list, store?.ids.contains(id) == true {
                shown.fulfill()
            }
        }
        return shown
    }

    func newActivity() -> GCActivity {
        let act = activity("run-new", GCActivityType.running(), now.addingTimeInterval(-600), name: "This morning")
        act.location = ""
        return act
    }

    /// The organizer adds a new activity before notifying with its id, which looks like
    /// an update of a known one: the list must still rebuild (it used to drop it).
    @MainActor
    func testUpdateForUnknownIdRebuildsTheList() {
        let (store, organizer, db) = makeStore("test_modern_list_new.db")
        defer { db.close() }
        let loaded = expectList(store, toShow: "run-2")
        store.reload()
        wait(for: [loaded], timeout: 5)

        var activities = organizer.activities
        activities.insert(newActivity(), at: 0)
        organizer.activities = activities
        let shown = expectList(store, toShow: "run-new")
        store.handle(.activityUpdated("run-new"))
        wait(for: [shown], timeout: 5)
        XCTAssertEqual(store.ids.first, "run-new")
        XCTAssertEqual(store.header.summary?.countText, "4 activities", "this week's card counts it")
    }

    /// The card leaves "Loading…" once the organizer has loaded the details.
    @MainActor
    func testCardShowsTotalsOnceTheOrganizerHasLoaded() throws {
        let name = "test_modern_list_loading.db"
        RZFileOrganizer.removeEditableFile(name)
        let db = FMDatabase(path: RZFileOrganizer.writeableFilePath(name))
        db.open()
        defer { db.close() }
        GCActivitiesOrganizer.ensureDbStructure(db)
        let organizer = try XCTUnwrap(GCActivitiesOrganizer(testModeWithDb: db, loadDetails: false))
        organizer.activities = weekActivities()
        let env = environment()
        let store = ActivityListStore(organizer: organizer, environment: { env })

        XCTAssertFalse(organizer.loadCompleted())
        let first = expectList(store, toShow: "run-2")
        store.reload()
        wait(for: [first], timeout: 5)
        XCTAssertNil(store.header.summary?.countText)

        _ = organizer.ensureDetailsLoaded()
        XCTAssertTrue(organizer.loadCompleted())
        let second = expectList(store, toShow: "run-2")
        store.handle(.activitiesChanged)
        wait(for: [second], timeout: 5)
        XCTAssertEqual(store.header.summary?.countText, "3 activities")
    }

    /// End to end: registering a downloaded activity reaches the observing store.
    @MainActor
    func testRegisteredActivityReachesTheList() {
        let (store, organizer, db) = makeStore("test_modern_list_register.db")
        defer { db.close() }
        let loaded = expectList(store, toShow: "run-2")
        store.start()
        wait(for: [loaded], timeout: 5)

        let shown = expectList(store, toShow: "run-new")
        organizer.registerTemporaryActivity(newActivity(), forActivityId: "run-new")
        wait(for: [shown], timeout: 5)
        store.stop()
    }

    // MARK: - Refresh errors

    func testServiceErrorReport() {
        typealias Line = ServiceErrorReport.Line
        let ok = [Line(service: "Garmin", status: .OK, description: "ok"),
                  Line(service: "Strava", status: .OK, description: "ok")]
        XCTAssertNil(ServiceErrorReport.build(lines: ok, lastError: nil), "nothing to say: no empty alert")

        let lastError = ServiceErrorReport.build(lines: ok, lastError: "The Internet connection appears to be offline.")
        XCTAssertEqual(lastError?.message, "The Internet connection appears to be offline.")

        let message = ServiceErrorReport.build(lines: [Line(service: "ConnectStats", status: .customMessage, description: "Maintenance tonight")],
                                               lastError: "ignored")
        XCTAssertEqual(message?.title, L10n.string("Message"))
        XCTAssertEqual(message?.message, "ConnectStats: Maintenance tonight")

        let error = ServiceErrorReport.build(lines: [Line(service: "ConnectStats", status: .customMessage, description: "Maintenance"),
                                                     Line(service: "Strava", status: .loginFailed, description: "Login failed"),
                                                     Line(service: "Garmin", status: .OK, description: nil)],
                                             lastError: nil)
        XCTAssertEqual(error?.title, L10n.string("Error updating"))
        XCTAssertEqual(error?.message, "ConnectStats: Maintenance\nStrava: Login failed")
    }

    func testWebErrorIsNotCoalescedAway() {
        XCTAssertEqual(ModelObserver.coalesce([.webStatus("a"), .webError, .webStatus(NOTIFY_END)]),
                       [.webError, .webStatus(NOTIFY_END)])
    }
}
