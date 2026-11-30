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

/// Theme, ModernUI switch and ModelObserver (issue #120).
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
        XCTAssertEqual(Theme.Sport(typeKey: GC_TYPE_SKI_DOWN, primaryTypeKey: GC_TYPE_WINTER_SPORTS), .cycling)
        XCTAssertEqual(Theme.Sport(typeKey: "trail_running", primaryTypeKey: GC_TYPE_RUNNING), .running)
        // Unknown or renamed types fall back instead of failing
        XCTAssertEqual(Theme.Sport(typeKey: "some_new_garmin_type"), .other)
        XCTAssertEqual(Theme.symbolName(typeKey: "some_new_garmin_type"), "figure.mixed.cardio")
        XCTAssertEqual(Theme.symbolName(typeKey: "trail_running", primaryTypeKey: GC_TYPE_RUNNING), "figure.run")
    }

    // MARK: - ModernUI switch

    func testModernUIMask() {
        XCTAssertFalse(ModernUI.isEnabled(.list, in: 0, testerBuild: true))
        let on = ModernUI.mask(0, setting: .list, enabled: true)
        XCTAssertTrue(ModernUI.isEnabled(.list, in: on, testerBuild: true))
        // Never on in an App Store build, whatever the stored value
        XCTAssertFalse(ModernUI.isEnabled(.list, in: on, testerBuild: false))
        // Other bits are preserved
        let withOther = on | 0b100
        XCTAssertEqual(ModernUI.mask(withOther, setting: .list, enabled: false), 0b100)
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
        organizer.notifyForString("act-1")
        organizer.notifyForString("act-1")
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
        organizer.notifyForString("act-1")
    }
}
