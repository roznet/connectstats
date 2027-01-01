//
//  GCTestActivityFitFile.swift
//  GarminConnect
//
//  Created by Brice Rosenzweig on 01/01/2017.
//  Copyright © 2017 Brice Rosenzweig. All rights reserved.
//

import XCTest
@testable import ConnectStats
import FitFileParser


class GCTestActivityFitFile: XCTestCase {
    
    override func setUp() {
        super.setUp()
        // Put setup code here. This method is called before the invocation of each test method in the class.
    }
    
    override func tearDown() {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
        super.tearDown()
    }
    
    func testParseFitAndMerge() {
        
        // 10834...: ski activity merge cadence
        // 24772...: run activity merge power
        let testActivityIds = [  "2477200414", "1083407258"]
        for activityId in testActivityIds {
            
            let url = URL(fileURLWithPath: RZFileOrganizer.bundleFilePath("activity_\(activityId).fit", for: type(of: self)))

            if 
                let fitFile = FitFile(file: url){
                
                let activity = GCActivity(withId: activityId, fitFile: fitFile, startTime: Date())
                if let reload = GCGarminRequestActivityReload.test(forActivity: activityId, withFilesIn:RZFileOrganizer.bundleFilePath(nil, for: type(of: self)) ){
                    reload.updateSummaryData(from: activity)
                    reload.updateTrackpoints(from: activity)
                }
                
            }
            
        }
    
    }
    
    func testParseFitMultiSportSummaryFirstMethod() {
        let url = URL(fileURLWithPath: RZFileOrganizer.bundleFilePath("ExampleSummaryFirst.fit", for: type(of: self)))
        let activityId = "example"
        if
            let fitFile = FitFile(file: url){
            let messages = fitFile.messages(forMessageType: FitMessageType.session)
            var activities : [GCActivity] = []
            for message in messages {
                if let messageStart = message.interpretedField(key: "start_time")?.time,
                   let activity = GCActivity(withId: activityId, fitFile: fitFile, startTime: messageStart){
                    activities.append(activity)
                }
            }
            XCTAssertEqual(activities.count, messages.count)
            var lastEndTime : Date? = nil
            for activity in activities {
                if let shouldBeAfter = lastEndTime {
                    // Adding a Tolerance of 1 sec as one of the transition elapsed time is of by 0.1 sec or so.
                    XCTAssertGreaterThanOrEqual(activity.startTime, shouldBeAfter.addingTimeInterval(TimeInterval(-1.0)))
                }
                if let points = activity.trackpoints {
                    let laps = activity.lapCount()
                    XCTAssertGreaterThan(points.count, 0)
                    XCTAssertGreaterThan(laps, 0)
                }else{
                    XCTAssertTrue(false)
                }
                lastEndTime = activity.endTime
            }
        }
        print("finished")
    }
    
    /// The whole of a multisport file is the sum of its sessions. Its first session was missing from the
    /// duration, and the distance was the one of the last session less the one of the first
    func testMultiSportTotals() throws {
        for name in ["ExampleSummaryFirst.fit", "track_cs_1451.fit"] {
            let fitFile = try XCTUnwrap(FitFile(file: URL(fileURLWithPath: RZFileOrganizer.bundleFilePath(name, for: type(of: self)))))
            let sessions = fitFile.messages(forMessageType: FitMessageType.session)
            XCTAssertGreaterThan(sessions.count, 1, name)
            let activity = try XCTUnwrap(GCActivity(withId: "multi", fitFile: fitFile, startTime: nil))

            func total(_ field: String) -> Double {
                return sessions.compactMap { $0.interpretedField(key: field)?.numberWithUnit?.value }.reduce(0.0, +)
            }
            func summary(_ key: String, _ unit: GCUnit) throws -> Double {
                let field = try XCTUnwrap(GCField(forKey: key, andActivityType: activity.activityType))
                return try XCTUnwrap(activity.numberWithUnit(for: field), "\(name) \(key)").convert(to: unit).value
            }
            XCTAssertEqual(try summary("SumDistance", GCUnit.meter()), total("total_distance"), accuracy: 1.0, name)
            XCTAssertEqual(try summary("SumDuration", GCUnit.second()), total("total_elapsed_time"), accuracy: 1.0, name)
        }
    }

    // MARK: - Totals saved before #244

    private static let triathlon = "__connectstats__1451"
    private static let leg = "__connectstats__1452"

    /// A db of before migration 16 with the triathlon of `track_cs_1451.fit`, saved with wrong totals, and a leg.
    /// Upgraded when it is returned
    private func dbWithWrongTotals() throws -> FMDatabase {
        let db = FMDatabase(path: nil)
        db.open()
        GCActivitiesOrganizer.ensureDbStructure(db)
        for id in [Self.triathlon, Self.leg] {
            let activity = GCActivity(id: id)
            activity.changeActivityType(GCActivityType.multisport())
            activity.activityName = id
            activity.location = ""
            activity.date = Date(timeIntervalSince1970: id == Self.leg ? 1_500_000_100 : 1_500_000_000)
            activity.downloadMethod = .methodConnectStats
            let wrong = [("SumDistance", GCNumberWithUnit(GCUnit.meter(), andValue: 5500)), ("SumDuration", GCNumberWithUnit(GCUnit.second(), andValue: 100))]
            activity.mergeSummaryData(Dictionary(uniqueKeysWithValues: try wrong.map {
                let field = try XCTUnwrap(GCField(forKey: $0.0, andActivityType: activity.activityType))
                return (field, GCActivitySummaryValue(for: field, value: $0.1))
            }))
            if id == Self.leg {
                activity.parentId = Self.triathlon
            }
            activity.save(toDb: db)
        }
        XCTAssertEqual(pending(db), [], "a fresh db has nothing to recompute")
        db.executeStatements("DROP TABLE gc_activities_recompute_multisport; DELETE FROM gc_version WHERE version >= 16")
        GCActivitiesOrganizer.ensureDbStructure(db)
        XCTAssertEqual(Set(pending(db)), [Self.triathlon, Self.leg])
        return db
    }

    private func pending(_ db: FMDatabase) -> [String] {
        return GCActivity.activityIds(withMultisportTotalsPendingIn: db) ?? []
    }

    private func bundledTriathlon() -> String {
        return RZFileOrganizer.bundleFilePath("track_cs_1451.fit", for: type(of: self))
    }

    /// Distance in km and duration in seconds, read from the db
    private func savedTotals(_ id: String, _ db: FMDatabase) throws -> [Double] {
        let activity = try XCTUnwrap(GCActivitiesOrganizer(testModeWithDb: db).activity(forId: id))
        return try [("SumDistance", GCUnit.meter(), 1000.0), ("SumDuration", GCUnit.second(), 1.0)].map {
            let field = try XCTUnwrap(GCField(forKey: $0.0, andActivityType: activity.activityType))
            let attribute = try XCTUnwrap(activity.numberWithUnit(for: field)).convert(to: $0.1).value
            let summary = try XCTUnwrap(activity.summaryData[field]?.numberWithUnit).convert(to: $0.1).value
            XCTAssertEqual(attribute, summary, accuracy: 1.0, "\($0.0): the list and the details agree")
            return summary / $0.2
        }
    }

    private func expectedTotals() throws -> [Double] {
        let sessions = FitFile(data: try Data(contentsOf: URL(fileURLWithPath: bundledTriathlon()))).messages(forMessageType: FitMessageType.session)
        return [("total_distance", 1000.0), ("total_elapsed_time", 1.0)].map { field in
            sessions.compactMap { $0.interpretedField(key: field.0)?.numberWithUnit?.value }.reduce(0.0, +) / field.1
        }
    }

    private func assertTotals(_ totals: [Double], _ expected: [Double], line: UInt = #line) {
        XCTAssertEqual(totals[0], expected[0], accuracy: 0.01, "distance", line: line)
        XCTAssertEqual(totals[1], expected[1], accuracy: 1.0, "duration", line: line)
    }

    func testRecomputeMultisportTotalsFromFileOnPhone() throws {
        let db = try dbWithWrongTotals()
        defer { db.close() }
        let file = RZFileOrganizer.writeableFilePath("track_cs_1451.fit")
        RZFileOrganizer.removeEditableFile("track_cs_1451.fit")
        try FileManager.default.copyItem(atPath: bundledTriathlon(), toPath: file)
        defer { RZFileOrganizer.removeEditableFile("track_cs_1451.fit") }

        let organizer = GCActivitiesOrganizer(testModeWithDb: db)
        let activity = try XCTUnwrap(organizer.activity(forId: Self.triathlon))
        activity.garminSwimAlgorithm = true
        let worker = DispatchQueue(label: "multisport")
        organizer.recomputeMultisportTotals(worker: worker) { XCTFail("no download needed for \($0)") }
        // One step for each of the two activities, and the last one
        for _ in 0..<3 { worker.sync { } }

        XCTAssertTrue(activity.garminSwimAlgorithm)
        assertTotals(try savedTotals(Self.triathlon, db), try expectedTotals())
        assertTotals(try savedTotals(Self.leg, db), [5.5, 100])
        XCTAssertEqual(pending(db), [], "done once")
        GCActivitiesOrganizer.ensureDbStructure(db)
        XCTAssertEqual(pending(db), [], "the next launch queues nothing")
    }

    func testRecomputeMultisportTotalsWithoutFile() throws {
        let db = try dbWithWrongTotals()
        defer { db.close() }
        RZFileOrganizer.removeEditableFile("track_cs_1451.fit")

        let organizer = GCActivitiesOrganizer(testModeWithDb: db)
        var asked: [GCActivity] = []
        organizer.recomputeMultisportTotals(worker: nil) { asked.append($0) }
        XCTAssertEqual(asked.map(\.activityId), [Self.triathlon])
        assertTotals(try savedTotals(Self.triathlon, db), [5.5, 100])
        XCTAssertEqual(pending(db), [Self.triathlon], "offline: again at the next launch")

        // The file arrives
        let activity = try XCTUnwrap(asked.first)
        GCConnectStatsRequestFitFile.test(for: activity, withFilesIn: bundledTriathlon())
        defer { activity.clearTrackdb() }
        assertTotals(try savedTotals(Self.triathlon, db), try expectedTotals())
        XCTAssertEqual(pending(db), [])
    }

    func testParseFitSwimAndMultiSport() {
        
        RZFileOrganizer.removeEditableFile("multisport.db")
        
        let db = FMDatabase(path: RZFileOrganizer.writeableFilePath("multisport.db"))
        db.open()
        GCActivitiesOrganizer.ensureDbStructure(db)
        let organizer : GCActivitiesOrganizer = GCActivitiesOrganizer(testModeWithDb: db)
        
        let testActivityIds = [  "1525", "1451"]
        for activityId in testActivityIds {
            
            GCConnectStatsRequestSearch.test(for: organizer, withFilesInPath: RZFileOrganizer.bundleFilePath("last_cs_search_\(activityId).json", for: type(of: self)))
            
            let url = URL(fileURLWithPath: RZFileOrganizer.bundleFilePath("track_cs_\(activityId).fit", for: type(of: self)))
            
            if
                let fitFile = FitFile(file: url){
                let messages = fitFile.messages(forMessageType: FitMessageType.session)
                var activities : [GCActivity] = []
                for message in messages {
                    if let messageStart = message.interpretedField(key: "start_time")?.time,
                       let activity = GCActivity(withId: activityId, fitFile: fitFile, startTime: messageStart){
                        activities.append(activity)
                        var downloaded : GCActivity? = nil
                        for act in organizer.activities {
                            if act.date == messageStart && act.activityType == activity.activityType{
                                downloaded = act
                                break
                            }
                        }
                        XCTAssertNotNil(downloaded)
                        if  let downloaded = downloaded {
                            
                            XCTAssertEqual(downloaded.summaryFieldValue(inStoreUnit: gcFieldFlag.sumDistance),
                                           activity.summaryFieldValue(inStoreUnit: gcFieldFlag.sumDistance), accuracy: 1.0)
                        }
                    }
                }
                if messages.count > 1{
                    // Multi sport test for the whole one.
                    if let activity = GCActivity(withId: activityId, fitFile: fitFile, startTime: nil){
                        activities.append(activity)
                        let service = GCService(gcService.connectStats)
                        if let serviceId = service?.activityId(fromServiceId: activityId) {
                            XCTAssertNotNil(organizer.activity(forId: serviceId))
                        }
                        // we don't check value as they don't tie out for multi sport, not
                        // sure how they get aggregated/summed in the garmin api...
                    }
                }
            }
        }
    }

    /// Swolf, strokes per length and lengths come from the FIT session and laps
    /// (FitFileParser 2.x decodes avg_swolf and avg_strokes_per_length): a ConnectStats
    /// server swim has no other source for them.
    func testSwimSummaryFieldsFromFit() throws {
        let url = URL(fileURLWithPath: RZFileOrganizer.bundleFilePath("track_cs_1525.fit", for: type(of: self)))
        let fitFile = try XCTUnwrap(FitFile(file: url))
        let activity = try XCTUnwrap(GCActivity(withId: "1525", fitFile: fitFile, startTime: nil))
        func value(_ key: String) -> Double? {
            GCField(forKey: key, andActivityType: activity.activityType).flatMap { activity.numberWithUnit(for: $0)?.value }
        }
        // Session: 693 strokes over 60 lengths of 25 m in 1925 s.
        XCTAssertEqual(try XCTUnwrap(value("WeightedMeanSwolf")), 44, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(value("WeightedMeanStrokes")), 11.6, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(value("SumNumLengths")), 60, accuracy: 0.01)

        let lap = try XCTUnwrap(activity.laps()?.first)
        let lengths = try XCTUnwrap(GCField(forKey: "SumNumLengths", andActivityType: GC_TYPE_SWIMMING))
        XCTAssertEqual(try XCTUnwrap(lap.numberWithUnit(for: lengths, in: activity)?.value), 60, accuracy: 0.01)
    }
}
