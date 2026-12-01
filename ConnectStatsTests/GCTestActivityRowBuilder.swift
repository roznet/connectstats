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

/// ActivityRowBuilder and MetricFormatter (issue #120). Inputs are invented values,
/// no database: the builder is a pure function of its inputs.
class GCTestActivityRowBuilder: XCTestCase {

    let en = Locale(identifier: "en_GB")
    let fr = Locale(identifier: "fr_FR")
    var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        return c
    }
    /// Monday 30 Nov 2026, 12:00 UTC.
    let now = Date(timeIntervalSince1970: 1_796_040_000)

    func date(_ daysAgo: Double, hour: Double = 7.7) -> Date {
        let midnight = utc.startOfDay(for: now)
        return midnight.addingTimeInterval(-daysAgo * 86_400 + hour * 3_600)
    }

    func nu(_ unit: String, _ value: Double) -> GCNumberWithUnit {
        GCNumberWithUnit(name: unit, andValue: value)
    }

    func input(id: String = "a1",
               date: Date? = nil,
               name: String = "Morning Run",
               type: String = GC_TYPE_RUNNING,
               typeName: String = "Running",
               pace: Bool = true,
               isDay: Bool = false,
               distance: GCNumberWithUnit? = GCNumberWithUnit(name: "kilometer", andValue: 21.1),
               duration: GCNumberWithUnit? = GCNumberWithUnit(name: "second", andValue: 6_330),
               speed: GCNumberWithUnit? = GCNumberWithUnit(name: "minperkm", andValue: 5.0),
               heartRate: GCNumberWithUnit? = GCNumberWithUnit(name: "bpm", andValue: 152),
               elevation: GCNumberWithUnit? = GCNumberWithUnit(name: "meterelevation", andValue: 1_234),
               power: GCNumberWithUnit? = nil) -> ActivityRowInput {
        ActivityRowInput(id: id, date: date ?? self.date(0), name: name,
                         typeKey: type, primaryTypeKey: type, typeDisplayName: typeName,
                         isDay: isDay, isPacePreferred: pace,
                         distance: distance, duration: duration, speed: speed,
                         heartRate: heartRate, elevationGain: elevation, power: power)
    }

    func builder(_ system: gcUnitSystem = .metric, _ locale: Locale? = nil) -> ActivityRowBuilder {
        ActivityRowBuilder(system: system, locale: locale ?? en, calendar: utc, now: now)
    }

    func metric(_ row: ActivityRowModel, _ caption: String) -> FormattedMetric? {
        (row.primary + row.secondary).first { $0.caption == caption }?.value
    }

    // MARK: - MetricFormatter

    func testFormatterPlainUnitsFollowLocale() {
        let metricEn = MetricFormatter(system: .metric, locale: en)
        let metricFr = MetricFormatter(system: .metric, locale: fr)

        XCTAssertEqual(metricEn.format(nu("kilometer", 21.1)), FormattedMetric(value: "21.1", unit: "km"))
        XCTAssertEqual(metricFr.format(nu("kilometer", 21.1)), FormattedMetric(value: "21,1", unit: "km"))
        // two digits under ~12.6 (GCUnit gcUnitFormatTwoDigit)
        XCTAssertEqual(metricEn.format(nu("kilometer", 5.0))?.value, "5.00")
        XCTAssertEqual(metricFr.format(nu("kilometer", 5.0))?.value, "5,00")
        XCTAssertEqual(metricEn.format(nu("bpm", 152))?.text, "152 bpm")
        XCTAssertEqual(metricFr.format(nu("bpm", 152))?.text, "152 bpm")
        XCTAssertEqual(metricEn.format(nu("kph", 30.4))?.value, "30.4")
        XCTAssertEqual(metricFr.format(nu("kph", 30.4))?.value, "30,4")

        // Grouping above 1000, with the locale's separator (not the device's)
        // Elevation is stored as meterelevation; plain "meter" compounds into km above 1000 (GCUnit).
        XCTAssertEqual(metricEn.format(nu("meterelevation", 1_234))?.value, "1\(en.groupingSeparator!)234")
        XCTAssertEqual(metricFr.format(nu("meterelevation", 1_234))?.value, "1\(fr.groupingSeparator!)234")
        XCTAssertEqual(metricEn.format(nu("meterelevation", 345))?.value, "345")
    }

    func testFormatterMatchesGCUnitDigits() {
        // Same digits as the legacy UI for plain units, in an en locale.
        let formatter = MetricFormatter(system: .metric, locale: Locale(identifier: "en_US_POSIX"))
        for (unit, value) in [("kilometer", 0.43), ("kilometer", 9.87), ("kilometer", 42.195),
                              ("kph", 7.5), ("bpm", 61), ("watt", 245), ("meter", 12)] {
            let number = nu(unit, value)
            XCTAssertEqual(formatter.format(number)?.value, number.formatDoubleNoUnits(), "\(unit) \(value)")
        }
    }

    func testFormatterMatchesGCUnitDigitsSweep() {
        // A sweep of values under 1000 (above it GCUnit groups with the device's locale):
        // the Swift path must print the same digits as GCUnit, the legacy UI.
        let formatter = MetricFormatter(system: .metric, locale: Locale(identifier: "en_US_POSIX"))
        var mismatches: [String] = []
        var compared = 0
        for unit in ["kilometer", "kph", "bpm", "watt", "meterelevation"] {
            for i in 0..<4_000 {
                let value = Double(i) * 0.2437 + Double(i % 13) * 0.0011
                let number = nu(unit, value)
                compared += 1
                let swift = formatter.format(number)?.value
                let legacy = number.formatDoubleNoUnits()
                if swift != legacy {
                    mismatches.append("\(unit) \(value): \(swift ?? "nil") vs \(legacy)")
                }
            }
        }
        XCTAssertEqual(compared, 20_000)
        XCTAssertTrue(mismatches.isEmpty, "\(mismatches.count) mismatches: \(mismatches.prefix(10))")
    }

    func testFormatterDelegatesTimeUnitsToGCUnit() {
        for locale in [en, fr] {
            let formatter = MetricFormatter(system: .metric, locale: locale)
            for number in [nu("second", 6_330), nu("second", 45), nu("minperkm", 5.5)] {
                let formatted = formatter.format(number)
                let components = number.formatComponents()
                XCTAssertEqual(formatted?.value, components.first, "\(number) \(locale.identifier)")
                XCTAssertFalse(formatted?.value.contains(",") ?? true)
            }
        }
    }

    func testFormatterImperialConversion() {
        let imperial = MetricFormatter(system: .imperial, locale: en)
        // 21.1 km = 13.11 mi
        XCTAssertEqual(imperial.format(nu("kilometer", 21.1)), FormattedMetric(value: "13.1", unit: "mi"))
        let pace = nu("minperkm", 5.0)
        let expected = pace.convert(to: gcUnitSystem.imperial)
        XCTAssertEqual(imperial.format(pace)?.unit, expected.unit.abbr)
        XCTAssertNotEqual(expected.unit.key, pace.unit.key)
    }

    func testFormatterInvalidValues() {
        let formatter = MetricFormatter(system: .metric, locale: en)
        XCTAssertNil(formatter.format(nu("kilometer", .nan)))
        XCTAssertNil(formatter.format(nu("minperkm", .infinity)))
    }

    // MARK: - Builder

    func testRowMetricEnglish() throws {
        let row = try XCTUnwrap(builder(.metric, en).rows(for: [input()]).first)
        XCTAssertEqual(row.id, "a1")
        XCTAssertEqual(row.title, "Morning Run")
        XCTAssertEqual(row.typeName, "Running")
        XCTAssertEqual(row.sport, .running)
        XCTAssertEqual(row.symbolName, "figure.run")
        XCTAssertFalse(row.isDay)
        XCTAssertEqual(row.primary.map(\.caption), ["Distance", "Duration", "Pace"])
        XCTAssertEqual(row.secondary.map(\.caption), ["HR", "Elev."])
        XCTAssertEqual(metric(row, "Distance"), FormattedMetric(value: "21.1", unit: "km"))
        XCTAssertEqual(metric(row, "HR")?.text, "152 bpm")
        XCTAssertEqual(metric(row, "Duration")?.value, nu("second", 6_330).formatComponents().first)
        XCTAssertTrue(row.subtitle.hasPrefix("Today · "), row.subtitle)
        XCTAssertTrue(row.accessibilityLabel.contains("Distance 21.1 km"), row.accessibilityLabel)
    }

    func testRowMetricFrench() throws {
        let row = try XCTUnwrap(builder(.metric, fr).rows(for: [input()]).first)
        XCTAssertEqual(row.primary.map(\.caption), ["Distance", "Durée", "Allure"])
        XCTAssertEqual(row.secondary.map(\.caption), ["FC", "D+"])
        XCTAssertEqual(metric(row, "Distance"), FormattedMetric(value: "21,1", unit: "km"))
        XCTAssertEqual(metric(row, "D+")?.value, "1\(fr.groupingSeparator!)234")
        XCTAssertTrue(row.subtitle.hasPrefix("Aujourd’hui · "), row.subtitle)
    }

    func testRowImperial() throws {
        for locale in [en, fr] {
            let row = try XCTUnwrap(builder(.imperial, locale).rows(for: [input()]).first)
            let distance = try XCTUnwrap(row.primary[0].value)
            XCTAssertEqual(distance.unit, "mi")
            XCTAssertEqual(distance.value, locale == fr ? "13,1" : "13.1")
            // pace converted to the imperial pace unit
            let pace = try XCTUnwrap(row.primary[2].value)
            XCTAssertEqual(pace.unit, nu("minperkm", 5).convert(to: gcUnitSystem.imperial).unit.abbr)
        }
    }

    func testSpeedCaptionForSpeedSports() throws {
        let ride = input(type: GC_TYPE_CYCLING, typeName: "Cycling", pace: false, speed: nu("kph", 30.4))
        let rowEn = try XCTUnwrap(builder(.metric, en).rows(for: [ride]).first)
        let rowFr = try XCTUnwrap(builder(.metric, fr).rows(for: [ride]).first)
        XCTAssertEqual(rowEn.primary[2].caption, "Speed")
        XCTAssertEqual(rowFr.primary[2].caption, "Vitesse")
        XCTAssertEqual(rowFr.primary[2].value, FormattedMetric(value: "30,4", unit: "km/h"))
        XCTAssertEqual(rowEn.sport, .cycling)
    }

    func testMissingFieldsAreNotZero() throws {
        let sparse = input(name: "  ",
                           distance: nil,
                           duration: nu("second", 1_800),
                           speed: nu("minperkm", .infinity),
                           heartRate: nu("bpm", 0),
                           elevation: nil,
                           power: nil)
        let row = try XCTUnwrap(builder().rows(for: [sparse]).first)
        // Primary slots are fixed, values absent
        XCTAssertEqual(row.primary.count, 3)
        XCTAssertNil(row.primary[0].value)
        XCTAssertNotNil(row.primary[1].value)
        XCTAssertNil(row.primary[2].value)
        // Secondary only lists what exists: 0 bpm is a missing sensor
        XCTAssertTrue(row.secondary.isEmpty)
        // Blank name falls back to the type name
        XCTAssertEqual(row.title, "Running")
        XCTAssertFalse(row.accessibilityLabel.contains("Distance"))

        let zeroDistance = try XCTUnwrap(builder().rows(for: [input(distance: nu("kilometer", 0))]).first)
        XCTAssertNil(zeroDistance.primary[0].value)
    }

    func testEmptyAndSingleHistory() {
        XCTAssertTrue(builder().rows(for: []).isEmpty)
        let rows = builder().rows(for: [input(id: "only")])
        XCTAssertEqual(rows.map(\.id), ["only"])
    }

    func testDayRowIsGeneric() throws {
        let day = input(id: "day1", name: "", type: GC_TYPE_DAY, typeName: "Day", isDay: true,
                        distance: nu("kilometer", 8.2), duration: nu("second", 3_600),
                        speed: nil, heartRate: nil, elevation: nil, power: nil)
        let row = try XCTUnwrap(builder().rows(for: [day]).first)
        XCTAssertTrue(row.isDay)
        XCTAssertEqual(row.primary.map(\.caption), ["Distance", "Duration"])
        XCTAssertTrue(row.secondary.isEmpty)
        XCTAssertEqual(row.title, "Day")
        XCTAssertEqual(row.subtitle, "Today", "day rows show the date only")
        XCTAssertEqual(row.sport, .other)
    }

    func testDatesRelativeToNow() throws {
        let rows = builder(.metric, en).rows(for: [
            input(id: "today", date: date(0)),
            input(id: "yesterday", date: date(1)),
            input(id: "lastweek", date: date(6)),
            input(id: "lastyear", date: date(400)),
        ])
        XCTAssertTrue(rows[0].subtitle.hasPrefix("Today · "))
        XCTAssertTrue(rows[1].subtitle.hasPrefix("Yesterday · "))

        let sameYear = DateFormatter()
        sameYear.locale = en
        sameYear.timeZone = utc.timeZone
        sameYear.setLocalizedDateFormatFromTemplate("EEEdMMM")
        XCTAssertTrue(rows[2].subtitle.hasPrefix(sameYear.string(from: date(6)) + " · "), rows[2].subtitle)
        XCTAssertFalse(rows[2].subtitle.contains("2026"))
        XCTAssertTrue(rows[3].subtitle.contains("2025"), rows[3].subtitle)

        // Same activities, a day later: today becomes yesterday
        let later = ActivityRowBuilder(system: .metric, locale: en, calendar: utc, now: now.addingTimeInterval(86_400))
        XCTAssertTrue(later.rows(for: [input(date: date(0))])[0].subtitle.hasPrefix("Yesterday · "))
    }

    func testTimeOfDayCacheUsesCalendarTimeZone() throws {
        var paris = utc
        paris.timeZone = TimeZone(identifier: "Europe/Paris")!
        // 07:42 UTC is 08:42 in Paris in winter
        let b = ActivityRowBuilder(system: .metric, locale: en, calendar: paris, now: now)
        let rows = b.rows(for: [input(id: "x", date: date(3, hour: 7.7)), input(id: "y", date: date(4, hour: 7.7))])
        XCTAssertTrue(rows[0].subtitle.hasSuffix("08:42"), rows[0].subtitle)
        XCTAssertTrue(rows[1].subtitle.hasSuffix("08:42"), rows[1].subtitle)
    }

    func testInputFromActivitySkipsHealthFlagsOnDayRows() throws {
        let day = GCActivity()
        day.activityId = "day-test"
        day.date = date(2)
        day.changeActivityType(GCActivityType.day())
        day.setSummaryField(.sumDistance, inStoreUnitValue: 5_000)

        let run = GCActivity()
        run.activityId = "run-test"
        run.date = date(2)
        run.changeActivityType(GCActivityType.running())
        run.setSummaryField(.sumDistance, inStoreUnitValue: 10_000)
        run.setSummaryField(.sumDuration, inStoreUnitValue: 3_000)
        run.setSummaryField(.weightedMeanSpeed, inStoreUnitValue: 10_000.0 / 3_000.0)

        let inputs = ActivityRowInput.inputs(for: [day, run])
        XCTAssertTrue(inputs[0].isDay)
        XCTAssertNil(inputs[0].power)
        XCTAssertNil(inputs[0].elevationGain)
        XCTAssertNil(inputs[0].speed)
        XCTAssertFalse(inputs[1].isDay)
        XCTAssertEqual(inputs[1].distance?.convert(to: GCUnit.meter()).value ?? 0, 10_000, accuracy: 0.01)
        XCTAssertNotNil(inputs[1].speed)

        let rows = builder().rows(for: inputs)
        XCTAssertEqual(rows.map(\.id), ["day-test", "run-test"])
        XCTAssertEqual(rows[1].primary[0].value?.text, "10.00 km")
    }
}
