//  MIT License
//
//  Created on 26/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import XCTest
@testable import ConnectStats

/// Muscles over a period of the Stats (issue #194): which sessions count, the sets saved in the main
/// database, and what is said of the ones that aren't read. Invented activities.
@MainActor
class GCTestMuscleStats: XCTestCase {

    var db: FMDatabase!
    var calendar = Calendar(identifier: .gregorian)
    /// A Wednesday.
    var now: Date { date(2026, 12, 16) }

    override func setUp() {
        super.setUp()
        db = FMDatabase(path: nil)
        db.open()
        GCActivitiesOrganizer.ensureDbStructure(db)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.firstWeekday = 2
    }

    override func tearDown() {
        db.close()
        super.tearDown()
    }

    func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    func activity(_ id: String, _ date: Date, _ type: String = GCActivity.strengthTypeKey) -> GCActivity {
        let rv = GCActivity(id: "test_muscles_\(id)")
        rv.changeActivityType(GCActivityType(forKey: type))
        rv.date = date
        return rv
    }

    func set(_ category: String, _ duration: Double = 30.125, reps: Double? = 10) -> StrengthSetMessage {
        StrengthSetMessage(setType: "active", start: Date(timeIntervalSince1970: 1_797_000_000), duration: duration,
                           repetitions: reps, weight: 16, weightUnit: "kilogram", category: category, workoutStep: 1)
    }

    func request(_ activities: [GCActivity], _ period: StatsControls.Period = .week,
                 type: String = GCActivity.strengthTypeKey, primary: Bool = true) -> StatsSource.Request {
        var controls = StatsControls()
        controls.typeKey = type
        controls.matchPrimaryType = primary
        controls.period = period
        return StatsSource.Request(controls: controls, activities: activities, now: now, calendar: calendar)
    }

    // MARK: - Period

    func testActivitiesOfThePeriod() {
        let all = [activity("tomorrow", date(2026, 12, 17)), activity("tuesday", date(2026, 12, 15)),
                   activity("run", date(2026, 12, 15), GC_TYPE_RUNNING), activity("sunday", date(2026, 12, 13)),
                   activity("november", date(2026, 11, 20)), activity("lastyear", date(2025, 12, 16))]
        func ids(_ request: StatsSource.Request) -> [String] {
            StrengthPeriod.activities(request).map { $0.activityId.replacingOccurrences(of: "test_muscles_", with: "") }
        }
        XCTAssertEqual(ids(request(all)), ["tuesday"])
        XCTAssertEqual(ids(request(all, .month)), ["tuesday", "sunday"])
        XCTAssertEqual(ids(request(all, .year)), ["tuesday", "sunday", "november"])
        XCTAssertEqual(ids(request(all, type: GC_TYPE_FITNESS)), ["tuesday"], "fitness includes strength")
        XCTAssertEqual(ids(request(all, type: GC_TYPE_FITNESS, primary: false)), [])
        XCTAssertEqual(ids(request(all, type: GC_TYPE_RUNNING)), [])
        XCTAssertEqual(ids(request(all, type: GC_TYPE_ALL)), [])
    }

    // MARK: - Saved sets

    /// What is saved gives the same card as the sets themselves.
    func testSameTotalsFromTheSavedSets() throws {
        let one = activity("one", date(2026, 12, 15)), two = activity("two", date(2026, 12, 14)), none = activity("none", date(2026, 12, 14))
        let sets = [one.activityId: [set("squat", 40.1), set("curl"), set("squat", 3, reps: 0)], two.activityId: [set("squat", 33.337)],
                    none.activityId: []]
        for activity in [one, two, none] { StrengthPeriod.save(try XCTUnwrap(sets[activity.activityId]), for: activity, db: db) }
        let period = StrengthPeriod(activities: [one, two, none], db: db)
        XCTAssertEqual(period.sets, sets)
        XCTAssertTrue(period.unread.isEmpty, "read and without sets isn't unread")

        let table = MuscleTable(revision: "a", exercises: [:], fallbacks: ["squat": .init(main: [.quads], helping: [.glutes])], notices: [])
        let direct = MuscleTally(sessions: [two, one].map { StrengthSession(messages: sets[$0.activityId]!) }, table: table)
        let saved = MuscleTally(sessions: period.sessions, table: table)
        XCTAssertEqual(saved.work, direct.work)
        XCTAssertEqual(saved.counted, direct.counted)
        XCTAssertEqual(saved.work[.quads]?.main.sets, 2)

        // Another table, the same saved sets: nothing is stale
        let other = MuscleTable(revision: "b", exercises: [:], fallbacks: ["squat": .init(main: [.calves], helping: [])], notices: [])
        XCTAssertEqual(Array(MuscleTally(sessions: period.sessions, table: other).work.keys), [.calves])

        // A new import replaces the row
        StrengthPeriod.save([set("curl")], for: one, db: db)
        XCTAssertEqual(StrengthPeriod(activities: [one], db: db).sets[one.activityId]?.count, 1)
    }

    /// The sets go to the main database with each save of the track, whoever saves it.
    func testSavingATrackCopiesItsSets() throws {
        let file = "track_test_muscles_copy.db"
        RZFileOrganizer.removeEditableFile(file)
        let trackdb = FMDatabase(path: RZFileOrganizer.writeableFilePath(file))
        trackdb.open()
        defer {
            trackdb.close()
            RZFileOrganizer.removeEditableFile(file)
        }
        let saved = activity("copy", now)
        saved.db = db
        saved.strengthSetMessages = [set("squat")]
        saved.saveTrackpointsAndLaps(toDb: trackdb)
        if let worker = saved.settings.worker { worker.sync {} }
        XCTAssertEqual(StrengthPeriod(activities: [saved], db: db).sets[saved.activityId], [set("squat")])

        // Read back from the track db alone, without loading the activity
        let other = activity("copy", now)
        other.trackdb = trackdb
        XCTAssertEqual(other.strengthSetsOnPhone(), [set("squat")])
        XCTAssertNil(other.strengthSetMessages)
        XCTAssertNil(activity("nothing", now).strengthSetsOnPhone())
    }

    /// A bad number is a missing one, and doesn't leave the session unread for ever.
    func testNaNIsSavedAsMissing() throws {
        let bad = activity("nan", now)
        StrengthPeriod.save([set("squat", .nan), set("curl", 20, reps: .infinity)], for: bad, db: db)
        let sets = try XCTUnwrap(StrengthPeriod(activities: [bad], db: db).sets[bad.activityId])
        XCTAssertEqual(sets.map(\.category), ["squat", "curl"])
        XCTAssertEqual(sets.map(\.duration), [nil, 20])
        XCTAssertEqual(sets.map(\.repetitions), [10, nil])
    }

    // MARK: - Store

    func wait(_ message: String, until done: @escaping () -> Bool) async {
        for _ in 0..<500 {
            if done() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTFail(message)
    }

    /// Its own database: the store reads it on another queue.
    func source(_ onPhone: @escaping (GCActivity) -> [StrengthSetMessage]?) -> MuscleStatsStore.Source {
        let database = self.db!
        return .init(worker: DispatchQueue(label: "test"), db: { database }, onPhone: onPhone)
    }

    func testReadsWhatThePhoneHasAndSaysWhatIsMissing() async {
        let activities = ["a", "b", "c"].map { activity($0, date(2026, 12, 15)) }
        let squat = [set("squat")]
        let store = MuscleStatsStore(source: source { $0.activityId.hasSuffix("c") ? nil : squat })
        store.rebuild(request(activities))
        await wait("read") { store.reading.total == 3 && !store.reading.isWorking }
        XCTAssertEqual(store.reading, .init(total: 3, unread: 0, unavailable: 1, isWorking: false, canDownload: false))
        XCTAssertEqual(store.model?.rows[.sets]?.first { $0.muscle == .quads }?.value, "2")
        XCTAssertEqual(StrengthPeriod(activities: activities, db: db).sets.count, 2, "saved for the next time")

        store.rebuild(request([activity("run", now, GC_TYPE_RUNNING)]))
        await wait("nothing") { store.reading.total == 0 }
        XCTAssertNil(store.model, "a period without strength")
        store.rebuild(request(activities, type: GC_TYPE_RUNNING))
        XCTAssertNil(store.model)
        XCTAssertEqual(store.reading, .init())
    }

    func testDownloadsWhenAsked() async {
        let activities = (0..<20).map { activity("d\($0)", date(2026, 12, 15)) }
        let squat = [set("squat")]
        var batches: [Int] = []
        var source = source { $0.strengthSetMessages }
        source.isDownloadable = { _ in true }
        source.download = { batch in
            batches.append(batch.count)
            for activity in batch { activity.strengthSetMessages = squat }
        }
        let store = MuscleStatsStore(source: source)
        store.rebuild(request(activities))
        await wait("offered") { store.reading.canDownload }
        XCTAssertEqual(store.reading.unread, 20)
        XCTAssertNil(store.model, "nothing is drawn yet")
        XCTAssertEqual(batches, [], "not without being asked")
        store.downloadUnread()
        await wait("read") { store.reading.total == 20 && store.reading.unread == 0 && !store.reading.isWorking }
        XCTAssertEqual(batches, [15, 5])
        XCTAssertEqual(store.model?.rows[.sets]?.first { $0.muscle == .quads }?.value, "20")
    }

    func testStopsWhenNothingComes() async {
        let activities = (0..<20).map { activity("e\($0)", date(2026, 12, 15)) }
        var batches = 0
        var source = source { _ in nil }
        source.isDownloadable = { _ in true }
        source.downloadsAlone = { true }
        source.download = { _ in batches += 1 }
        let store = MuscleStatsStore(source: source)
        store.rebuild(request(activities))
        await wait("gave up") { batches > 0 && store.reading.canDownload }
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(batches, 1, "the rest isn't tried")
        store.rebuild(request(activities))
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(batches, 1, "nor at the next refresh")
        store.downloadUnread()
        await wait("asked") { batches == 2 && store.reading.canDownload }
        XCTAssertEqual(store.reading.unread, 20, "and still said to be missing")
    }

    /// The batches that are left aren't downloaded for a screen that shows something else.
    func testStopsWhenTheUserLeaves() async {
        let activities = (0..<20).map { activity("g\($0)", date(2026, 12, 15)) }
        let squat = [set("squat")]
        let away = request(activities, type: GC_TYPE_RUNNING)
        var batches: [Int] = []
        var source = source { $0.strengthSetMessages }
        source.isDownloadable = { _ in true }
        var store: MuscleStatsStore!
        source.download = { batch in
            batches.append(batch.count)
            for activity in batch { activity.strengthSetMessages = squat }
            if batches.count == 1 { store.rebuild(away) }
        }
        store = MuscleStatsStore(source: source)
        store.rebuild(request(activities))
        await wait("offered") { store.reading.canDownload }
        store.downloadUnread()
        await wait("left") { batches.count == 1 && store.reading.total == 0 }
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(batches, [15])
        XCTAssertNil(store.model)

        store.rebuild(request(activities))
        await wait("offered again") { store.reading.canDownload }
        XCTAssertEqual(store.reading.unread, 5)
    }

    /// Files that came without any set are no failed download: the next batch follows.
    func testFilesWithoutSetsAreNoFailure() async {
        let activities = (0..<20).map { activity("f\($0)", date(2026, 12, 15)) }
        var came: Set<String> = []
        var batches: [Int] = []
        var source = source { came.contains($0.activityId) ? [] : nil }
        source.isDownloadable = { _ in true }
        source.downloadsAlone = { true }
        source.download = { batch in
            batches.append(batch.count)
            came.formUnion(batch.map(\.activityId))
        }
        let store = MuscleStatsStore(source: source)
        store.rebuild(request(activities))
        await wait("read") { store.reading.total == 20 && store.reading.unread == 0 && !store.reading.isWorking }
        XCTAssertEqual(batches, [15, 5])
        XCTAssertNil(store.model)
        XCTAssertEqual(store.reading.unavailable, 0, "read, without sets")
    }

    func testOnlyTheSetsOfThePeriodAreRead() {
        let one = activity("one", now), other = activity("other", now)
        StrengthPeriod.save([set("squat")], for: one, db: db)
        StrengthPeriod.save([set("curl")], for: other, db: db)
        XCTAssertEqual(Array(StrengthPeriod.saved(for: [one.activityId, "unknown"], db: db).keys), [one.activityId])
        XCTAssertEqual(StrengthPeriod.saved(for: [], db: db).count, 0)
    }

    /// A partial period never says that a muscle wasn't targeted at all.
    func testPartialPeriodSaysSo() {
        var period = StrengthPeriod(activities: [activity("a", now), activity("b", now)], db: nil)
        period.add([set("squat")], for: period.activities[0])
        XCTAssertTrue(MuscleStatsStore.model(period)?.notTargeted?.contains("read") == true
                      || Locale.autoupdatingCurrent.language.languageCode != "en")
        period.add([], for: period.activities[1])
        XCTAssertTrue(period.unread.isEmpty)
    }
}
