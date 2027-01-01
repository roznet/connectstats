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
