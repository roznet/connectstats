//  MIT License
//
//  Created on 01/12/2026 for ConnectStats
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
import SwiftUI
import UIKit
@testable import ConnectStats

/// Snapshot tests of the modern list components (issue #121, `designs/ui-modernization.md`
/// §10): fixed view models, no database, each in light and dark and at a small and a large
/// Dynamic Type size.
///
/// References are PNGs in `ConnectStatsTests/Snapshots/`, next to this file, read and written
/// through `#filePath` (the simulator can write to the Mac's source tree). The folder is also
/// copied into the test bundle, which is where the references come from when the source tree
/// is not there (Xcode Cloud runs the tests on a separate machine).
/// - A missing reference is recorded and the test **fails once**: look at the image, commit
///   it, run again.
/// - To re-record after an intended change, set `SNAPSHOT_RECORD=1` in the scheme's test
///   environment, run, review the diff of the PNGs, then unset it.
/// - Rendering differs a little between simulator runtimes, so the comparison tolerates a
///   small share of slightly different pixels. Record on the simulator CI and you use
///   (`CLAUDE.md`, "Build and test").
/// - Only compared on 3x screens, like the ones the references come from.
@MainActor
class GCTestModernSnapshots: XCTestCase {

    struct Variant {
        let name: String
        let style: UIUserInterfaceStyle
        let category: UIContentSizeCategory
    }

    static let variants = [
        Variant(name: "light-small", style: .light, category: .small),
        Variant(name: "dark-small", style: .dark, category: .small),
        Variant(name: "light-ax3", style: .light, category: .accessibilityExtraLarge),
        Variant(name: "dark-ax3", style: .dark, category: .accessibilityExtraLarge),
    ]

    static let width: CGFloat = 390

    // MARK: - Fixed view models

    func metric(_ caption: String, _ value: String?, _ unit: String = "") -> ActivityRowModel.Metric {
        ActivityRowModel.Metric(caption: caption, value: value.map { FormattedMetric(value: $0, unit: unit) })
    }

    func runRow(skipped: Bool = false) -> ActivityRowModel {
        ActivityRowModel(id: "run", title: "Morning Run", subtitle: "Today · 07:42", typeName: "Running",
                         sport: .running, symbolName: "figure.run", isDay: false,
                         primary: [metric("Distance", "21.10", "km"), metric("Duration", "1:45:30"),
                                   metric("Pace", "5:00", "min/km")],
                         secondary: [metric("HR", "152", "bpm"), metric("Elev.", "1,234", "m")],
                         accessibilityLabel: "Morning Run", isSkipped: skipped)
    }

    func rideRow() -> ActivityRowModel {
        ActivityRowModel(id: "ride", title: "Commute", subtitle: "Mon 30 Nov · 18:10", typeName: "Cycling",
                         sport: .cycling, symbolName: "figure.outdoor.cycle", isDay: false,
                         primary: [metric("Distance", "30.00", "km"), metric("Duration", "1:06:40"),
                                   metric("Speed", nil)],
                         secondary: [],
                         accessibilityLabel: "Commute")
    }

    func chips() -> [SportChip] {
        [SportChip(typeKey: nil, title: "All", symbolName: "square.grid.2x2", sport: .other),
         SportChip(typeKey: GC_TYPE_RUNNING, title: "Running", symbolName: "figure.run", sport: .running),
         SportChip(typeKey: GC_TYPE_CYCLING, title: "Cycling", symbolName: "figure.outdoor.cycle", sport: .cycling),
         SportChip(typeKey: GC_TYPE_SWIMMING, title: "Swimming", symbolName: "figure.pool.swim", sport: .swimming)]
    }

    func weekSummary() -> PeriodSummary {
        PeriodSummary(kicker: "This week · Running · 3 activities · Elev. 460 m", headline: "50.00 km · 2:51:40",
                      isEmpty: false, countText: "3 activities",
                      metrics: [FormattedMetric(value: "50.00", unit: "km"), FormattedMetric(value: "2:51:40", unit: "")],
                      elevationGain: FormattedMetric(value: "460", unit: "m"),
                      accessibilityLabel: "This week")
    }

    func emptySummary() -> PeriodSummary {
        PeriodSummary(kicker: "This week", headline: "No activities yet this week", isEmpty: true,
                      countText: nil, metrics: [], elevationGain: nil, accessibilityLabel: "This week")
    }

    // MARK: - Tests

    func testActivityCard() throws {
        try skipUnlessReferenceScale()
        assertSnapshots(ActivityCardView(row: runRow()).padding(14), named: "card-run")
        assertSnapshots(ActivityCardView(row: rideRow()).padding(14), named: "card-ride-missing-speed")
    }

    func testActivityCardTags() throws {
        try skipUnlessReferenceScale()
        assertSnapshots(ActivityCardView(row: runRow(skipped: true), isCompare: true).padding(14), named: "card-tags")
    }

    func testListHeader() throws {
        try skipUnlessReferenceScale()
        let model = ListHeaderModel(chips: chips(), selectedChip: GC_TYPE_RUNNING, summary: weekSummary())
        assertSnapshots(ListHeaderView(model: model), named: "header-running")
    }

    func testListHeaderEmptyWeek() throws {
        try skipUnlessReferenceScale()
        let model = ListHeaderModel(chips: chips(), selectedChip: nil, summary: emptySummary())
        assertSnapshots(ListHeaderView(model: model), named: "header-empty-week")
    }

    /// Guards the harness itself: if the appearance did not reach the colours, every
    /// light/dark pair would look the same and the snapshots would prove nothing.
    func testAppearanceReachesRendering() throws {
        let view = ListHeaderView(model: ListHeaderModel(chips: chips(), selectedChip: nil, summary: weekSummary()))
        let light = try XCTUnwrap(render(view, variant: Self.variants[0]))
        let dark = try XCTUnwrap(render(view, variant: Self.variants[1]))
        XCTAssertGreaterThan(differingFraction(light, dark) ?? 1, 0.05, "light and dark renders should differ")
        let large = try XCTUnwrap(render(view, variant: Self.variants[2]))
        XCTAssertGreaterThan(large.size.height, light.size.height, "large Dynamic Type should be taller")
    }

    // MARK: - Harness

    /// The references are recorded on a 3x screen. On a 2x one (iPhone SE) the layout rounds to
    /// other fractions of a point: 4 to 9% of the pixels differ, some renders are taller.
    func skipUnlessReferenceScale() throws {
        let scale = try UIWindow.forTest(size: CGSize(width: 1, height: 1)).traitCollection.displayScale
        try XCTSkipIf(scale != 3, "The references are for 3x screens, this one is \(scale)x")
    }

    func assertSnapshots<V: View>(_ view: V, named name: String,
                                  file: StaticString = #filePath, line: UInt = #line) {
        let directory = URL(fileURLWithPath: "\(file)").deletingLastPathComponent()
            .appendingPathComponent("Snapshots", isDirectory: true)
        let record = ProcessInfo.processInfo.environment["SNAPSHOT_RECORD"] == "1"

        for variant in Self.variants {
            let fileName = "\(name)-\(variant.name).png"
            guard let image = render(view, variant: variant), let png = image.pngData() else {
                XCTFail("\(fileName): could not render", file: file, line: line)
                continue
            }
            let url = directory.appendingPathComponent(fileName)
            let sourceTreeAvailable = FileManager.default.fileExists(atPath: directory.path)
            // Xcode Cloud runs the tests on a machine without the source tree: there the
            // references come from the copy in the test bundle.
            let bundled = Bundle(for: Self.self).url(forResource: "Snapshots", withExtension: nil)?
                .appendingPathComponent(fileName)
            let referenceURL = sourceTreeAvailable ? url : bundled
            if !sourceTreeAvailable && !FileManager.default.fileExists(atPath: referenceURL?.path ?? "") {
                XCTFail("\(fileName): no reference in the source tree or the test bundle", file: file, line: line)
                continue
            }
            if record || (sourceTreeAvailable && !FileManager.default.fileExists(atPath: url.path)) {
                do {
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    try png.write(to: url)
                    XCTFail("\(fileName): recorded a new reference at \(url.path). Check it, commit it and run again.",
                            file: file, line: line)
                } catch {
                    XCTFail("\(fileName): could not record: \(error)", file: file, line: line)
                }
                continue
            }
            guard let referenceURL, let reference = UIImage(contentsOfFile: referenceURL.path) else {
                XCTFail("\(fileName): unreadable reference", file: file, line: line)
                continue
            }
            let fraction = differingFraction(image, reference)
            if fraction == nil || fraction! > 0.005 {
                let attachment = XCTAttachment(image: image)
                attachment.name = fileName
                attachment.lifetime = .keepAlways
                add(attachment)
                let detail = fraction.map { String(format: "%.2f%% of pixels differ", $0 * 100) } ?? "size differs"
                XCTFail("\(fileName): does not match the reference (\(detail)). See the attachment.", file: file, line: line)
            }
        }
    }

    /// Renders in a window with the variant's appearance and text size, at a fixed width
    /// and the height the view asks for, scale 2.
    func render<V: View>(_ view: V, variant: Variant) -> UIImage? {
        let host = UIHostingController(rootView: view
            .environment(\.locale, Locale(identifier: "en_GB"))
            .environment(\.dynamicTypeSize, DynamicTypeSize(variant.category) ?? .large))
        host.view.backgroundColor = Theme.uiColor(.background)
        // No safe area: whether the window gets the status bar inset depends on when the
        // host app's scene is up, which made renders 54 pt taller in some runs.
        host.safeAreaRegions = []
        guard let window = try? UIWindow.forTest(size: CGSize(width: Self.width, height: 2_000)) else { return nil }
        window.overrideUserInterfaceStyle = variant.style
        window.traitOverrides.preferredContentSizeCategory = variant.category
        window.rootViewController = host
        window.isHidden = false

        let fitting = host.sizeThatFits(in: CGSize(width: Self.width, height: .greatestFiniteMagnitude))
        let size = CGSize(width: Self.width, height: max(1, ceil(fitting.height)))
        window.frame = CGRect(origin: .zero, size: size)
        host.view.frame = window.bounds
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            host.view.layer.render(in: context.cgContext)
        }
        window.isHidden = true
        window.rootViewController = nil
        return image
    }

    /// Share of pixels where a channel differs by more than 8/255; `nil` if sizes differ.
    func differingFraction(_ a: UIImage, _ b: UIImage) -> Double? {
        guard let ca = a.cgImage, let cb = b.cgImage, ca.width == cb.width, ca.height == cb.height else {
            return nil
        }
        func pixels(_ image: CGImage) -> [UInt8]? {
            var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
            let drawn: Bool = data.withUnsafeMutableBytes { buffer in
                guard let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height,
                                              bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                    return false
                }
                context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                return true
            }
            return drawn ? data : nil
        }
        guard let pa = pixels(ca), let pb = pixels(cb) else {
            return nil
        }
        var differing = 0
        var index = 0
        while index < pa.count {
            for channel in 0..<4 where abs(Int(pa[index + channel]) - Int(pb[index + channel])) > 8 {
                differing += 1
                break
            }
            index += 4
        }
        return Double(differing) / Double(pa.count / 4)
    }
}

extension UIWindow {
    /// In the scene of the host app, which may still be connecting when the first test runs.
    static func forTest(size: CGSize) throws -> UIWindow {
        func scene() -> UIWindowScene? {
            UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first
        }
        let limit = Date(timeIntervalSinceNow: 10)
        while scene() == nil, Date() < limit {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        let window = UIWindow(windowScene: try XCTUnwrap(scene(), "the host app has no scene"))
        window.frame = CGRect(origin: .zero, size: size)
        return window
    }
}
