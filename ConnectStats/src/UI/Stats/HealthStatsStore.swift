//  MIT License
//
//  Created on 25/12/2026 for ConnectStats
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

import Foundation
import Observation
import RZUtils

/// Health as a choice beside the sports of the Stats tab. Apart from `StatsControls`, whose sport is
/// handed to the legacy engine: health is no sport.
@MainActor
@Observable
final class HealthStatsStore {

    struct Weight: Equatable {
        let value: String
        let date: String
        /// Its card. `nil` in tests without a measure
        var number: NumberRef?
    }

    /// There are Garmin days to show: only then is Health offered
    private(set) var isAvailable = false
    private(set) var model: HealthStatsModel?
    /// Apple Health's latest, whatever the range
    private(set) var weight: Weight?
    var range: HealthStatsModel.Range = .fourWeeks {
        didSet { if range != oldValue { rebuild() } }
    }
    private var isChosen = false

    /// Health is on screen instead of a sport
    var isShown: Bool { isChosen && isAvailable }

    @ObservationIgnored private let days: () -> [GarminHealthDay]
    @ObservationIgnored private let latestWeight: () -> Weight?
    @ObservationIgnored private let now: () -> Date

    init(days: @escaping () -> [GarminHealthDay], latestWeight: @escaping () -> Weight? = { nil },
         now: @escaping () -> Date = { Date() }) {
        self.days = days
        self.latestWeight = latestWeight
        self.now = now
    }

    /// The Garmin days of the current login. Empty when health is off.
    static func currentDays() -> [GarminHealthDay] {
        GarminHealth.shared.days
    }

    /// The Garmin days of the current login and Apple Health's weight.
    static func current() -> HealthStatsStore {
        HealthStatsStore(days: currentDays,
                         latestWeight: {
            let health = GCAppGlobal.health()
            guard health.hasHealthData(), let measure = health.measure(for: Date(), field: GCHealthMeasure.weight()),
                  let value = measure.value, let date = measure.date,
                  let text = MetricFormatter(system: GCUnit.getGlobalSystem(), locale: .autoupdatingCurrent).format(value) else { return nil }
            return Weight(value: text.text, date: date.formatted(date: .abbreviated, time: .omitted),
                          number: measure.field.map { NumberRef(fieldKey: $0.key, typeKey: $0.activityType, place: .measure(date: date)) })
        })
    }

    func show(_ shown: Bool) {
        isChosen = shown
        rebuild()
    }

    func rebuild() {
        let days = self.days()
        isAvailable = days.contains { $0.hasData }
        guard isShown else {
            model = nil
            return
        }
        weight = latestWeight()
        model = HealthStatsBuilder(locale: .autoupdatingCurrent, calendar: GCAppGlobal.calculationCalendar(), now: now())
            .model(days: days, range: range)
    }
}
