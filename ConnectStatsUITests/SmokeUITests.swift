//  MIT License
//
//  Created on 10/12/2026 for ConnectStatsUITests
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

/// Smoke journeys through the modern UI on the showcase fixture. Every step is a hard
/// assertion. iPad keeps the legacy stats, calendar and settings until its own pass (#124),
/// so those journeys run on iPhone only.
final class SmokeUITests: ConnectStatsUITestCase {

    @MainActor
    func testListShowsTheFixture() {
        let app = launchFixtureApp()
        waitForList(app)
        waitFor(app, "weekSummaryCard", "the \"this week\" card should show the fixture's week")
        XCTAssertGreaterThan(elements(app, prefix: "activityCard-").count, 3, "several activities should be listed")
    }

    @MainActor
    func testDetailMapGraphAndLaps() {
        let app = launchFixtureApp()
        openNewestActivity(app)
        waitFor(app, "detailMap", "the newest activity has a track: its map should show")

        element(app, "detailChartOpen").tap()
        waitFor(app, "trackGraph", "the chart card should open the track graph")
        goBack(app)

        let detail = element(app, "activityDetail")
        XCTAssertTrue(detail.waitForExistence(timeout: Self.uiTimeout), "back to the detail")
        let lap = element(app, "lapRow-1")
        scroll(detail, to: lap)
        XCTAssertTrue(lap.waitForExistence(timeout: Self.uiTimeout), "the laps should be listed")
        lap.tap()
        waitFor(app, "trackGraph", "a lap should open the lap screen")
    }

    @MainActor
    func testFullMap() {
        let app = launchFixtureApp()
        openNewestActivity(app)
        tap(app, element(app, "detailMap"), until: "fullMap", "the map card should open the full map")
    }

    @MainActor
    func testStats() throws {
        try XCTSkipIf(isPad, "iPad keeps the legacy stats until #124")
        let app = launchFixtureApp()
        waitForList(app)
        select(app, tab: "stats")
        waitFor(app, "statsScreen", "the modern stats should show")
    }

    @MainActor
    func testCalendar() throws {
        try XCTSkipIf(isPad, "iPad keeps the legacy calendar until #124")
        let app = launchFixtureApp()
        waitForList(app)
        select(app, tab: "calendar")
        waitFor(app, "calendarScreen", "the modern calendar should show")
    }

    @MainActor
    func testSettings() throws {
        try XCTSkipIf(isPad, "iPad keeps the legacy settings until #124")
        let app = launchFixtureApp()
        waitForList(app)
        select(app, tab: "settings")
        waitFor(app, "settingsScreen", "the modern settings should show")
    }
}
