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

import XCTest
@testable import ConnectStats

/// SettingsModel (issue #124): which rows the modern settings show, and the debug taps.
class GCTestSettingsModel: XCTestCase {

    func rows(_ sections: [SettingsSection]) -> [SettingsRow] {
        sections.flatMap(\.rows)
    }

    func testFullVersion() {
        let sections = SettingsModel.sections(fullVersion: true, testerBuild: false, debugMode: false)
        XCTAssertEqual(sections.map(\.kind), [.accounts, .preferences, .other, .advanced])
        let all = rows(sections)
        XCTAssertTrue(all.contains(.health))
        XCTAssertTrue(all.contains(.filter))
        XCTAssertTrue(all.contains(.modernUI), "the way back to legacy, for everyone")
        XCTAssertFalse(all.contains(.debugMode), "hidden until debug mode is on")
        XCTAssertFalse(all.contains(.log))
        XCTAssertEqual(Set(all).count, all.count, "no row twice")
    }

    func testReducedVersion() {
        let sections = SettingsModel.sections(fullVersion: false, testerBuild: true, debugMode: false)
        XCTAssertEqual(sections.map(\.kind), [.accounts, .preferences, .other])
        XCTAssertEqual(rows(sections), [.services, .profiles, .blog,
                                        .refreshOnStartup, .units, .firstDayOfWeek, .stride,
                                        .help, .bugReport, .includeData, .licences])
    }

    func testDebugModeShowsDebugSectionAndSwitch() {
        let sections = SettingsModel.sections(fullVersion: true, testerBuild: false, debugMode: true)
        XCTAssertEqual(sections.first?.kind, .debug)
        XCTAssertEqual(sections.first?.rows, [.log, .debugActions])
        XCTAssertTrue(rows(sections).contains(.debugMode), "always a way to turn it off")
    }

    func testTesterBuild() {
        let all = rows(SettingsModel.sections(fullVersion: true, testerBuild: true, debugMode: false))
        XCTAssertTrue(all.contains(.modernUI))
        XCTAssertEqual(all.filter { $0 == .modernUI }.count, 1)
        XCTAssertTrue(all.contains(.debugMode))
    }

    /// Every row is a toggle, a choice or a link, never two.
    func testRowKinds() {
        let all = rows(SettingsModel.sections(fullVersion: true, testerBuild: true, debugMode: true))
        for row in all {
            XCTAssertFalse(SettingsModel.toggle(row) != nil && SettingsModel.choice(row) != nil, "\(row)")
        }
        XCTAssertEqual(SettingsModel.choice(.firstDayOfWeek), .firstDay)
        XCTAssertEqual(SettingsModel.toggle(.debugMode), .debugMode)
        XCTAssertNil(SettingsModel.toggle(.services))
    }

    func testEveryRowHasATitle() {
        let all = rows(SettingsModel.sections(fullVersion: true, testerBuild: true, debugMode: true))
        let bundle = Bundle(for: GCModernSettingsBridge.self)
        for row in all {
            let key = SettingsModel.titleKey(row)
            XCTAssertNotEqual(bundle.localizedString(forKey: key, value: nil, table: nil), key, key)
        }
    }

    func testDebugTaps() {
        var counter = DebugTapCounter()
        for _ in 1..<SettingsModel.debugTaps {
            XCTAssertFalse(counter.tap())
        }
        XCTAssertTrue(counter.tap())
        XCTAssertEqual(counter.count, 0, "starts again")
        XCTAssertFalse(counter.tap())
    }
}
