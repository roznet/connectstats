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
import UIKit

/// Shared base of the UI tests (issue #152, `designs/ui-testing.md`).
///
/// The app is launched in fixture mode (`CS_UITEST=1`, `CS_FIXTURE=<host path>`): a Debug
/// build replaces its data with `fixtures/showcase` (an invented athlete, see
/// `ShowcaseFixtureGenerator`), shows the modern UI, and makes no service call. Elements are
/// found by `accessibilityIdentifier`, never by visible text, so the tests survive wording
/// and language changes.
class ConnectStatsUITestCase: XCTestCase {

    /// The fixture on the Mac. A simulator app can read the host's files, so nothing is
    /// copied into the app bundle.
    static let fixture = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("fixtures/showcase", isDirectory: true)

    /// Invented Garmin nights, for the tests that ask for them (`CS_HEALTH`).
    static let healthFixture = fixture.deletingLastPathComponent().appendingPathComponent("health/nights.json")

    /// How long to wait for something that should appear. `waitForExistence` returns as soon
    /// as it exists, so a long value only costs a test that was going to fail anyway.
    static let uiTimeout: TimeInterval = 20

    var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    @MainActor
    override func setUpWithError() throws {
        continueAfterFailure = false
        // The simulator keeps its last orientation: pin it. Landscape on iPad, as the App Store
        // screenshots; `testIPadPortraitAndRotation` covers portrait.
        XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
    }

    /// Launch on the showcase fixture: English (UK) with the fixture's metric units, in the
    /// fixture's time zone so activities keep their time of day.
    @MainActor
    func launchFixtureApp(environment: [String: String] = [:], arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["CS_UITEST"] = "1"
        app.launchEnvironment["CS_FIXTURE"] = Self.fixture.path
        app.launchEnvironment["TZ"] = "Australia/Sydney"
        // The stats remember the period in the user defaults, which the fixture doesn't replace:
        // every launch starts on weeks, whatever an earlier test chose.
        app.launchArguments += ["-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB",
                                "-net.ro-z.connectstats.modern.statsPeriod", "week"] + arguments
        for (key, value) in environment {
            app.launchEnvironment[key] = value
        }
        app.launch()
        return app
    }

    // MARK: - Finding things

    @MainActor
    func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @MainActor
    func elements(_ app: XCUIApplication, prefix: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    }

    @MainActor
    func waitFor(_ app: XCUIApplication, _ identifier: String, _ what: String,
                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element(app, identifier).waitForExistence(timeout: Self.uiTimeout), what, file: file, line: line)
    }

    // MARK: - Navigation

    /// The list is on screen with the fixture loaded. Returns the newest activity's card.
    @MainActor
    @discardableResult
    func waitForList(_ app: XCUIApplication) -> XCUIElement {
        let card = elements(app, prefix: "activityCard-").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: Self.uiTimeout), "the fixture's activities should be listed")
        return card
    }

    /// Open the newest activity (the fixture's long run, today) and wait for its detail.
    @MainActor
    func openNewestActivity(_ app: XCUIApplication) {
        waitForList(app).tap()
        waitFor(app, "activityDetail", "tapping an activity should show its detail")
    }

    /// A tab: `activities`, `stats`, `calendar`, `settings`, and `details` on iPhone only. Found by
    /// its identifier `tab.<name>`, or by its English title: the tab bar at the top of an iPad
    /// window is drawn by the system, and may not carry the identifiers.
    @MainActor
    func select(_ app: XCUIApplication, tab: String) {
        let titles = ["activities": "Activities", "details": "Details", "stats": "Stats",
                      "calendar": "Calendar", "settings": "Config"]
        let named = app.buttons["tab.\(tab)"].firstMatch
        if isPad, !named.waitForExistence(timeout: 5), let title = titles[tab] {
            let titled = app.tabBars.buttons[title].firstMatch
            XCTAssertTrue(titled.waitForExistence(timeout: Self.uiTimeout), "the \(title) tab should be available")
            titled.tap()
            return
        }
        XCTAssertTrue(named.waitForExistence(timeout: Self.uiTimeout), "tab.\(tab) should be available")
        named.tap()
    }

    /// Tap `element` until `identifier` appears. The map card needs this: a tap while
    /// MapKit is still loading tiles can be swallowed by the map view.
    @MainActor
    func tap(_ app: XCUIApplication, _ element: XCUIElement, until identifier: String, _ what: String,
             attempts: Int = 3, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: Self.uiTimeout), "\(what): nothing to tap", file: file, line: line)
        let target = self.element(app, identifier)
        for _ in 0..<attempts {
            element.tap()
            if target.waitForExistence(timeout: 5) { return }
        }
        XCTFail(what, file: file, line: line)
    }

    /// Back from a pushed screen. On iPad the list and the activity each have a navigation bar, and
    /// the journeys push over the activity, the last one: take its back button.
    @MainActor
    func goBack(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let backs = app.navigationBars.buttons.matching(identifier: "BackButton")
        XCTAssertTrue(backs.firstMatch.waitForExistence(timeout: Self.uiTimeout), "a back button should be shown",
                      file: file, line: line)
        let candidates = (0..<backs.count).map { backs.element(boundBy: $0) }.filter(\.isHittable)
        guard let back = candidates.last else {
            XCTFail("no back button can be tapped", file: file, line: line)
            return
        }
        back.tap()
    }

    /// Scroll `container` until `target` is on screen (lazy stacks only create what is near).
    @MainActor
    func scroll(_ container: XCUIElement, to target: XCUIElement, maxSwipes: Int = 8) {
        var swipes = 0
        while !(target.exists && target.isHittable) && swipes < maxSwipes {
            container.swipeUp()
            swipes += 1
        }
    }

    @MainActor
    func attachScreenshot(_ app: XCUIApplication, _ name: String) {
        // The screen, not `app.screenshot()`: on the iPad simulator in landscape the
        // app's shot came out sideways and cropped. The screen's is whole, in the panel's
        // portrait buffer; scripts/ios_screenshots.py turns it to landscape.
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
