//  MIT License
//
//  Created on 07/12/2026 for ConnectStats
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

/// Push notification handling: payload routing and the parameters sent with the token.
/// The background import itself is covered by GCTestsParsing (background search in
/// download and process mode with only the summary loaded, as after a cold wake).
class GCTestNotifications: XCTestCase {

    func testActivityIdFromPayload() {
        let service = GCService(gcService.connectStats)
        let expected = service.activityId(fromServiceId: "1234")
        // the server sends a number
        XCTAssertEqual(GCNotificationRouter.activityId(from: ["activity_id": NSNumber(value: 1234)]), expected)
        // tolerate a string
        XCTAssertEqual(GCNotificationRouter.activityId(from: ["activity_id": "1234"]), expected)
        // coalesced push: activity_id is the latest one
        XCTAssertEqual(GCNotificationRouter.activityId(from: ["activity_id": 1234, "activity_ids": [1233, 1234]]), expected)
        XCTAssertNil(GCNotificationRouter.activityId(from: [:]))
        XCTAssertNil(GCNotificationRouter.activityId(from: ["activity_id": ""]))
        XCTAssertNil(GCNotificationRouter.activityId(from: ["aps": ["alert": "x"]]))
    }

    func testRegistrationExtraParameters() {
        let params = GCConnectStatsRequestRegisterNotifications.extraParameters
        XCTAssertTrue(["sandbox", "production"].contains(params["notification_environment"] ?? ""))
        XCTAssertTrue(["metric", "imperial"].contains(params["notification_units"] ?? ""))

        let saved = GCUnit.getGlobalSystem()
        defer { GCUnit.setGlobalSystem(saved) }
        GCUnit.setGlobalSystem(.imperial)
        XCTAssertEqual(GCConnectStatsRequestRegisterNotifications.extraParameters["notification_units"], "imperial")
        GCUnit.setGlobalSystem(.metric)
        XCTAssertEqual(GCConnectStatsRequestRegisterNotifications.extraParameters["notification_units"], "metric")
    }
}
