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
@testable import ConnectStats
import RZUtils

/// Performance budgets of the modern list (issue #120, `designs/ui-modernization.md` §10):
/// - rebuilding the row models of a 10k-activity history: < 50 ms, off main
/// - main-thread work when a change is published: < 8 ms
///
/// The budgets hold for optimized code. A Debug (-Onone) test run is several times slower
/// for Swift, so there the test only guards against gross regressions (x10) and prints
/// the measured time; run the scheme with `-configuration Release` to check the budget.
class GCTestModernUIPerformance: XCTestCase {

    static let count = 10_000

    /// Invented history: 10k activities of 4 types, one every ~9 hours.
    static let activities: [GCActivity] = {
        let types = [GCActivityType.running(), GCActivityType.cycling(), GCActivityType.swimming(), GCActivityType.hiking()]
        let start = Date(timeIntervalSince1970: 1_796_040_000)
        var rv: [GCActivity] = []
        rv.reserveCapacity(count)
        for i in 0..<count {
            let act = GCActivity()
            act.activityId = "perf-\(i)"
            act.activityName = "Activity \(i)"
            act.date = start.addingTimeInterval(-Double(i) * 32_400 - Double(i % 7) * 60)
            act.changeActivityType(types[i % types.count])
            let distance = 3_000.0 + Double(i % 400) * 97.3
            let duration = 900.0 + Double(i % 500) * 13.1
            act.setSummaryField(.sumDistance, inStoreUnitValue: distance)
            act.setSummaryField(.sumDuration, inStoreUnitValue: duration)
            act.setSummaryField(.weightedMeanSpeed, inStoreUnitValue: distance / duration)
            act.setSummaryField(.weightedMeanHeartRate, inStoreUnitValue: 120.0 + Double(i % 50))
            rv.append(act)
        }
        return rv
    }()

    /// Invented nights over the same ten years.
    static let nights: [GarminHealthDay] = (0..<3_700).compactMap { i in
        GarminHealthDate.adding(-i, to: "2026-11-30").map { date in
            var day = GarminHealthDay(date: date)
            day.night = .recorded
            day.sleep = 25_000
            day.sleepEnd = 1_796_018_400 - Double(i) * 86_400
            return day
        }
    }

    var isOptimized: Bool { !_isDebugAssertConfiguration() }

    func best(of runs: Int, _ block: () -> Void) -> TimeInterval {
        var best = TimeInterval.infinity
        for _ in 0..<runs {
            let t0 = CFAbsoluteTimeGetCurrent()
            block()
            best = min(best, CFAbsoluteTimeGetCurrent() - t0)
        }
        return best
    }

    func testRowModelsFor10kActivitiesOffMain() {
        let activities = GCTestModernUIPerformance.activities
        let environment = ActivityListStore.BuildEnvironment(system: .metric,
                                                             locale: Locale(identifier: "en_GB"),
                                                             calendar: Calendar(identifier: .gregorian),
                                                             now: Date(timeIntervalSince1970: 1_796_040_000))
        final class Result { var elapsed = TimeInterval.infinity; var built = 0 }
        let result = Result()
        let done = expectation(description: "off main build")
        DispatchQueue.global(qos: .userInitiated).async {
            XCTAssertFalse(Thread.isMainThread)
            // With a night a day: they have the same budget
            let request = ActivityListStore.Request(nights: GCTestModernUIPerformance.nights)
            _ = ActivityListStore.build(activities, environment: environment, request: request) // warm up caches
            result.elapsed = self.best(of: 5) {
                result.built = ActivityListStore.build(activities, environment: environment, request: request).ids.count
            }
            done.fulfill()
        }
        wait(for: [done], timeout: 120)
        let elapsed = result.elapsed
        let built = result.built

        XCTAssertEqual(built, GCTestModernUIPerformance.count)
        let budget = isOptimized ? 0.050 : 0.500
        print(String(format: "ModernUI perf: %d row models in %.1f ms (%@ build, budget %.0f ms)",
                     built, elapsed * 1000, isOptimized ? "optimized" : "debug", budget * 1000))
        XCTAssertLessThan(elapsed, budget)
    }

    func testMainThreadWorkOnChange() {
        // What the list does on main when a rebuilt list is published: diffable snapshot
        // of 10k ids (row models are already built and indexed off main).
        let ids = (0..<GCTestModernUIPerformance.count).map { "perf-\($0)" }
        let elapsed = best(of: 5) {
            let snapshot = ModernActivityListViewController.snapshot(for: ids)
            XCTAssertEqual(snapshot.numberOfItems, ids.count)
        }
        let budget = isOptimized ? 0.008 : 0.080
        print(String(format: "ModernUI perf: main-thread snapshot of %d ids in %.2f ms (budget %.0f ms)",
                     ids.count, elapsed * 1000, budget * 1000))
        XCTAssertLessThan(elapsed, budget)
    }
}
