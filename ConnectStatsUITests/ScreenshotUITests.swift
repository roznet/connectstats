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

/// The App Store screenshots of the modern UI, from the showcase fixture.
///
/// Runs only when asked: `scripts/ios_screenshots.py` sets `TEST_RUNNER_CS_SCREENSHOTS=1`
/// and collects the attachments named `NN-screen` from the result bundle. Every capture is
/// a hard assertion: a store set missing a screen must fail, not ship short.
///
/// iPhone: 01 list, 02 detail, 03 track graph, 04 full map, 05 stats, 06 calendar.
/// iPad (landscape, the iPad app is landscape only): 01 list and detail side by side, then
/// 03 to 06 as on iPhone. Keep `EXPECTED` and `IPAD_SKIPS` in the script in step.
final class ScreenshotUITests: ConnectStatsUITestCase {

    /// Let charts finish drawing before a capture.
    static let renderSettle: UInt32 = 3
    /// Map tiles come from the network; give them longer.
    static let mapSettle: UInt32 = 6

    @MainActor
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CS_SCREENSHOTS"] == "1",
                          "screenshots run only from scripts/ios_screenshots.py")
        try super.setUpWithError()
    }

    @MainActor
    func testCaptureStoreScreenshots() throws {
        let app = launchFixtureApp()
        waitForList(app)
        waitFor(app, "weekSummaryCard", "the \"this week\" card should show")

        if isPad {
            openNewestActivity(app)
            waitFor(app, "detailMap", "the newest activity's map should show")
            capture(app, "01-list", settle: Self.mapSettle)
        } else {
            capture(app, "01-list")
            openNewestActivity(app)
            waitFor(app, "detailMap", "the newest activity's map should show")
            capture(app, "02-detail", settle: Self.mapSettle)
        }

        element(app, "detailChartOpen").tap()
        waitFor(app, "trackGraph", "the track graph should open")
        capture(app, "03-graph")
        goBack(app)

        tap(app, element(app, "detailMap"), until: "fullMap", "the full map should open")
        capture(app, "04-map", settle: Self.mapSettle)

        goBack(app)
        select(app, tab: "stats")
        waitFor(app, "statsScreen", "the stats should show")
        capture(app, "05-stats")

        select(app, tab: "calendar")
        waitFor(app, "calendarScreen", "the calendar should show")
        if isPad {
            // The calendar opens in the list column: show today's activity beside it, not
            // the stats left over from 05.
            let card = element(app, "calendarScreen").descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH %@", "activityCard-")).firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: Self.uiTimeout), "the calendar should list today's activity")
            card.tap()
            waitFor(app, "detailMap", "the activity's detail should show beside the calendar")
            capture(app, "06-calendar", settle: Self.mapSettle)
        } else {
            capture(app, "06-calendar")
        }
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String, settle: UInt32 = renderSettle) {
        sleep(settle)
        attachScreenshot(app, name)
    }
}
