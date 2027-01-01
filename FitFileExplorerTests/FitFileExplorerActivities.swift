//  MIT License
//
//  Created on 06/01/2019 for FitFileExplorerTests
//
//  Copyright (c) 2019 Brice Rosenzweig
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
import GenericJSON
import FMDB
import RZUtils

@testable import FitFileExplorer

/// Invented activities, in the format of the server's `search` answer
enum ServerFixture {
    static let start = 1_700_000_000

    static func activity(_ n : Int, _ values : [String:Any] = [:], without : [String] = []) -> [String:Any] {
        var rv : [String:Any] = [
            "cs_activity_id": String(1000 + n),
            "summaryId": String(900_000 + n),
            "activityId": 900_000 + n,
            "activityType": "RUNNING",
            "deviceName": "invented watch",
            "startTimeInSeconds": start - n * 86400,
            "startTimeOffsetInSeconds": 3600,
            "durationInSeconds": 3600,
            "distanceInMeters": 10000.0,
            "averageSpeedInMetersPerSecond": 2.5,
            "averageHeartRateInBeatsPerMinute": 140 + n % 10,
            "averageRunCadenceInStepsPerMinute": 170.0,
            "activeKilocalories": 600,
            "totalElevationGainInMeters": 12.5,
            "startingLatitudeInDegree": 0.5,
            "startingLongitudeInDegree": -0.25,
        ]
        rv.merge(values) { $1 }
        without.forEach { rv.removeValue(forKey: $0) }
        return rv
    }

    static func page(_ activities : [[String:Any]], total : Int? = nil, extra : [String:Any] = [:]) -> Data {
        var rv : [String:Any] = [ "activityList": activities ]
        if let total = total {
            rv["paging"] = [ "total": total, "start": 0, "limit": activities.count ]
        }
        rv.merge(extra) { $1 }
        return try! JSONSerialization.data(withJSONObject: rv)
    }

    static func json(_ data : Data) throws -> JSON {
        return try JSONDecoder().decode(JSON.self, from: data)
    }

    static func interpreter(_ activity : [String:Any]) throws -> ConnectStatsSummaryInterpreter {
        let data = try JSONSerialization.data(withJSONObject: activity)
        return ConnectStatsSummaryInterpreter(json: try XCTUnwrap(self.json(data).objectValue))
    }
}

class FitFileExplorerActivities: XCTestCase {

    // MARK: - One activity

    func testNumbersUseTheSharedTable() throws {
        let numbers = try ServerFixture.interpreter(ServerFixture.activity(1)).numbers()

        XCTAssertEqual(numbers["SumDuration"], GCNumberWithUnit(name: "second", andValue: 3600.0))
        XCTAssertEqual(numbers["SumDistance"], GCNumberWithUnit(name: "meter", andValue: 10000.0))
        XCTAssertEqual(numbers["WeightedMeanSpeed"], GCNumberWithUnit(name: "mps", andValue: 2.5))
        XCTAssertEqual(numbers["WeightedMeanHeartRate"], GCNumberWithUnit(name: "bpm", andValue: 141.0))
        XCTAssertEqual(numbers["WeightedMeanRunCadence"], GCNumberWithUnit(name: "doubleStepsPerMinute", andValue: 170.0))
        XCTAssertEqual(numbers["SumEnergy"], GCNumberWithUnit(name: "kilocalorie", andValue: 600.0))
        // 2.5 m/s is 400 s for a km
        let pace = try XCTUnwrap(numbers["WeightedMeanPace"])
        XCTAssertEqual(pace.unit.key, "minperkm")
        XCTAssertEqual(pace.value, 400.0 / 60.0, accuracy: 1.0e-6)
        // ids, times and coordinates aren't numbers to show
        XCTAssertEqual(numbers.count, 8)
    }

    func testZeroIsMissing() throws {
        let numbers = try ServerFixture.interpreter(ServerFixture.activity(1, [
            "averageSpeedInMetersPerSecond": 0.0,
            "averageHeartRateInBeatsPerMinute": 0,
            "totalElevationGainInMeters": 0.0,
        ])).numbers()
        XCTAssertNil(numbers["WeightedMeanSpeed"])
        XCTAssertNil(numbers["WeightedMeanPace"])
        XCTAssertNil(numbers["WeightedMeanHeartRate"])
        XCTAssertEqual(numbers["GainElevation"]?.value, 0.0, "a flat run")
    }

    func testPaceOnlyWhereItIsUsed() throws {
        XCTAssertNil(try ServerFixture.interpreter(ServerFixture.activity(1, [ "activityType": "ROAD_BIKING" ])).numbers()["WeightedMeanPace"])
        XCTAssertNotNil(try ServerFixture.interpreter(ServerFixture.activity(1, [ "activityType": "TRAIL_RUNNING" ])).numbers()["WeightedMeanPace"])
    }

    func testDateIgnoresTheOffset() throws {
        let activity = try XCTUnwrap(ServerFixture.json(ServerFixture.page([ ServerFixture.activity(0, [ "startTimeOffsetInSeconds": -7200 ]) ]))["activityList"]?[0]?.objectValue)
        let found = try XCTUnwrap(Activity(json: activity))
        let start = Date(timeIntervalSince1970: Double(ServerFixture.start))
        XCTAssertEqual(found.time, start)
        XCTAssertEqual(found.dates["startTimeGMT"], start)
        XCTAssertEqual(found.dates["startTimeLocal"], start.addingTimeInterval(-7200.0))
    }

    func testTypes() throws {
        func type(_ name : String) throws -> String {
            return try ServerFixture.interpreter(ServerFixture.activity(1, [ "activityType": name ])).activityType.key
        }
        XCTAssertEqual(try type("RUNNING"), "running")
        XCTAssertEqual(try type("RESORT_SKIING"), "resort_skiing_snowboarding_ws")
        XCTAssertEqual(try type("RESORT_SKIING_SNOWBOARDING_WS"), "resort_skiing_snowboarding_ws", "the name before Garmin changed it")
        XCTAssertEqual(try type("INVENTED_SPORT"), "other")

        let unknown = try ServerFixture.interpreter(ServerFixture.activity(1, [ "activityType": "INVENTED_SPORT" ]))
        XCTAssertNotNil(Activity(json: unknown.json), "not dropped")
        XCTAssertEqual(unknown.labels()["serverActivityType"], "INVENTED_SPORT")
    }

    func testActivityId() throws {
        func id(_ activity : [String:Any]) throws -> String? {
            return try ServerFixture.interpreter(activity).activityId
        }
        XCTAssertEqual(try id(ServerFixture.activity(1, [ "activityId": 21_234_567_890 ])), "21234567890")
        XCTAssertEqual(try id(ServerFixture.activity(1, [ "activityId": "21234567890" ])), "21234567890")
        XCTAssertEqual(try id(ServerFixture.activity(1, without: [ "activityId" ])), "900001", "older summaries only have summaryId")
        XCTAssertNil(try id(ServerFixture.activity(1, without: [ "activityId", "summaryId" ])))
        XCTAssertNil(try id(ServerFixture.activity(1, [ "activityId": "../settings" ])), "it names a file")
    }

    func testLabelsAreOnlyTheKnownOnes() throws {
        let labels = try ServerFixture.interpreter(ServerFixture.activity(1, [
            "parentSummaryId": 900_002,
            "a key); DROP TABLE activities": "text",
        ])).labels()
        XCTAssertEqual(labels, [
            "cs_activity_id": "1001",
            "summaryId": "900001",
            "parentSummaryId": "900002",
            "deviceName": "invented watch",
            "serverActivityType": "RUNNING",
        ])
    }

    // MARK: - The list

    /// Different sports and missing values, so that the columns aren't the same in each
    private func list() throws -> JSON {
        return try ServerFixture.json(ServerFixture.page([
            ServerFixture.activity(1),
            ServerFixture.activity(2, [ "activityType": "ROAD_BIKING", "averageBikeCadenceInRoundsPerMinute": 85.0 ], without: [ "averageRunCadenceInStepsPerMinute" ]),
            ServerFixture.activity(3, [ "activityType": "INVENTED_SPORT" ], without: [ "distanceInMeters", "startingLatitudeInDegree", "startingLongitudeInDegree" ]),
            ServerFixture.activity(4, [ "activityType": "LAP_SWIMMING", "averageSpeedInMetersPerSecond": 1.0 ]),
        ]))
    }

    func testListSaveAndCsv() throws {
        let organizer = try XCTUnwrap(ActivitiesOrganizer(json: self.list()))
        XCTAssertEqual(organizer.count, 4)
        XCTAssertEqual(organizer.load(json: try self.list()).updated, 0, "a second time adds nothing")

        let file = URL(fileURLWithPath: RZFileOrganizer.writeableFilePath("test_saved.json"))
        try organizer.save(url: file)
        XCTAssertEqual(ActivitiesOrganizer(url: file)?.count, organizer.count)

        let csv = organizer.csv()
        XCTAssertEqual(csv.count, organizer.count + 1)
        let sizes = Set(csv.map { $0.split(separator: ",", omittingEmptySubsequences: false).count })
        XCTAssertEqual(sizes.count, 1, "as many columns on each line")
        let columns = csv[0].split(separator: ",").map { String($0) }
        for column in [ "activityId", "SumDistance_meter", "WeightedMeanPace_minperkm", "startTimeGMT", "start_lat" ] {
            XCTAssertTrue(columns.contains(column), "\(column) in \(columns)")
        }

        XCTAssertEqual(organizer.remove(activityIds: [ "900001", "900002" ]), 2)
        XCTAssertEqual(organizer.count, 2)
        XCTAssertEqual(organizer.load(json: try self.list()).updated, 2)
        XCTAssertEqual(organizer.count, 4)
    }

    func testDatabase() throws {
        RZFileOrganizer.removeEditableFile("test_activities.db")
        let path = RZFileOrganizer.writeableFilePath("test_activities.db")
        let db = FMDatabase(path: path)
        db.open()
        let organizer = ActivitiesOrganizer(db: db)
        XCTAssertEqual(organizer.load(json: try self.list()).updated, 4)

        let reloaded = ActivitiesOrganizer(db: db)
        XCTAssertEqual(reloaded.activityList.map { $0.activityId }, organizer.activityList.map { $0.activityId }, "newest first in both")
        for activity in organizer.activityList {
            let other = try XCTUnwrap(reloaded.activity(activityId: activity.activityId))
            XCTAssertEqual(other.time, activity.time)
            XCTAssertEqual(other.labels, activity.labels)
            XCTAssertEqual(other.numbers.count, activity.numbers.count)
            XCTAssertEqual(other.serverActivityId, activity.serverActivityId, "needed to download its file")
        }

        // A value that changes on the server is updated, without a second row
        let changed = try ServerFixture.json(ServerFixture.page([ ServerFixture.activity(1, [ "distanceInMeters": 9000.0 ]) ]))
        XCTAssertEqual(organizer.load(json: changed).updated, 1)
        XCTAssertEqual(organizer.activityList.first { $0.activityId == "900001" }?.numbers["SumDistance"]?.value, 9000.0, "in the list on screen too")
        XCTAssertEqual(organizer.count, 4)
        let again = ActivitiesOrganizer(db: db)
        XCTAssertEqual(again.count, 4)
        XCTAssertEqual(again.activity(activityId: "900001")?.numbers["SumDistance"]?.value, 9000.0)
    }
}
