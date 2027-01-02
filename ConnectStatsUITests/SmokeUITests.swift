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

/// Smoke journeys through the modern UI on the showcase fixture, on iPhone (tab bar) and
/// iPad (tabs, the list beside the activity). Every step is a hard assertion.
final class SmokeUITests: ConnectStatsUITestCase {

    @MainActor
    func testListShowsTheFixture() {
        let app = launchFixtureApp()
        waitForList(app)
        waitFor(app, "weekSummaryCard", "the \"this week\" card should show the fixture's week")
        XCTAssertGreaterThan(elements(app, prefix: "activityCard-").count, 3, "several activities should be listed")
    }

    /// Garmin nights between the activities. Hidden while a chip narrows the list.
    @MainActor
    func testNightRows() {
        let app = launchFixtureApp(environment: ["CS_HEALTH": Self.healthFixture.path])
        waitForList(app)
        let night = elements(app, prefix: "nightRow-").firstMatch
        XCTAssertTrue(night.waitForExistence(timeout: Self.uiTimeout), "nights should show between the activities")
        attachScreenshot(app, "night-rows")

        night.tap()
        waitFor(app, "healthDayScreen", "a night should open its day")
        waitFor(app, "dayBodyBattery", "today has its curves")
        attachScreenshot(app, "day")
        element(app, "dayPrevious").tap()
        waitFor(app, "dayCurvesUnavailable", "the day before has its numbers, and says why there are no curves")
        attachScreenshot(app, "day-without-curves")
        goBack(app)
        waitForList(app)

        let chip = element(app, "sportChip-running")
        XCTAssertTrue(chip.waitForExistence(timeout: Self.uiTimeout), "the running chip")
        chip.tap()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: night)
        wait(for: [gone], timeout: Self.uiTimeout)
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

    /// The number card (#238): heart rate in an activity, its stats, another activity, its laps.
    /// Every screen it leads to comes back to where the number was tapped.
    @MainActor
    func testNumberCard() {
        let app = launchFixtureApp()
        openNewestActivity(app)
        let detail = element(app, "activityDetail")
        let number = element(app, "kpi-WeightedMeanHeartRate")
        XCTAssertTrue(number.waitForExistence(timeout: Self.uiTimeout), "the heart rate at the top")
        let value = number.label

        func openCard() {
            if !element(app, "numberValue").exists { number.tap() }
            waitFor(app, "numberValue", "a number should open its card")
            waitFor(app, "numberHistory-11", "with the last 12 activities")
        }
        /// In a wide window the card is still there, beside the activity.
        func back(_ from: String) {
            goBack(app)
            XCTAssertTrue(number.waitForExistence(timeout: Self.uiTimeout), "back from \(from) to the activity")
            XCTAssertEqual(number.label, value, "the same activity")
        }

        openCard()
        attachScreenshot(app, "number-card")
        func openWay(_ way: String) {
            openCard()
            let button = element(app, "numberWay-\(way)")
            scroll(element(app, "numberCard"), to: button)
            button.tap()
        }
        openWay("overTime")
        waitFor(app, "oneFieldScreen", "over time should open the stats of the field")
        attachScreenshot(app, "number-over-time")
        back("the stats")

        openWay("laps")
        waitFor(app, "numberLap-1", "lap by lap should list the laps")
        attachScreenshot(app, "number-laps")
        element(app, "numberLap-1").tap()
        waitFor(app, "trackGraph", "a lap should open")
        let lapValue = element(app, "lapValue-WeightedMeanHeartRate")
        scroll(element(app, "trackGraph"), to: lapValue)
        lapValue.tap()
        waitFor(app, "numberValue", "a value of a lap should open its card")
        attachScreenshot(app, "number-lap-card")
        element(app, "numberClose").tap()
        XCTAssertTrue(element(app, "numberValue").waitForNonExistence(timeout: Self.uiTimeout), "the card should close")
        goBack(app)
        waitFor(app, "numberLaps", "back to the laps")
        back("the laps")

        openWay("graph")
        waitFor(app, "trackGraph", "through this activity should open the graph")
        back("the graph")

        openCard()
        let other = element(app, "numberHistory-9")
        scroll(element(app, "numberCard"), to: other)
        other.tap()
        let otherNumber = element(app, "kpi-WeightedMeanHeartRate")
        expectation(for: NSPredicate(format: "label != %@", value), evaluatedWith: otherNumber)
        waitForExpectations(timeout: Self.uiTimeout)
        attachScreenshot(app, "number-other-activity")
        back("the other activity")
        if element(app, "numberClose").exists { element(app, "numberClose").tap() }

        // The graph of a group is still one tap away
        let graph = element(app, "metricGraph-WeightedMeanHeartRate")
        scroll(detail, to: graph)
        attachScreenshot(app, "number-groups")
        graph.tap()
        waitFor(app, "trackGraph", "the graph button should open the graph")
    }

    /// The iPad in portrait (#236): every tab, then a rotation that keeps the screen in view.
    @MainActor
    func testIPadPortraitAndRotation() throws {
        try XCTSkipUnless(isPad, "iPhone runs every journey in portrait")
        XCUIDevice.shared.orientation = .portrait
        let app = launchFixtureApp()
        openNewestActivity(app)
        XCTAssertGreaterThan(app.frame.height, app.frame.width, "the app should follow the iPad to portrait")
        attachScreenshot(app, "portrait-activity")

        // The number card (#238): a sheet in portrait, beside the activity once turned, and back
        element(app, "kpi-WeightedMeanHeartRate").tap()
        waitFor(app, "numberHistory-11", "a number should open its card")
        attachScreenshot(app, "portrait-number-card")
        XCUIDevice.shared.orientation = .landscapeLeft
        for _ in 0..<20 where app.frame.width < app.frame.height { usleep(500_000) }
        waitFor(app, "numberValue", "turning the iPad should keep the card open")
        attachScreenshot(app, "turned-number-card")
        XCUIDevice.shared.orientation = .portrait
        for _ in 0..<20 where app.frame.width > app.frame.height { usleep(500_000) }
        waitFor(app, "numberValue", "turning it back too")
        element(app, "numberClose").tap()
        XCTAssertTrue(element(app, "numberValue").waitForNonExistence(timeout: Self.uiTimeout), "the card should close")

        element(app, "detailChartOpen").tap()
        waitFor(app, "trackGraph", "the chart card should open the track graph")
        XCUIDevice.shared.orientation = .landscapeLeft
        for _ in 0..<20 where app.frame.width < app.frame.height { usleep(500_000) }
        XCTAssertGreaterThan(app.frame.width, app.frame.height, "the app should turn with the iPad")
        waitFor(app, "trackGraph", "turning the iPad should keep the graph open")
        XCUIDevice.shared.orientation = .portrait
        waitFor(app, "trackGraph", "turning it back too")
        goBack(app)
        waitFor(app, "activityDetail", "back to the activity")

        select(app, tab: "stats")
        waitFor(app, "statsScreen", "the stats should show")
        attachScreenshot(app, "portrait-stats")
        select(app, tab: "calendar")
        waitFor(app, "calendarScreen", "the calendar should show")
        attachScreenshot(app, "portrait-calendar")
        select(app, tab: "settings")
        waitFor(app, "settingsScreen", "the settings should show")
        attachScreenshot(app, "portrait-settings")
        select(app, tab: "activities")
        waitFor(app, "activityDetail", "the activity should still be open")
    }

    /// The iPad in portrait with Garmin health (#237): a day opens over the list, one of its
    /// activities beside or over it, and the night of a day opens from the calendar.
    @MainActor
    func testIPadPortraitHealth() throws {
        try XCTSkipUnless(isPad, "iPhone runs every journey in portrait")
        XCUIDevice.shared.orientation = .portrait
        let app = launchFixtureApp(environment: ["CS_HEALTH": Self.healthFixture.path])
        waitForList(app)
        elements(app, prefix: "nightRow-").firstMatch.tap()
        waitFor(app, "healthDayScreen", "a night should open its day")
        attachScreenshot(app, "portrait-day")
        let activity = elements(app, prefix: "activityCard-").firstMatch
        scroll(element(app, "healthDayScreen"), to: activity)
        activity.tap()
        waitFor(app, "activityDetail", "an activity of the day should open")
        attachScreenshot(app, "portrait-day-activity")

        select(app, tab: "calendar")
        waitFor(app, "calendarScreen", "the calendar should show")
        let night = elements(app, prefix: "nightRow-").firstMatch
        scroll(element(app, "calendarScreen"), to: night)
        attachScreenshot(app, "portrait-calendar-night")
        night.tap()
        waitFor(app, "healthDayScreen", "the night of a day should open it")
        attachScreenshot(app, "portrait-calendar-day")

        select(app, tab: "stats")
        waitFor(app, "statsType", "the sport menu")
        element(app, "statsType").tap()
        element(app, "statsHealth").tap()
        waitFor(app, "healthStatsSleep", "the sleep of the last weeks")
        attachScreenshot(app, "portrait-health-stats")
    }

    /// A pool swim without a track, from a source that has none to send (#234): nothing to wait for.
    @MainActor
    func testActivityWithoutTrackDoesNotWait() {
        let app = launchFixtureApp()
        waitForList(app)
        let card = element(app, "activityCard-__connectstats__9000500")
        scroll(app.collectionViews.firstMatch, to: card)
        card.tap()
        waitFor(app, "activityDetail", "the swim should open")
        XCTAssertFalse(element(app, "trackLoading").exists, "no track will come")
        XCTAssertFalse(element(app, "trackUnavailable").exists, "the server has nothing to do with it")
        XCTAssertFalse(element(app, "detailMap").exists)
        XCTAssertFalse(element(app, "detailChartOpen").exists)
    }

    /// A strength activity, layer by layer (#180): exercises, the sets of one, one set.
    @MainActor
    func testStrengthSets() {
        let app = launchFixtureApp()
        waitForList(app)
        let card = element(app, "activityCard-__connectstats__9000498")
        scroll(app.collectionViews.firstMatch, to: card)
        card.tap()
        waitFor(app, "activityDetail", "the strength activity should open")

        let detail = element(app, "activityDetail")
        // The muscles card (#194) comes first. The table of the build decides which muscles it has: the
        // real one and the sample both have quads in a squat
        let quads = element(app, "muscleRow-quads")
        scroll(detail, to: quads)
        XCTAssertTrue(element(app, "muscleDrawing").exists, "the body should be drawn")
        attachScreenshot(app, "strength-muscles")
        quads.tap()
        element(app, "muscleMetric").buttons.element(boundBy: 1).tap()
        attachScreenshot(app, "strength-muscles-time")

        let exercise = element(app, "exerciseRow-0")
        scroll(detail, to: exercise)
        XCTAssertTrue(exercise.waitForExistence(timeout: Self.uiTimeout), "the exercises should be listed")
        XCTAssertFalse(element(app, "lapRow-0").exists, "the file has no laps")
        attachScreenshot(app, "strength-exercises")

        XCTAssertFalse(element(app, "setRow-1").exists, "sets are closed at first")
        exercise.tap()
        let set = element(app, "setRow-1")
        XCTAssertTrue(set.waitForExistence(timeout: Self.uiTimeout), "an exercise should open its sets")
        attachScreenshot(app, "strength-sets")
        scroll(detail, to: set)
        set.tap()

        waitFor(app, "trackGraph", "a set should open the set screen")
        waitFor(app, "setPosition", "the set screen should say which set it is")
        let position = element(app, "setPosition").label
        attachScreenshot(app, "strength-set")
        app.buttons["Next set"].firstMatch.tap()
        let moved = NSPredicate(format: "label != %@", position)
        expectation(for: moved, evaluatedWith: element(app, "setPosition"))
        waitForExpectations(timeout: Self.uiTimeout)

        let recorded = element(app, "setRecorded")
        scroll(element(app, "trackGraph"), to: recorded)
        XCTAssertTrue(recorded.exists, "what the file recorded should be shown")
        attachScreenshot(app, "strength-recorded")
    }

    @MainActor
    func testFullMap() {
        let app = launchFixtureApp()
        openNewestActivity(app)
        tap(app, element(app, "detailMap"), until: "fullMap", "the map card should open the full map")
    }

    /// Drawn photos (#206): the photo page, the share sheet, and the photos on the full map.
    @MainActor
    func testPhotos() {
        // As if the map had never shown photos: a run before this one may have turned them on
        let app = launchFixtureApp(environment: ["CS_PHOTOS": "1"],
                                   arguments: ["-net.ro-z.connectstats.modern.mapPhotos", "NO"])
        openNewestActivity(app)
        let photo = element(app, "photo-drawn-1")
        scroll(element(app, "activityDetail"), to: photo)
        photo.tap()
        waitFor(app, "photoImage", "a photo should open full screen")
        waitFor(app, "photoMap", "with the map of where it was taken")
        attachScreenshot(app, "photo")

        element(app, "photoImage").doubleTap()
        XCTAssertTrue(element(app, "photoMap").waitForNonExistence(timeout: Self.uiTimeout), "zoomed in, the photo has the room")
        attachScreenshot(app, "photo-zoomed")
        element(app, "photoImage").doubleTap()
        waitFor(app, "photoMap", "zoomed out, the map is back")

        element(app, "photoShare").tap()
        let sheet = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier IN %@", ["ActivityListView", "UIActivityContentView"])).firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: Self.uiTimeout), "the share sheet should show")
        attachScreenshot(app, "photo-share")
        app.terminate()

        let again = launchFixtureApp(environment: ["CS_PHOTOS": "1"],
                                     arguments: ["-net.ro-z.connectstats.modern.mapPhotos", "NO"])
        openNewestActivity(again)
        tap(again, element(again, "detailMap"), until: "fullMap", "the map card should open the full map")
        XCTAssertFalse(element(again, "mapPhoto-drawn-1").exists, "photos are off at first")
        element(again, "mapMenu").tap()
        waitFor(again, "mapShowPhotos", "photos should be offered")
        element(again, "mapShowPhotos").tap()
        waitFor(again, "mapPhoto-drawn-1", "the photos should be on the map")
        XCTAssertFalse(element(again, "mapPhoto-drawn-2").exists, "side by side: one marker for both")
        attachScreenshot(again, "map-photos")
        element(again, "mapPhoto-drawn-3").tap()
        waitFor(again, "photoImage", "a photo on the map should open")
        element(again, "photoClose").tap()
        waitFor(again, "fullMap", "back to the map")
        XCTAssertFalse(element(again, "mapPointCard").exists, "the tap must not select a point of the track too")
    }

    @MainActor
    func testStats() {
        let app = launchFixtureApp()
        waitForList(app)
        select(app, tab: "stats")
        waitFor(app, "statsScreen", "the modern stats should show")
    }

    /// The numbers of the stats (#238): a tile, a bar, the trend and a value of the Periods view each lead
    /// somewhere, and back is always the stats.
    @MainActor
    func testStatsNumbers() {
        let app = launchFixtureApp()
        waitForList(app)
        select(app, tab: "stats")
        let stats = element(app, "statsScreen")
        let tile = element(app, "statsTile-distance")
        XCTAssertTrue(tile.waitForExistence(timeout: Self.uiTimeout), "the distance of this week")
        tile.tap()
        waitFor(app, "numberValue", "a tile should open its card")
        waitFor(app, "numberHistory-11", "with the last 12 weeks")
        attachScreenshot(app, "stats-tile-card")
        let way = element(app, "numberWay-activities")
        scroll(element(app, "numberCard"), to: way)
        way.tap()
        waitFor(app, "statsPeriodActivity-0", "its activities")
        attachScreenshot(app, "stats-period")
        element(app, "statsValue-duration").tap()
        waitFor(app, "numberValue", "a number of the period should open its card")
        XCTAssertFalse(element(app, "numberWay-activities").exists, "they are already on screen")
        element(app, "numberClose").tap()
        XCTAssertTrue(element(app, "numberValue").waitForNonExistence(timeout: Self.uiTimeout), "the card should close")
        element(app, "statsPeriodActivity-0").tap()
        waitFor(app, "activityDetail", "an activity of the period should open")
        goBack(app)
        waitFor(app, "statsPeriodActivity-0", "back to the period")
        goBack(app)
        waitFor(app, "statsTile-distance", "back to the stats")
        if element(app, "numberClose").exists { element(app, "numberClose").tap() }

        let bar = elements(app, prefix: "chartColumn-").firstMatch
        scroll(stats, to: bar)
        let week = bar.label
        attachScreenshot(app, "stats-bars")
        bar.tap()
        waitFor(app, "statsPeriodTitle", "a bar should open its week")
        XCTAssertTrue(week.hasPrefix(element(app, "statsPeriodTitle").label), "the week of the bar: \(week)")
        goBack(app)

        let trend = element(app, "statsTrend")
        scroll(stats, to: trend)
        trend.tap()
        waitFor(app, "oneFieldScreen", "the trend should open its field over time")
        attachScreenshot(app, "stats-trend")
        goBack(app)

        let bars = element(app, "statsBars")
        XCTAssertTrue(bars.waitForExistence(timeout: Self.uiTimeout), "back to the stats")
        if !bars.isHittable { stats.swipeDown() }
        bars.tap()
        let value = element(app, "statsValue-distance")
        XCTAssertTrue(value.waitForExistence(timeout: Self.uiTimeout), "the Periods view")
        scroll(stats, to: value)
        attachScreenshot(app, "stats-periods")
        value.tap()
        waitFor(app, "numberValue", "a value of a period should open its card")
        element(app, "numberClose").tap()
        element(app, "statsPeriodRow-0").tap()
        let open = element(app, "statsPeriodOpen-0")
        scroll(stats, to: open)
        open.tap()
        waitFor(app, "statsPeriodTitle", "the activities of the row")
    }

    /// The path closes (#238): a number, its history, a period, another activity, and all the way back.
    @MainActor
    func testNumberToItsHistoryAndBack() {
        let app = launchFixtureApp()
        openNewestActivity(app)
        let number = element(app, "kpi-WeightedMeanHeartRate")
        XCTAssertTrue(number.waitForExistence(timeout: Self.uiTimeout), "the heart rate at the top")
        let value = number.label
        number.tap()
        let way = element(app, "numberWay-overTime")
        XCTAssertTrue(way.waitForExistence(timeout: Self.uiTimeout), "over time")
        scroll(element(app, "numberCard"), to: way)
        way.tap()

        let screen = element(app, "oneFieldScreen")
        let dot = element(app, "oneFieldDot")
        XCTAssertTrue(dot.waitForExistence(timeout: Self.uiTimeout), "the latest dot is named")
        let latest = dot.label
        // Across the cloud of dots until one is chosen
        let chart = screen.coordinate(withNormalizedOffset: .zero)
        let row = dot.frame
        for step in stride(from: 0.35, through: 0.8, by: 0.05) where dot.label == latest {
            chart.withOffset(CGVector(dx: row.minX + row.width * step - screen.frame.minX, dy: row.minY - 130 - screen.frame.minY)).tap()
        }
        XCTAssertNotEqual(dot.label, latest, "a tap on the chart should choose another dot")
        attachScreenshot(app, "field-dot")
        dot.tap()
        waitFor(app, "activityDetail", "a dot should open its activity")
        goBack(app)
        XCTAssertTrue(dot.waitForExistence(timeout: Self.uiTimeout), "back to the field")

        let period = element(app, "oneFieldPeriod-1")
        scroll(screen, to: period)
        attachScreenshot(app, "field-periods")
        period.tap()
        waitFor(app, "statsPeriodActivity-0", "a period should open its activities")
        attachScreenshot(app, "field-period")
        element(app, "statsPeriodActivity-0").tap()
        waitFor(app, "activityDetail", "then one of them")
        goBack(app)
        waitFor(app, "statsPeriodActivity-0", "back to the period")
        goBack(app)
        waitFor(app, "oneFieldScreen", "back to the field")
        goBack(app)
        XCTAssertTrue(number.waitForExistence(timeout: Self.uiTimeout), "back to the activity")
        XCTAssertEqual(number.label, value, "the same activity")
    }

    /// Muscles over a period (#194). One session of the fixture has sets on the phone, the others can't be
    /// read: the card has to say so.
    @MainActor
    func testMuscleStats() throws {
        // The card is of the calendar year, and the fixture's last strength session is 6 or 7 days ago
        var sydney = Calendar(identifier: .gregorian)
        sydney.timeZone = try XCTUnwrap(TimeZone(identifier: "Australia/Sydney"))
        let today = sydney.dateComponents([.month, .day], from: Date())
        try XCTSkipIf(today.month == 1 && (today.day ?? 0) <= 7, "no strength session yet this year in the fixture")
        let app = launchFixtureApp()
        waitForList(app)
        select(app, tab: "stats")
        waitFor(app, "statsType", "the sport menu")
        element(app, "statsType").tap()
        // The menu has the main types: strength is part of this one
        let strength = element(app, "statsType-fitness_equipment")
        XCTAssertTrue(strength.waitForExistence(timeout: Self.uiTimeout), "fitness should be offered")
        strength.tap()
        app.buttons["Year"].firstMatch.tap()
        let stats = element(app, "statsScreen")
        let quads = element(app, "muscleRow-quads")
        XCTAssertTrue(quads.waitForExistence(timeout: Self.uiTimeout), "the session with sets should be drawn")
        attachScreenshot(app, "muscle-stats")
        let note = element(app, "muscleNote")
        scroll(stats, to: note)
        XCTAssertTrue(note.exists, "sessions without sets should be counted")
        attachScreenshot(app, "muscle-stats-notes")
    }

    /// Garmin health beside the sports of the stats.
    @MainActor
    func testHealthStats() {
        let app = launchFixtureApp(environment: ["CS_HEALTH": Self.healthFixture.path])
        waitForList(app)
        select(app, tab: "stats")
        waitFor(app, "statsType", "the sport menu")
        element(app, "statsType").tap()
        waitFor(app, "statsHealth", "health should be offered")
        element(app, "statsHealth").tap()
        waitFor(app, "healthStatsSleep", "the sleep of the last weeks")
        attachScreenshot(app, "health-stats")

        let day = element(app, "healthStatsSleepDay")
        XCTAssertTrue(day.waitForExistence(timeout: Self.uiTimeout), "the last night is named")
        let latest = day.label
        let card = day.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: card.midX, dy: card.minY - 70)).tap()
        expectation(for: NSPredicate(format: "label != %@", latest), evaluatedWith: day)
        waitForExpectations(timeout: Self.uiTimeout)
        attachScreenshot(app, "health-stats-night")
        day.tap()
        XCTAssertTrue(element(app, "healthStatsSleep").waitForNonExistence(timeout: Self.uiTimeout), "the day should open")
        attachScreenshot(app, "health-stats-day")
        goBack(app)
        waitFor(app, "healthStatsSleep", "back to health")
    }

    /// HRV and resting HR under the Performance graph (#209), and nothing there without health.
    @MainActor
    func testPerformanceWithHealth() {
        for health in [true, false] {
            let app = launchFixtureApp(environment: health ? ["CS_HEALTH": Self.healthFixture.path] : [:])
            waitForList(app)
            select(app, tab: "stats")
            waitFor(app, "statsScreen", "the modern stats should show")
            let card = element(app, "statsAnalysis-performance")
            scroll(element(app, "statsScreen"), to: card)
            card.tap()
            waitFor(app, "statsAnalysisScreen", "the Performance screen")
            if health {
                let hr = element(app, "healthStats-restingHR")
                scroll(element(app, "statsAnalysisScreen"), to: hr)
                XCTAssertTrue(hr.exists, "resting HR under the graph")
                attachScreenshot(app, "performance-health")
            } else {
                XCTAssertFalse(element(app, "healthStats-hrv").exists, "nothing about health")
                attachScreenshot(app, "performance-no-health")
            }
            app.terminate()
        }
    }

    @MainActor
    func testCalendar() {
        let app = launchFixtureApp()
        waitForList(app)
        select(app, tab: "calendar")
        waitFor(app, "calendarScreen", "the modern calendar should show")
    }

    @MainActor
    func testSettings() {
        let app = launchFixtureApp()
        waitForList(app)
        select(app, tab: "settings")
        waitFor(app, "settingsScreen", "the modern settings should show")
    }

    /// First run (#233): the services screen, with no alert over it.
    @MainActor
    func testFirstRunOpensServices() throws {
        let app = launchFixtureApp(environment: ["CS_FIXTURE": try firstRunFixture().path])
        waitFor(app, "servicesScreen", "first run should open the services screen")
        XCTAssertFalse(app.alerts.firstMatch.exists, "nothing should cover it")
        attachScreenshot(app, "first-run")
        goBack(app)
        waitFor(app, "settingsScreen", "the services screen is in the settings tab")
    }

    /// A copy of the showcase fixture where the app has never run. Deleted after the test.
    private func firstRunFixture() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("firstrun-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: Self.fixture, to: folder)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("settings.plist")
        let settings = try XCTUnwrap(NSMutableDictionary(contentsOf: file))
        XCTAssertNotNil(settings["config_last_used_version"], "the key the app reads")
        settings["config_last_used_version"] = 0
        try settings.write(to: file)
        return folder
    }

    /// Type a boundary and tap Save with the keypad still up: the value typed is the one
    /// saved, and opening the zones again, from any source, shows it (PR 172).
    @MainActor
    func testEditZoneBoundary() {
        let app = launchFixtureApp()
        waitForList(app)
        select(app, tab: "settings")
        let health = element(app, "settingsRow-health")
        waitFor(app, "settingsScreen", "the modern settings should show")
        scroll(element(app, "settingsScreen"), to: health)
        health.tap()

        let running = "running-WeightedMeanHeartRate"
        waitFor(app, "zoneRow-auto-\(running)", "the fixture's runs should give automatic heart rate zones")
        element(app, "zoneRow-auto-\(running)").tap()

        let boundary = app.textFields["zoneFloor-1"]
        XCTAssertTrue(boundary.waitForExistence(timeout: Self.uiTimeout), "the zones should be editable")
        let old = boundary.value as? String ?? ""
        XCTAssertNotEqual(old, "117")
        boundary.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        boundary.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + "117")
        // A tap while the iPad's keyboard is still changing can be lost
        tap(app, element(app, "zoneSave"), until: "zoneRow-manual-\(running)", "saving should add the manual zones")
        for source in ["manual", "auto"] {
            let row = element(app, "zoneRow-\(source)-\(running)")
            scroll(app.collectionViews.firstMatch, to: row)
            row.tap()
            XCTAssertTrue(boundary.waitForExistence(timeout: Self.uiTimeout), "the zones should open again")
            XCTAssertEqual(boundary.value as? String, "117", "opened from \(source)")
            goBack(app)
        }

        // Reset that field: the edit is gone and the automatic value is back
        element(app, "zoneRow-auto-\(running)").tap()
        element(app, "zoneReset").tap()
        let confirm = app.buttons["zoneResetConfirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: Self.uiTimeout), "resetting should ask first")
        attachScreenshot(app, "zone-reset")
        confirm.tap()
        waitFor(app, "zoneRow-auto-\(running)", "back to the list")
        XCTAssertTrue(element(app, "zoneRow-manual-\(running)").waitForNonExistence(timeout: Self.uiTimeout),
                      "no manual zones left")
        attachScreenshot(app, "zone-list")
        element(app, "zoneRow-auto-\(running)").tap()
        XCTAssertTrue(boundary.waitForExistence(timeout: Self.uiTimeout), "the zones should open again")
        XCTAssertEqual(boundary.value as? String, old)
        XCTAssertFalse(element(app, "zoneReset").exists, "nothing to reset")
    }
}
