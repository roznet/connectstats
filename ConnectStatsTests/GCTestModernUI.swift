//  MIT License
//
//  Created on 30/11/2026 for ConnectStatsXCTests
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
@testable import ConnectStats
import RZUtils

/// Theme, iPad window widths and ModelObserver (issue #120).
class GCTestModernUI: XCTestCase {

    // MARK: - Theme

    private func rgb(_ color: UIColor, _ style: UIUserInterfaceStyle) -> (r: Double, g: Double, b: Double) {
        let resolved = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        XCTAssertTrue(resolved.getRed(&r, green: &g, blue: &b, alpha: &a))
        return (Double(r), Double(g), Double(b))
    }

    private func luminance(_ c: (r: Double, g: Double, b: Double)) -> Double {
        func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    private func contrast(_ a: (r: Double, g: Double, b: Double), _ b: (r: Double, g: Double, b: Double)) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    func testThemeColorsExistInBothAppearances() {
        for token in Theme.ColorToken.allCases {
            XCTAssertNotNil(UIColor(named: token.rawValue, in: Bundle.main, compatibleWith: nil), token.rawValue)
        }
        let background = Theme.uiColor(.background)
        let light = rgb(background, .light), dark = rgb(background, .dark)
        XCTAssertGreaterThan(luminance(light), luminance(dark), "background must have a light and a dark variant")
    }

    /// WCAG AA over the token table: 4.5:1 for text, 3:1 for chart lines, both appearances.
    func testThemeContrast() {
        var report: [String] = []
        for pair in Theme.contrastPairs {
            for style in [UIUserInterfaceStyle.light, .dark] {
                let fg = rgb(Theme.uiColor(pair.foreground), style)
                var bg = rgb(Theme.uiColor(pair.background), style)
                if let tint = pair.backgroundTint {
                    bg = (r: fg.r * tint + bg.r * (1 - tint),
                          g: fg.g * tint + bg.g * (1 - tint),
                          b: fg.b * tint + bg.b * (1 - tint))
                }
                let ratio = contrast(fg, bg)
                let name = "\(pair.foreground.rawValue) on \(pair.background.rawValue)\(pair.backgroundTint.map { " tint \($0)" } ?? "") \(style == .dark ? "dark" : "light")"
                report.append(String(format: "%@: %.2f", name, ratio))
                XCTAssertGreaterThanOrEqual(ratio, pair.use.minimumRatio, name)
            }
        }
        print("Theme contrast\n" + report.joined(separator: "\n"))
    }

    func testSportMapping() {
        XCTAssertEqual(Theme.Sport(typeKey: GC_TYPE_RUNNING), .running)
        XCTAssertEqual(Theme.Sport(typeKey: GC_TYPE_SKI_DOWN, primaryTypeKey: GC_TYPE_WINTER_SPORTS), .skiDownhill)
        XCTAssertEqual(Theme.Sport(typeKey: GC_TYPE_SKI_BACK, primaryTypeKey: GC_TYPE_WINTER_SPORTS), .skiBackcountry)
        // Types without a colour of their own use the other colour
        XCTAssertEqual(Theme.Sport(typeKey: GC_TYPE_SKI_XC, primaryTypeKey: GC_TYPE_WINTER_SPORTS), .other)
        XCTAssertEqual(Theme.Sport(typeKey: GC_TYPE_TENNIS), .other)
        XCTAssertEqual(Theme.Sport(typeKey: GC_TYPE_WALKING), .other)
        XCTAssertEqual(Theme.Sport(typeKey: GC_TYPE_MULTISPORT), .other)
        XCTAssertEqual(Theme.Sport(typeKey: "trail_running", primaryTypeKey: GC_TYPE_RUNNING), .running)
        // Unknown or renamed types fall back instead of failing
        XCTAssertEqual(Theme.Sport(typeKey: "some_new_garmin_type"), .other)
        XCTAssertEqual(Theme.symbolName(typeKey: "some_new_garmin_type"), "figure.mixed.cardio")
        XCTAssertEqual(Theme.symbolName(typeKey: "trail_running", primaryTypeKey: GC_TYPE_RUNNING), "figure.run")
    }

    // MARK: - iPad window widths

    @MainActor
    func testListBesideTheActivityByWidth() {
        // iPad 11-inch and 13-inch in portrait, then the mini in portrait and a third of a screen
        XCTAssertTrue(ActivitiesSplitController.showsListBeside(width: 834))
        XCTAssertTrue(ActivitiesSplitController.showsListBeside(width: 1032))
        XCTAssertFalse(ActivitiesSplitController.showsListBeside(width: 744))
        XCTAssertFalse(ActivitiesSplitController.showsListBeside(width: 375))
    }

    @MainActor
    func testListFloatsInAMiniInPortrait() {
        XCTAssertEqual(ActivitiesSplitController.displayMode(beside: true, isActivityOpen: true), .oneBesideSecondary)
        XCTAssertEqual(ActivitiesSplitController.displayMode(beside: false, isActivityOpen: false), .oneOverSecondary)
        XCTAssertEqual(ActivitiesSplitController.displayMode(beside: false, isActivityOpen: true), .secondaryOnly)
    }

    @MainActor
    func testNarrowWindowKeepsTheActivityInView() {
        XCTAssertEqual(ActivitiesSplitController.topColumn(isActivityOpen: false, pushedScreens: 0), .primary)
        XCTAssertEqual(ActivitiesSplitController.topColumn(isActivityOpen: true, pushedScreens: 0), .secondary)
        // A graph opened from the activity shown at launch
        XCTAssertEqual(ActivitiesSplitController.topColumn(isActivityOpen: false, pushedScreens: 1), .secondary)
    }

    /// Widening the window isn't going back to the list: narrowed again, the activity is still in view.
    @MainActor
    func testActivityStaysOpenWhenTheWindowWidens() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the split is on iPad only")
        let split = ActivitiesSplitController(list: UIViewController(), detail: UIViewController())
        let window = try UIWindow.forTest(size: CGSize(width: 1000, height: 1000))
        window.rootViewController = split
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        func settle(collapsed: Bool) {
            split.traitOverrides.horizontalSizeClass = collapsed ? .compact : .regular
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            XCTAssertEqual(split.isCollapsed, collapsed)
        }
        settle(collapsed: true)
        split.showActivity()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        settle(collapsed: false)
        XCTAssertTrue(split.isActivityOpen)
        settle(collapsed: true)
        XCTAssertTrue(split.isActivityOpen)
    }

    /// A day opened from a night row sits between the list and the activity. Going back to it closes the activity.
    @MainActor
    func testBackFromAnActivityToTheDayOverTheList() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the split is on iPad only")
        let list = UIViewController()
        let day = UIViewController()
        let split = ActivitiesSplitController(list: list, detail: UIViewController())
        let window = try UIWindow.forTest(size: CGSize(width: 1000, height: 1000))
        window.rootViewController = split
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        func settle() {
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(1))
        }
        split.traitOverrides.horizontalSizeClass = .compact
        settle()
        XCTAssertTrue(split.isCollapsed)
        let navigation = try XCTUnwrap(list.navigationController)
        navigation.pushViewController(day, animated: false)
        settle()
        split.showActivity()
        settle()
        XCTAssertTrue(split.isActivityOpen)
        XCTAssertFalse(navigation.topViewController === day, "the activity is over the day")
        navigation.popViewController(animated: false)
        settle()
        XCTAssertTrue(navigation.topViewController === day, "back to the day")
        XCTAssertFalse(split.isActivityOpen, "the next change of width keeps the day in view")
    }

    /// A mini in portrait: the list floats, goes away for an activity, and comes back when asked for
    /// (refresh from the Home Screen icon).
    @MainActor
    func testListComesBackOverTheActivity() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the split is on iPad only")
        let split = ActivitiesSplitController(list: UIViewController(), detail: UIViewController())
        let window = try UIWindow.forTest(size: CGSize(width: 744, height: 1133))
        window.rootViewController = split
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        func settle() {
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(1))
        }
        split.traitOverrides.horizontalSizeClass = .regular
        settle()
        XCTAssertFalse(split.isCollapsed)
        split.showActivity()
        settle()
        XCTAssertEqual(split.displayMode, .secondaryOnly)
        split.showList()
        settle()
        XCTAssertEqual(split.displayMode, .oneOverSecondary)
    }

    func testReadableWidthMargins() {
        XCTAssertNil(ReadableWidth.margin(for: 402), "a phone keeps the system's margins")
        XCTAssertNil(ReadableWidth.margin(for: 800))
        XCTAssertEqual(ReadableWidth.margin(for: 1376), 288)
    }

    // MARK: - ModelObserver

    func testCoalesce() {
        XCTAssertEqual(ModelObserver.coalesce([.activityUpdated("a"), .activityUpdated("b"), .activityUpdated("a")]),
                       [.activityUpdated("a"), .activityUpdated("b")])
        XCTAssertEqual(ModelObserver.coalesce([.activityUpdated("a"), .activitiesChanged, .settingsChanged, .activitiesChanged]),
                       [.activitiesChanged, .settingsChanged])
        XCTAssertEqual(ModelObserver.coalesce([.webStatus("1"), .settingsChanged, .webStatus("2")]),
                       [.settingsChanged, .webStatus("2")])
        XCTAssertEqual(ModelObserver.coalesce([]), [])
    }

    func testOrganizerChangeMapping() {
        XCTAssertEqual(ModelObserver.organizerChange(stringInfo: nil), .activitiesChanged)
        XCTAssertEqual(ModelObserver.organizerChange(stringInfo: ""), .activitiesChanged)
        XCTAssertEqual(ModelObserver.organizerChange(stringInfo: NOTIFY_CHANGE), .activitiesChanged)
        XCTAssertEqual(ModelObserver.organizerChange(stringInfo: NOTIFY_END), .activitiesChanged)
        XCTAssertEqual(ModelObserver.organizerChange(stringInfo: "123456"), .activityUpdated("123456"))
    }

    func testObserverPublishesCoalescedChanges() {
        let center = NotificationCenter()
        let organizer = RZParentObject()
        let observer = ModelObserver(organizer: organizer, notificationCenter: center, coalesceInterval: 0.05)

        final class Box { var items: [ModelChange] = [] }
        let batch = Box()
        let received = expectation(description: "batch")
        let task = Task { @MainActor in
            for await change in observer.changes {
                batch.items.append(change)
                if batch.items.count == 2 {
                    received.fulfill()
                }
            }
        }
        organizer.notify(for: "act-1")
        organizer.notify(for: "act-1")
        center.post(name: Notification.Name(kNotifySettingsChange), object: nil)
        wait(for: [received], timeout: 2)
        XCTAssertEqual(batch.items, [.activityUpdated("act-1"), .settingsChanged])
        task.cancel()
    }

    func testObserverDetachesOnDeinit() {
        let organizer = RZParentObject()
        weak var weakObserver: ModelObserver?
        autoreleasepool {
            let observer = ModelObserver(organizer: organizer, notificationCenter: NotificationCenter())
            weakObserver = observer
        }
        XCTAssertNil(weakObserver)
        // Must not reach the released observer (the dependency list does not retain it).
        organizer.notify()
        organizer.notify(for: "act-1")
    }

    // MARK: - Quick actions

    /// iOS sends a quick action to the scene delegate, which hands it to the app delegate. Called as
    /// iOS does: driving the Home Screen icon from a UI test failed more often than not.
    @MainActor
    func testQuickActionShowsStats() throws {
        let scene = try XCTUnwrap(UIWindow.forTest(size: CGSize(width: 1, height: 1)).windowScene)
        let delegate = try XCTUnwrap(scene.delegate as? GCAppSceneDelegate)
        let tabs = try XCTUnwrap(delegate.actionDelegate as? UITabBarController)
        let before = tabs.selectedIndex
        defer { tabs.selectedIndex = before }
        tabs.selectedIndex = 0

        var handled: Bool?
        delegate.windowScene(scene, performActionFor: UIApplicationShortcutItem(
            type: "net.ro-z.connectstats.shortcut.summarystats", localizedTitle: "Summary Statistics")) { handled = $0 }
        XCTAssertEqual(handled, true)
        XCTAssertEqual(tabs.selectedViewController?.tabBarItem.accessibilityIdentifier, "tab.stats")
    }
}
