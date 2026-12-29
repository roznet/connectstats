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

/// ServicesModel (issue #124): which rows the modern services screen shows.
class GCTestServicesModel: XCTestCase {

    func testMinimal() {
        let sections = ServicesModel.sections(ServicesFlags())
        XCTAssertEqual(sections.map(\.kind), [.garmin, .strava, .options])
        XCTAssertEqual(sections[0].rows, [.garminDownload, .garminHelp])
        XCTAssertEqual(sections[1].rows, [.stravaDownload, .stravaAccount])
        XCTAssertEqual(sections[2].rows, [.downloadDetails])
    }

    func testSignedInConnectStats() {
        var flags = ServicesFlags()
        flags.connectStatsAccount = true
        let garmin = ServicesModel.sections(flags)[0].rows
        XCTAssertEqual(garmin, [.garminDownload, .notifications, .connectStatsAccount, .garminHelp])
    }

    func testHistoryPermissionRow() {
        var flags = ServicesFlags()
        flags.historyPermission = true
        XCTAssertFalse(ServicesModel.sections(flags)[0].rows.contains(.historyPermission), "only with the ConnectStats account")
        flags.connectStatsAccount = true
        XCTAssertEqual(ServicesModel.sections(flags)[0].rows,
                       [.garminDownload, .notifications, .connectStatsAccount, .historyPermission, .garminHelp])
    }

    func testGarminHealthRow() {
        var flags = ServicesFlags()
        flags.garminHealth = true
        XCTAssertFalse(ServicesModel.sections(flags)[0].rows.contains(.garminHealth), "only with the ConnectStats account")
        flags.connectStatsAccount = true
        XCTAssertTrue(ServicesModel.sections(flags)[0].rows.contains(.garminHealth))
    }

    func testClaudeRows() {
        var flags = ServicesFlags()
        flags.connectClaude = true
        XCTAssertFalse(ServicesModel.sections(flags)[0].rows.contains(.connectClaude), "only with the ConnectStats account")
        flags.claudeLogoutPending = true
        XCTAssertTrue(ServicesModel.sections(flags)[0].rows.contains(.claudeLogoutPending), "the warning stays in every case")
        flags.connectStatsAccount = true
        XCTAssertTrue(ServicesModel.sections(flags)[0].rows.contains(.connectClaude))
    }

    func testDeleteAccountRows() {
        var flags = ServicesFlags()
        flags.deleteAccount = true
        XCTAssertFalse(ServicesModel.sections(flags)[0].rows.contains(.deleteAccount), "only with the ConnectStats account")
        flags.accountDeleted = true
        XCTAssertTrue(ServicesModel.sections(flags)[0].rows.contains(.accountDeleted), "also when signed out, Garmin off")
        flags.connectStatsAccount = true
        XCTAssertEqual(ServicesModel.sections(flags)[0].rows.last, .deleteAccount, "apart from the row that logs out")
    }

    func testDebugRowsNeedDebugMode() {
        var flags = ServicesFlags()
        flags.hasDebugKeys = true
        XCTAssertFalse(ServicesModel.sections(flags)[0].rows.contains(.debugKey))
        flags.debugMode = true
        let garmin = ServicesModel.sections(flags)[0].rows
        XCTAssertTrue(garmin.contains(.connectStatsConfig))
        XCTAssertTrue(garmin.contains(.debugKey))
        flags.hasDebugKeys = false
        XCTAssertFalse(ServicesModel.sections(flags)[0].rows.contains(.debugKey))
    }

    func testGarminCredentials() {
        var flags = ServicesFlags()
        flags.garminCredentials = true
        XCTAssertTrue(ServicesModel.sections(flags)[0].rows.contains(.garminLogin))
    }

    func testHealthKit() {
        var flags = ServicesFlags()
        flags.healthKit = true
        var sections = ServicesModel.sections(flags)
        XCTAssertEqual(sections.map(\.kind), [.garmin, .strava, .healthKit, .options])
        XCTAssertEqual(sections[2].rows, [.healthKitUnsupported])
        flags.healthKitSupported = true
        sections = ServicesModel.sections(flags)
        XCTAssertEqual(sections[2].rows, [.healthKitEnable, .healthKitDaily, .healthKitWorkout, .healthKitSource])
    }

    func testPhotosSectionIsBeforeTheOptions() {
        var flags = ServicesFlags()
        flags.photos = true
        let sections = ServicesModel.sections(flags)
        XCTAssertEqual(sections.map(\.kind), [.garmin, .strava, .photos, .options])
        XCTAssertEqual(sections[2].rows, [.photos])
    }

    func testEveryRowIsHandled() {
        var flags = ServicesFlags()
        flags.photos = true
        flags.debugMode = true
        flags.hasDebugKeys = true
        flags.garminCredentials = true
        flags.connectStatsAccount = true
        flags.historyPermission = true
        flags.garminHealth = true
        flags.connectClaude = true
        flags.claudeLogoutPending = true
        flags.deleteAccount = true
        flags.accountDeleted = true
        flags.healthKit = true
        flags.healthKitSupported = true
        let rows = ServicesModel.sections(flags).flatMap(\.rows)
        let bundle = Bundle(for: GCModernServicesBridge.self)
        XCTAssertEqual(Set(rows).count, rows.count, "no row twice")
        for row in rows {
            let kinds = [ServicesModel.toggle(row) != nil, ServicesModel.choice(row) != nil, ServicesModel.account(row) != nil]
            XCTAssertLessThanOrEqual(kinds.filter { $0 }.count, 1, "\(row) has one kind")
            if ServicesModel.account(row) == nil && row != .garminLogin {
                let key = ServicesModel.titleKey(row)
                XCTAssertNotNil(key, "\(row) has a title")
                if let key {
                    XCTAssertNotEqual(bundle.localizedString(forKey: key, value: nil, table: nil), key, "\(key) is localized")
                }
            }
        }
    }
}
