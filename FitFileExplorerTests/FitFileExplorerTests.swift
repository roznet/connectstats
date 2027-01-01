//
//  FitFileExplorerTests.swift
//  FitFileExplorerTests
//
//  Created by Brice Rosenzweig on 08/11/2016.
//  Copyright © 2016 Brice Rosenzweig. All rights reserved.
//

import XCTest
@testable import FitFileExplorer
import FitFileParser


class FitFileExplorerTests: XCTestCase {
    
    override func setUp() {
        super.setUp()
        // Put setup code here. This method is called before the invocation of each test method in the class.
    }
    
    override func tearDown() {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
        super.tearDown()
    }
    
    func testFastFitFile() {
        let filenames = [ "activity_1378220136.fit", "activity_1382772474.fit" ]
        
        for filename in filenames {
            if
                let fastfit = FitFile(file: URL(fileURLWithPath: RZFileOrganizer.bundleFilePath(filename, for: type(of:self)))) {
                let fasttypes = fastfit.messageTypes
                XCTAssertNotNil(fasttypes)
                
                let records = fastfit.messages(forMessageType: FitMessageType.record)
                if  records.count > 0 {
                    let csv = fastfit.csv(messageType: FitMessageType.record)
                    XCTAssertEqual(csv.count, records.count+1)
                    
                    var size : Int? = nil
                    var counter : Int = 0
                    for line in csv {
                        let elements = line.split(separator: ",", maxSplits: Int.max, omittingEmptySubsequences: false)
                        if size == nil {
                            size = elements.count
                        }else{
                            XCTAssertEqual(size, elements.count, "line \(counter)")
                        }
                        counter+=1                    }
                }
            }
        }
    }
       
    private func fitFile(_ name : String) throws -> FitFile {
        return try XCTUnwrap(FitFile(file: URL(fileURLWithPath: RZFileOrganizer.bundleFilePath(name, for: type(of:self)))))
    }

    private func value(_ message : FitMessage, _ field : String) throws -> Double {
        return try XCTUnwrap(message.interpretedField(key: field)?.numberWithUnit, field).value
    }

    // MARK: - Statistics

    /// A session and the statistics of its laps are the same numbers: one lap, several, and all the file
    func testLapStatisticsGiveTheSession() throws {
        for name in [ "activity_2545022458.fit", "activity_1382772474.fit", "activity_2944936628.fit" ] {
            let file = try self.fitFile(name)
            let interp = FITFitFileInterpret(fitFile: file)
            let session = try XCTUnwrap(file.messages(forMessageType: .session).first)
            let laps = file.messages(forMessageType: .lap)
            let interval = (from: try XCTUnwrap(session.time(field: "start_time")), to: try XCTUnwrap(session.time(field: "timestamp")))

            for stats in [ interp.statsForMessage(messageType: .lap, interval: interval), interp.statsForMessage(messageType: .lap, interval: nil) ] {
                for field in [ "total_distance", "total_elapsed_time", "total_timer_time" ] {
                    let stat = try XCTUnwrap(stats[field], "\(name) \(field)")
                    XCTAssertEqual(Int(stat.count), laps.count, "\(name) \(field)")
                    XCTAssertEqual(try XCTUnwrap(stat.value(stats: .total, field: field)).value, try self.value(session, field), accuracy: 1.0, "\(name) \(field)")
                }
                // distance by time, not the mean of the laps
                XCTAssertEqual(try XCTUnwrap(stats["avg_speed"]?.value(stats: .avg, field: "avg_speed")).value, try self.value(session, "avg_speed"), accuracy: 0.01, name)
            }
        }
    }

    /// The records of each lap: its distance, and together the one of the session
    func testRecordStatisticsOfLaps() throws {
        let file = try self.fitFile("activity_2944936628.fit")
        let interp = FITFitFileInterpret(fitFile: file)
        var total = 0.0
        let laps = file.messages(forMessageType: .lap)
        for (index,lap) in laps.enumerated() {
            let interval = (from: try XCTUnwrap(lap.time(field: "start_time")), to: try XCTUnwrap(lap.time(field: "timestamp")))
            let stats = interp.statsForMessage(messageType: .record, interval: interval)
            let distance = try XCTUnwrap(stats["distance"]?.value(stats: .total, field: "total_distance")).value
            XCTAssertEqual(distance, try self.value(lap, "total_distance"), accuracy: 15.0, "lap \(index)")
            total += distance
            // Only itself, not the one that ends where it starts
            XCTAssertEqual(interp.statsForMessage(messageType: .lap, interval: interval)["total_distance"]?.count, 1, "lap \(index)")
        }
        XCTAssertEqual(total, try self.value(XCTUnwrap(file.messages(forMessageType: .session).first), "total_distance"), accuracy: 60.0)
    }

    // MARK: - Order and CSV

    /// The same at each launch: dates, positions, names, then numbers, each by name
    func testFieldOrder() throws {
        let file = try self.fitFile("activity_2944936628.fit")
        let keys = file.orderedFieldKeys(messageType: .record)
        XCTAssertEqual(Array(keys.prefix(2)), [ "timestamp", "position" ])
        XCTAssertEqual(Array(keys.dropFirst(2)), keys.dropFirst(2).sorted())
        let context = FITSelectionContext(fitFile: file)
        XCTAssertEqual(context.availableNumberFields(), context.availableNumberFields().sorted())
        XCTAssertEqual(context.selectedYField, context.availableNumberFields().first)
    }

    func testCsvValues() {
        XCTAssertEqual(FitFieldValue(withName: "5 x \"fast\", easy").csvValues(), [ "\"5 x \"\"fast\"\", easy\"" ])
        XCTAssertEqual(FitFieldValue.csvText("activity.fit"), "activity.fit")
        XCTAssertEqual(FitFieldValue.csvText("a,b.fit"), "\"a,b.fit\"")

        let number = FitFieldValue(withValue: 1.5, andUnit: "kilometer")
        let name = FitFieldValue(withName: "unknown")
        let position = FitFieldValue(latitude: 51.5, longitude: -0.25)
        XCTAssertEqual(number.csvValues(ref: FitFieldValue(withValue: 1.0, andUnit: "m")), [ "1500.0" ])
        XCTAssertEqual(position.csvValues(ref: position), [ "51.5", "-0.25" ])
        // As many values as the column has, whatever is in the message
        for ref in [ number, name, position ] {
            for value in [ number, name, position ] {
                XCTAssertEqual(value.csvValues(ref: ref).count, ref.csvColumns(col: "field").count)
            }
        }
    }

    // MARK: - Selection

    /// Another message with the same field: the map and the graph follow this notification
    func testSelectingAnotherMessageIsNotified() throws {
        let context = FITSelectionContext(fitFile: try self.fitFile("activity_2944936628.fit"))
        context.selectMessageField(field: "heart_rate", atIndex: 1)
        let notified = expectation(forNotification: FITSelectionContext.kFITNotificationMessageSelectionChanged, object: context)
        context.selectMessageField(field: "heart_rate", atIndex: 100)
        wait(for: [ notified ], timeout: 1.0)
        XCTAssertEqual(context.messageIndex, 100)
    }

    func testPerformanceParseFiles() {
        // This is an example of a performance test case.
        
        //let filenames = [ "activity_1378220136.fit", "activity_1382772474.fit", "activity_2477200414.fit", "activity_2944936628.fit" ]
        let filenames = [ "activity_1378220136.fit",
                          "activity_1382772474.fit",
                          "activity_2477200414.fit",
                          //"activity_2944936628.fit",
                          "activity_2545022458.fit"
        ]
        let datas = filenames.map {
            try? Data(contentsOf: URL(fileURLWithPath: RZFileOrganizer.bundleFilePath($0, for: type(of:self))))
        }
        
        self.measure {
            for data in datas{
                if let data = data {
                    let fastfit = FitFile(data: data)
                    let records = fastfit.messages(forMessageType: FitMessageType.record)
                    XCTAssertGreaterThan(records.count, 0)
                }else{
                    XCTAssertTrue(false)
                }
            }
            
            if let one = datas.first, let data = one {
                let fastfit = FitFile(data: data)
                let records = fastfit.messages(forMessageType: FitMessageType.record)
                let interp = records.map {
                    $0.interpretedFields()
                }
                XCTAssertGreaterThan(interp.count, 0)
            }else{
                XCTAssertTrue(false)
            }

        }
    }
    
}
