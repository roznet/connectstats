//  MIT License
//
//  Created on 24/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import XCTest
@testable import ConnectStats
import FitFileParser
import RZUtils

/// Strength sets (#180): reading, storage, interpretation, totals and texts. Every value is invented;
/// the FIT files are encoded here.
class GCTestStrengthSets: XCTestCase {

    let en = Locale(identifier: "en_GB")
    let fr = Locale(identifier: "fr_FR")
    let start = Date(timeIntervalSince1970: 1_790_000_000)

    func set(_ at: Double, _ duration: Double?, reps: Double? = nil, weight: Double? = 0, unit: String? = "kilogram",
             _ category: String? = "squat", _ number: String? = "20") -> StrengthSetMessage {
        StrengthSetMessage(setType: "active", start: start.addingTimeInterval(at), duration: duration, repetitions: reps,
                           weight: weight, weightUnit: unit, category: category, categorySubtype: number, workoutStep: nil)
    }
    func rest(_ at: Double, _ duration: Double) -> StrengthSetMessage {
        StrengthSetMessage(setType: "rest", start: start.addingTimeInterval(at), duration: duration)
    }
    func model(_ messages: [StrengthSetMessage], hr: [StrengthSession.HeartRateSample] = [], duration: Double? = nil,
               locale: Locale? = nil, system: gcUnitSystem = .metric) -> StrengthModel {
        StrengthBuilder(system: system, locale: locale ?? en)
            .model(for: StrengthSession(messages: messages, heartRate: hr), duration: duration)
    }

    // MARK: - Exercise

    func testRepeatedExerciseIsOne() {
        XCTAssertEqual(StrengthExercise(category: "squat|squat|squat", subtype: "20|20|20"), .named(category: "squat", number: 20))
        XCTAssertEqual(StrengthExercise(category: "squat", subtype: "20"), .named(category: "squat", number: 20))
        XCTAssertEqual(StrengthExercise(category: "squat", subtype: nil), .named(category: "squat", number: nil))
    }

    func testHesitationIsNeverACertainExercise() {
        XCTAssertEqual(StrengthExercise(category: "deadlift|deadlift|squat", subtype: "0|25"), .candidates(["Deadlift", "Squat"]),
                       "fewer numbers than categories: nothing says which belongs to which")
        XCTAssertEqual(StrengthExercise(category: "squat|unknown", subtype: "20|0"), .candidates(["Body weight wall squat"]))
        XCTAssertEqual(StrengthExercise(category: "squat|squat", subtype: "20"), .candidates(["Squat"]))
    }

    func testUnknownExercise() {
        for category in [nil, "", "unknown", "unknown|unknown|unknown", "||"] {
            XCTAssertEqual(StrengthExercise(category: category, subtype: nil), .unknown)
        }
    }

    func testExerciseNames() {
        let names = ExerciseNames.shared
        XCTAssertGreaterThan(names.table.count, 40, "the table is in the app")
        XCTAssertEqual(names.name(category: "plank", number: 66), "Side plank")
        XCTAssertEqual(names.name(category: "plank", number: 64_000), "Plank", "a number newer than the table")
        XCTAssertEqual(names.name(category: "exercise_category_99", number: 1), "Exercise category 99")
        XCTAssertEqual(names.name(category: "banded_exercises", number: 35), "Banded row")
    }

    func testCandidatesText() {
        let builder = StrengthBuilder(system: .metric, locale: en)
        XCTAssertEqual(builder.name(.candidates(["Deadlift", "Squat"])), "Deadlift or squat")
        XCTAssertEqual(builder.name(.candidates(["Deadlift", "Lunge", "Squat"])), "Deadlift, lunge or squat")
        XCTAssertEqual(builder.name(.candidates(["Squat"])), "Squat?")
        XCTAssertEqual(StrengthBuilder(system: .metric, locale: fr).name(.unknown), "Exercice inconnu")
    }

    // MARK: - Skipped

    func testSkippedIsShortWithZeroReps() {
        func skipped(_ duration: Double?, _ reps: Double?) -> Bool {
            StrengthSession(messages: [set(0, duration, reps: reps)]).sets[0].isSkipped
        }
        XCTAssertTrue(skipped(3, 0))
        XCTAssertTrue(skipped(9.9, 0))
        XCTAssertFalse(skipped(10, 0), "a hold")
        XCTAssertFalse(skipped(40, 0), "a hold")
        XCTAssertFalse(skipped(3, nil), "not recorded isn't 0")
        XCTAssertFalse(skipped(3, 1))
        XCTAssertFalse(skipped(nil, 0), "how long it was isn't known")
    }

    func testSkippedSetsStayVisibleAndOutOfTheTotals() {
        let m = model([set(0, 30, reps: 10), rest(30, 60), set(90, 3, reps: 0), rest(93, 5),
                       set(98, 2, reps: 0, "lunge", "21")], duration: 100)
        XCTAssertEqual(m.title, "1 set · 10 reps")
        XCTAssertEqual(m.kpis.map { $0.value?.text }, ["1", "10", "0:30 of 1:40"])
        XCTAssertEqual(m.groups.map(\.summary), ["10 · Skipped – 0 reps", "Skipped – 0 reps"])
        XCTAssertEqual(m.groups.map(\.isSkipped), [false, true])
        XCTAssertEqual(m.sets.map(\.effort), ["10 reps", "Skipped – 0 reps", "Skipped – 0 reps"])
        XCTAssertEqual(m.timeline.map(\.kind), [.work, .rest, .skipped, .rest, .skipped])
    }

    func testAllSkippedHasNoTiles() {
        let m = model([set(0, 3, reps: 0), set(5, 3, reps: 0)])
        XCTAssertTrue(m.kpis.isEmpty)
        XCTAssertEqual(m.groups.map(\.summary), ["Skipped – 0 reps (2)"])
    }

    // MARK: - Totals and groups

    func testGroupsByExerciseInOrderOfFirstAppearance() {
        let m = model([set(0, 30, reps: 12, "squat", "20"), set(40, 30, reps: 10, "lunge", "21"), set(80, 30, reps: 8, "squat", "20")])
        XCTAssertEqual(m.groups.map { $0.rows.map(\.id) }, [[0, 2], [1]])
        XCTAssertEqual(m.groups[0].rows.map(\.title), ["Set 1", "Set 2"])
        XCTAssertEqual(m.sets.map(\.id), [0, 1, 2])
        XCTAssertEqual(m.title, "3 sets · 30 reps")
    }

    func testUncertainExerciseIsNotMergedWithANamedOne() {
        let m = model([set(0, 30, reps: 5, "squat", nil), set(40, 30, reps: 5, "squat|squat", "20"), set(80, 30, reps: 5, nil, nil)])
        XCTAssertEqual(m.groups.map(\.title), ["Squat", "Squat?", "Unknown exercise"])
    }

    func testHoldsAndMissingReps() {
        let m = model([set(0, 45, "plank", "43"), set(60, 75, reps: 0, "plank", "43")])
        XCTAssertEqual(m.groups[0].summary, "45 s · 1:15")
        XCTAssertEqual(m.title, "2 sets", "no reps recorded: left out, not 0")
        XCTAssertNil(m.sets[0].duration, "the time is already the effort")
    }

    func testRest() {
        let session = StrengthSession(messages: [rest(0, 20), set(20, 30, reps: 5), set(50, 30, reps: 5), rest(80, 10), rest(90, 15)])
        XCTAssertEqual(session.sets.map(\.restAfter), [nil, 25], "rest before the first set follows none; none between the two")
    }

    // MARK: - Weight

    func testWeight() {
        XCTAssertEqual(model([set(0, 30, reps: 12, weight: 16), set(40, 30, reps: 10, weight: 16)]).groups[0].summary, "12 · 10 × 16 kg")
        XCTAssertEqual(model([set(0, 30, reps: 12, weight: 16), set(40, 30, reps: 10, weight: 0)]).groups[0].summary, "12 × 16 kg · 10",
                       "0 is not entered, never 0 kg")
        XCTAssertEqual(model([set(0, 30, reps: 12, weight: 16), set(40, 30, reps: 10, weight: 17.5)]).groups[0].summary,
                       "12 × 16 kg · 10 × 17.5 kg")
        XCTAssertNil(model([set(0, 30, reps: 12, weight: nil)]).sets[0].weight)
    }

    func testWeightInTheUnitItWasEntered() {
        // 35 lb, rounded to 1/16 kg by the file
        XCTAssertEqual(model([set(0, 30, reps: 5, weight: 15.875, unit: "pound")]).sets[0].weight, "35 lb")
        XCTAssertEqual(model([set(0, 30, reps: 5, weight: 16, unit: "kilogram")], system: .imperial).sets[0].weight, "16 kg")
        XCTAssertEqual(model([set(0, 30, reps: 5, weight: 15.875, unit: nil)], system: .imperial).sets[0].weight, "35 lb")
        XCTAssertEqual(model([set(0, 30, reps: 5, weight: 17.5)], locale: fr).sets[0].weight, "17,5 kg")
    }

    // MARK: - Heart rate

    func hr(_ samples: [(Double, Double)]) -> [StrengthSession.HeartRateSample] {
        samples.map { .init(time: start.addingTimeInterval($0.0), bpm: $0.1) }
    }

    func testHeartRateIsWeightedByTime() throws {
        // In 10...20: 100 for 2 s, 120 for 8 s. By hand: (200 + 960) / 10 = 116.
        let found = try XCTUnwrap(StrengthSession.heartRate(hr([(0, 90), (5, 100), (12, 120), (25, 180)]),
                                                            from: start.addingTimeInterval(10), to: start.addingTimeInterval(20)))
        XCTAssertEqual(found.average, 116, accuracy: 1e-9)
        XCTAssertEqual(found.max, 120)
    }

    func testHeartRateMissing() throws {
        let from = start.addingTimeInterval(10), to = start.addingTimeInterval(20)
        XCTAssertNil(StrengthSession.heartRate([], from: from, to: to))
        XCTAssertNil(StrengthSession.heartRate(hr([(10, 0), (15, 0)]), from: from, to: to), "0 is no heart rate")
        XCTAssertNil(StrengthSession.heartRate(hr([(-60, 100)]), from: from, to: to), "too old to still hold")
        let partly = try XCTUnwrap(StrengthSession.heartRate(hr([(10, 0), (15, 130)]), from: from, to: to))
        XCTAssertEqual(partly.average, 130)
    }

    func testHeartRateRangeIsOfTheMaximums() {
        let m = model([set(0, 10, reps: 5), set(20, 10, reps: 5)], hr: hr([(0, 100), (5, 118), (10, 90), (20, 110), (25, 126), (30, 90)]))
        XCTAssertEqual(m.groups[0].heartRate, "118–126")
        XCTAssertEqual(m.sets[0].averageHeartRate, "109")
    }

    // MARK: - Header

    func testHeaderTiles() {
        func number(_ unit: String, _ value: Double) -> GCNumberWithUnit { GCNumberWithUnit(name: unit, andValue: value) }
        func input(_ strength: StrengthSession?) -> ActivityDetailInput {
            var rv = ActivityDetailInput(id: "a", date: start, name: "Gym", location: nil, typeKey: "strength_training",
                                primaryTypeKey: GC_TYPE_FITNESS, typeDisplayName: "Strength", isDay: false, isPacePreferred: false,
                                isSki: false, isSwim: false, isLoadingTrack: false, hasMap: false, distance: nil,
                                duration: number("second", 600), speed: nil, heartRate: number("bpm", 110), elevationGain: nil,
                                power: nil, calories: number("kilocalorie", 80), groups: [], info: [], weather: nil, health: [],
                                laps: [], lapChoiceName: "", lapChoices: [], lapChoiceSelected: 0)
            rv.strength = strength
            return rv
        }
        let builder = ActivityDetailBuilder(system: .metric, locale: en, calendar: .current)
        let with = builder.model(for: input(StrengthSession(messages: [set(0, 90, reps: 12)])))
        XCTAssertEqual(with.header.kpis.map(\.caption), ["Sets", "Reps", "Work time", "Heart Rate"])
        XCTAssertEqual(with.header.kpis[2].value?.text, "1:30 of 10:00")
        XCTAssertNotNil(with.strength)
        let without = builder.model(for: input(nil))
        XCTAssertEqual(without.header.kpis.map(\.caption), ["Duration", "Heart Rate", "Calories"])
        XCTAssertNil(without.strength)
        let skipped = builder.model(for: input(StrengthSession(messages: [set(0, 3, reps: 0)])))
        XCTAssertEqual(skipped.header.kpis.map(\.caption), ["Duration", "Heart Rate", "Calories"])
    }

    // MARK: - Set screen

    func testSetDetailShowsWhatTheFileSays() throws {
        let session = StrengthSession(messages: [set(0, 30, reps: 12, weight: 16), rest(30, 60),
                                                 set(90, 3, reps: 0, "deadlift|deadlift|squat", "0|25")])
        let builder = StrengthBuilder(system: .metric, locale: en)
        let detail = try XCTUnwrap(builder.detail(for: session, index: 1))
        XCTAssertEqual(detail.count, 2)
        XCTAssertEqual(detail.title, "Deadlift or squat")
        XCTAssertEqual(detail.subtitle, "Set 1 · 2 of 2 in the session")
        let recorded = Dictionary(uniqueKeysWithValues: detail.recorded.map { ($0.label, $0.value.text) })
        XCTAssertEqual(recorded["Category"], "deadlift, deadlift, squat")
        XCTAssertEqual(recorded["Exercise number"], "0, 25")
        XCTAssertEqual(recorded["Reps"], "0")
        XCTAssertEqual(recorded["Planned workout"], "No")
        XCTAssertNil(builder.detail(for: session, index: 2))
    }

    func testFocusOnTheAxis() {
        let times = [0.0, 10, 20, 30].map { start.addingTimeInterval($0) }
        func focus(_ from: Double, _ to: Double) -> ClosedRange<Double>? {
            TrackGraphSource.focus(from: start.addingTimeInterval(from), to: start.addingTimeInterval(to), times: times, trackX: [0, 10, 20, 30])
        }
        XCTAssertEqual(focus(5, 25), 5...25)
        XCTAssertEqual(focus(-5, 40), 0...30, "kept within the track")
        XCTAssertNil(focus(40, 50))
    }

    // MARK: - FIT file

    /// A two exercise session, 0 s to 200 s, encoded as a watch does.
    func fitFile(sport: UInt8 = 10, subSport: UInt8 = 20, sets: Bool = true) -> Data {
        let t = UInt32(start.timeIntervalSince1970) - 631_065_600
        var fit = FitEncoder()
        fit.message(0, [(0, .enumeration, [4])])                                    // file_id: activity
        for i in stride(from: UInt32(0), through: 200, by: 5) {                     // record
            fit.message(20, [(253, .uint32, [t + i]), (3, .uint8, [100 + i / 10])])
        }
        if sets {
            func set(_ at: UInt32, _ ms: UInt32, reps: UInt32, weight: UInt32, _ categories: [UInt32], _ numbers: [UInt32]) {
                fit.message(225, [(254, .uint32, [t]), (0, .uint32, [ms]), (3, .uint16, [reps]), (4, .uint16, [weight * 16]),
                                  (5, .uint8, [1]), (6, .uint32, [t + at]), (7, .uint16, categories), (8, .uint16, numbers),
                                  (9, .uint16, [1]), (11, .uint16, [2])])
            }
            func rest(_ at: UInt32, _ ms: UInt32) {
                fit.message(225, [(254, .uint32, [t]), (0, .uint32, [ms]), (5, .uint8, [0]), (6, .uint32, [t + at])])
            }
            set(0, 40_500, reps: 12, weight: 16, [28, 28, 28], [20, 20, 20])        // squat
            rest(40, 60_000)
            // Out of order in the file, as `start_time` is what orders them
            rest(145, 55_000)
            set(100, 45_000, reps: 10, weight: 0, [17], [21])                       // lunge
        }
        fit.message(12, [(0, .enumeration, [UInt32(sport)]), (1, .enumeration, [UInt32(subSport)])]) // sport
        fit.message(18, [(253, .uint32, [t + 200]), (2, .uint32, [t]), (7, .uint32, [200_000]), (8, .uint32, [200_000]), // session
                         (5, .enumeration, [UInt32(sport)]), (6, .enumeration, [UInt32(subSport)])])
        return fit.file()
    }

    func testSetsAreReadFromAFitFile() throws {
        let activity = try XCTUnwrap(GCActivity(withId: "strength", fitFileData: fitFile(), fitFilePath: "a.fit", startTime: nil))
        XCTAssertEqual(activity.activityTypeDetail.key, GCActivity.strengthTypeKey)
        let messages = try XCTUnwrap(activity.strengthSetMessages)
        XCTAssertEqual(messages.map(\.setType), ["active", "rest", "active", "rest"], "in the order of start_time")
        XCTAssertEqual(messages[0].category, "squat|squat|squat")
        XCTAssertEqual(messages[0].categorySubtype, "20|20|20")
        XCTAssertEqual(messages[0].duration, 40.5)
        XCTAssertEqual(messages[0].weight, 16)
        XCTAssertEqual(messages[0].weightUnit, "kilogram")
        XCTAssertEqual(messages[0].workoutStep, 2)
        XCTAssertNil(messages[1].repetitions)
        XCTAssertEqual(messages[2].start, start.addingTimeInterval(100))

        let session = try XCTUnwrap(StrengthSession(activity: activity))
        XCTAssertEqual(session.sets.map(\.exercise), [.named(category: "squat", number: 20), .named(category: "lunge", number: 21)])
        XCTAssertEqual(session.totalReps, 22)
        XCTAssertEqual(session.sets.map(\.restAfter), [60, 55])
        XCTAssertNotNil(session.sets[0].averageHeartRate)
    }

    func testOtherSportsAreNotReadForSets() throws {
        let run = try XCTUnwrap(GCActivity(withId: "run", fitFileData: fitFile(sport: 1, subSport: 0), fitFilePath: "a.fit", startTime: nil))
        XCTAssertNil(run.strengthSetMessages)
        let none = try XCTUnwrap(GCActivity(withId: "none", fitFileData: fitFile(sets: false), fitFilePath: "a.fit", startTime: nil))
        XCTAssertEqual(none.strengthSetMessages, [], "read, and has none")
        XCTAssertNil(StrengthSession(activity: none))
    }

    /// Everything but the sets still comes from the same parsing as before.
    func testSetsDoNotChangeTheRestOfTheImport() throws {
        let with = try XCTUnwrap(GCActivity(withId: "a", fitFileData: fitFile(), fitFilePath: "a.fit", startTime: nil))
        let without = try XCTUnwrap(GCActivity(withId: "a", fitFile: FitFile(data: fitFile()), startTime: nil))
        XCTAssertNil(without.strengthSetMessages)
        XCTAssertEqual(with.summaryData.mapValues { $0.value }, without.summaryData.mapValues { $0.value })
        XCTAssertEqual(with.trackpoints?.map(\.heartRateBpm), without.trackpoints?.map(\.heartRateBpm))
        XCTAssertEqual(with.lapCount(), without.lapCount())
    }

    // MARK: - Storage

    func trackdb(_ name: String) -> FMDatabase {
        RZFileOrganizer.removeEditableFile(name)
        let db = FMDatabase(path: RZFileOrganizer.writeableFilePath(name))
        XCTAssertTrue(db.open())
        return db
    }

    func testSetsAreSavedAndLoaded() throws {
        let db = trackdb("strength_save.db")
        defer { db.close() }
        let activity = try XCTUnwrap(GCActivity(withId: "a", fitFileData: fitFile(), fitFilePath: "a.fit", startTime: nil))
        activity.saveTrackpointsAndLaps(toDb: db)
        let loaded = GCActivity(id: "a")
        loaded.loadTrackPoints(fromDb: db)
        XCTAssertEqual(loaded.strengthSetMessages, activity.strengthSetMessages)
        XCTAssertEqual(loaded.strengthSetMessages?.count, 4)

        // A save by a copy that doesn't have the sets in memory keeps them
        loaded.strengthSetMessages = nil
        loaded.saveTrackpointsAndLaps(toDb: db)
        let again = GCActivity(id: "a")
        again.loadTrackPoints(fromDb: db)
        XCTAssertEqual(again.strengthSetMessages?.count, 4)
    }

    func testNeverReadIsNotTheSameAsNone() throws {
        let db = trackdb("strength_none.db")
        defer { db.close() }
        let run = try XCTUnwrap(GCActivity(withId: "a", fitFileData: fitFile(sport: 1, subSport: 0), fitFilePath: "a.fit", startTime: nil))
        run.saveTrackpointsAndLaps(toDb: db)
        XCTAssertFalse(db.tableExists("gc_sets"))
        let loaded = GCActivity(id: "a")
        loaded.loadTrackPoints(fromDb: db)
        XCTAssertNil(loaded.strengthSetMessages)

        loaded.strengthSetMessages = []
        loaded.saveStrengthSets(toDb: db)
        loaded.loadTrackPoints(fromDb: db)
        XCTAssertEqual(loaded.strengthSetMessages, [])
    }

    /// An activity saved by an older version, its FIT file still on the phone.
    func testSetsOfAnOlderActivityComeFromItsCachedFile() throws {
        let id = "__connectstats__990180"
        let file = "track_cs_990180.fit"
        let db = trackdb("track_\(id).db")
        defer {
            db.close()
            RZFileOrganizer.removeEditableFile("track_\(id).db")
            RZFileOrganizer.removeEditableFile(file)
        }
        let old = try XCTUnwrap(GCActivity(withId: id, fitFile: FitFile(data: fitFile()), startTime: nil))
        old.downloadMethod = .methodConnectStats
        old.trackdb = db
        old.saveTrackpointsAndLaps(toDb: db)
        XCTAssertFalse(old.readStrengthSetsFromCachedFile(), "no file")
        XCTAssertNil(old.strengthSetMessages)

        try fitFile().write(to: URL(fileURLWithPath: RZFileOrganizer.writeableFilePath(file)))
        old.downloadMethod = .methodStrava
        XCTAssertFalse(old.readStrengthSetsFromCachedFile(), "the file's id is of another service")
        old.downloadMethod = .methodConnectStats
        XCTAssertTrue(old.readStrengthSetsFromCachedFile())
        XCTAssertFalse(old.readStrengthSetsFromCachedFile(), "once")
        let loaded = GCActivity(id: id)
        loaded.loadTrackPoints(fromDb: db)
        XCTAssertEqual(loaded.strengthSetMessages?.count, 4)
        XCTAssertGreaterThan(loaded.trackpoints?.count ?? 0, 10, "the track is still there")
    }

    /// The user made it a strength activity, the file is of another sport: read once, not at each opening.
    func testCachedFileOfAnotherSportIsReadOnce() throws {
        let id = "__connectstats__990181"
        let file = "track_cs_990181.fit"
        let db = trackdb("track_\(id).db")
        defer {
            db.close()
            RZFileOrganizer.removeEditableFile("track_\(id).db")
            RZFileOrganizer.removeEditableFile(file)
        }
        let data = fitFile(sport: 1, subSport: 0)
        let activity = try XCTUnwrap(GCActivity(withId: id, fitFileData: data, fitFilePath: "a.fit", startTime: nil))
        activity.changeActivityType(GCActivityType(forKey: GCActivity.strengthTypeKey))
        activity.downloadMethod = .methodConnectStats
        activity.trackdb = db
        activity.saveTrackpointsAndLaps(toDb: db)
        try data.write(to: URL(fileURLWithPath: RZFileOrganizer.writeableFilePath(file)))
        XCTAssertTrue(activity.readStrengthSetsFromCachedFile())
        XCTAssertEqual(activity.strengthSetMessages, [])
        XCTAssertFalse(activity.readStrengthSetsFromCachedFile())
    }

    // MARK: - Real files

    /// The owner's own files, never in the repo: only says whether the reps add up to the total the
    /// watch wrote. `TEST_RUNNER_FITFILEPARSER_PRIVATE_SAMPLES=<folder> xcodebuild test ...`
    func testPrivateSamplesAddUp() throws {
        guard let folder = ProcessInfo.processInfo.environment["FITFILEPARSER_PRIVATE_SAMPLES"] else {
            throw XCTSkip("FITFILEPARSER_PRIVATE_SAMPLES not set")
        }
        let files = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "fit" && $0.lastPathComponent.hasPrefix("strength") }
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let data = try Data(contentsOf: file)
            let activity = try XCTUnwrap(GCActivity(withId: "private", fitFileData: data, fitFilePath: file.path, startTime: nil))
            let session = try XCTUnwrap(StrengthSession(activity: activity))
            let field = FitFile(data: data, parsingType: .generic).messages(forMessageType: FitMessageType.session).first?
                .interpretedField(key: "total_reps")
            let total = try XCTUnwrap(field?.valueUnit?.value ?? field?.value)
            XCTAssertTrue(session.totalReps == Int(total), "the reps don't add up")
        }
    }
}

/// Just enough of the FIT format to write an invented file: one definition per message, little endian.
struct FitEncoder {
    enum Base: UInt8 {
        case enumeration = 0x00, uint8 = 0x02, uint16 = 0x84, uint32 = 0x86
        var size: Int { switch self { case .enumeration, .uint8: return 1; case .uint16: return 2; case .uint32: return 4 } }
    }
    private var body = Data()

    mutating func message(_ number: UInt16, _ fields: [(number: UInt8, base: Base, values: [UInt32])]) {
        body.append(contentsOf: [0x40, 0, 0, UInt8(number & 0xFF), UInt8(number >> 8), UInt8(fields.count)])
        for field in fields {
            body.append(contentsOf: [field.number, UInt8(field.base.size * field.values.count), field.base.rawValue])
        }
        body.append(0)
        for field in fields {
            for value in field.values {
                for i in 0..<field.base.size { body.append(UInt8((value >> (8 * UInt32(i))) & 0xFF)) }
            }
        }
    }

    func file() -> Data {
        var rv = Data([14, 0x10, 0x64, 0x00])
        for i in 0..<4 { rv.append(UInt8((UInt32(body.count) >> (8 * UInt32(i))) & 0xFF)) }
        rv.append(contentsOf: Array(".FIT".utf8))
        append(crc: FitEncoder.crc(rv), to: &rv)
        rv.append(body)
        append(crc: FitEncoder.crc(rv), to: &rv)
        return rv
    }

    private func append(crc: UInt16, to data: inout Data) {
        data.append(contentsOf: [UInt8(crc & 0xFF), UInt8(crc >> 8)])
    }

    static func crc(_ data: Data) -> UInt16 {
        let table: [UInt16] = [0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401,
                               0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400]
        var crc: UInt16 = 0
        for byte in data {
            for nibble in [byte & 0xF, byte >> 4] {
                crc = ((crc >> 4) & 0x0FFF) ^ table[Int(crc & 0xF)] ^ table[Int(nibble)]
            }
        }
        return crc
    }
}
