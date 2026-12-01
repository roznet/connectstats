//  MIT License
//
//  Created on 30/11/2026 for ConnectStats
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
import RZUtils

// MARK: - Input

/// What the builder needs from one `GCActivity`, read once so the builder itself is a pure
/// function of plain values and can be tested without a database.
struct ActivityRowInput {
    let id: String
    let date: Date
    let name: String
    let typeKey: String
    let primaryTypeKey: String
    let typeDisplayName: String
    let isDay: Bool
    let isPacePreferred: Bool
    let distance: GCNumberWithUnit?
    let duration: GCNumberWithUnit?
    let speed: GCNumberWithUnit?
    let heartRate: GCNumberWithUnit?
    let elevationGain: GCNumberWithUnit?
    let power: GCNumberWithUnit?
    /// `skipAlways`: the user chose to ignore it in stats ("Ignore" action).
    var isSkipped: Bool = false
}

extension ActivityRowInput {

    /// `GCField` lookups per activity type, so 10k activities do 6 lookups per type
    /// instead of 6 per activity.
    struct FieldLookup {
        private var cache: [String: [gcFieldFlag: GCField]] = [:]

        mutating func field(_ flag: gcFieldFlag, activityType: String) -> GCField? {
            if let field = cache[activityType]?[flag] {
                return field
            }
            guard let field = GCField(for: flag, andActivityType: activityType) else {
                return nil
            }
            cache[activityType, default: [:]][flag] = field
            return field
        }
    }

    init(activity: GCActivity, fields: inout FieldLookup) {
        let type = activity.activityTypeDetail
        let typeKey = activity.activityType
        let isDay = typeKey == GC_TYPE_DAY

        func value(_ flag: gcFieldFlag) -> GCNumberWithUnit? {
            guard let field = fields.field(flag, activityType: typeKey) else {
                return nil
            }
            return activity.numberWithUnit(for: field)
        }

        self.init(
            id: activity.activityId,
            date: activity.date,
            name: activity.displayName,
            typeKey: type.key,
            primaryTypeKey: type.primary().key,
            typeDisplayName: type.displayName(),
            isDay: isDay,
            isPacePreferred: type.isPacePreferred(),
            distance: value(.sumDistance),
            duration: value(.sumDuration),
            // On day rows these flags carry health data (floors, cycling distance,
            // steps), see GCFieldsDefs.h, so a day row only reads distance and duration.
            speed: isDay ? nil : value(.weightedMeanSpeed),
            heartRate: isDay ? nil : value(.weightedMeanHeartRate),
            elevationGain: isDay ? nil : value(.altitudeMeters),
            power: isDay ? nil : value(.power),
            isSkipped: activity.skipAlways
        )
    }

    static func inputs(for activities: [GCActivity]) -> [ActivityRowInput] {
        var fields = FieldLookup()
        return activities.map { ActivityRowInput(activity: $0, fields: &fields) }
    }
}

// MARK: - Strings

/// Localized labels for the row, resolved once per build from the locale's language.
struct ActivityRowStrings: Hashable {
    let distance: String
    let duration: String
    let pace: String
    let speed: String
    let heartRate: String
    let elevation: String
    let power: String
    let today: String
    let yesterday: String

    static func forLocale(_ locale: Locale, in base: Bundle = .main) -> ActivityRowStrings {
        let bundle = L10n.bundle(for: locale, in: base)
        func s(_ key: String) -> String { L10n.string(key, bundle: bundle) }
        return ActivityRowStrings(
            distance: s("ui.metric.distance"),
            duration: s("ui.metric.duration"),
            pace: s("ui.metric.pace"),
            speed: s("ui.metric.speed"),
            heartRate: s("ui.metric.heartrate.short"),
            elevation: s("ui.metric.elevation.short"),
            power: s("ui.metric.power.short"),
            today: s("ui.date.today"),
            yesterday: s("ui.date.yesterday")
        )
    }
}

/// Localized strings for an explicit locale. `String(localized:)` follows the app's
/// language only; builders take a locale so en and fr can be tested side by side.
enum L10n {
    static func bundle(for locale: Locale, in base: Bundle = .main) -> Bundle {
        guard let code = locale.language.languageCode?.identifier,
              let path = base.path(forResource: code, ofType: "lproj"),
              let bundle = Bundle(path: path) else {
            return base
        }
        return bundle
    }

    static func string(_ key: String, bundle: Bundle = .main) -> String {
        bundle.localizedString(forKey: key, value: nil, table: nil)
    }
}

// MARK: - Builder

/// Pure builder `(inputs, unit system, locale, now) -> [ActivityRowModel]`.
///
/// `now` is explicit so "Today" / "Yesterday" and the year shown are testable. Safe to
/// run off the main thread: it only reads its inputs.
struct ActivityRowBuilder {
    let system: gcUnitSystem
    let locale: Locale
    let calendar: Calendar
    let now: Date
    let strings: ActivityRowStrings

    init(system: gcUnitSystem, locale: Locale, calendar: Calendar, now: Date, strings: ActivityRowStrings? = nil) {
        self.system = system
        self.locale = locale
        var calendar = calendar
        calendar.locale = locale
        self.calendar = calendar
        self.now = now
        self.strings = strings ?? ActivityRowStrings.forLocale(locale)
    }

    func rows(for inputs: [ActivityRowInput]) -> [ActivityRowModel] {
        let context = Context(builder: self)
        return inputs.map { context.row(for: $0) }
    }

    func row(for input: ActivityRowInput) -> ActivityRowModel {
        Context(builder: self).row(for: input)
    }

    /// Per-build state: the formatter and date caches. Date formatting is the slowest
    /// step, so day and time-of-day strings are formatted once and reused.
    private final class Context {
        let builder: ActivityRowBuilder
        let formatter: MetricFormatter
        let dayFormatter: DateFormatter
        let dayWithYearFormatter: DateFormatter
        let timeFormatter: DateFormatter
        let todayKey: Int
        let currentYear: Int
        var dayCache: [Int: String] = [:]
        var timeCache: [Int: String] = [:]

        init(builder: ActivityRowBuilder) {
            self.builder = builder
            self.formatter = MetricFormatter(system: builder.system, locale: builder.locale)
            func make(_ template: String?) -> DateFormatter {
                let f = DateFormatter()
                f.locale = builder.locale
                f.calendar = builder.calendar
                f.timeZone = builder.calendar.timeZone
                if let template = template {
                    f.setLocalizedDateFormatFromTemplate(template)
                } else {
                    f.dateStyle = .none
                    f.timeStyle = .short
                }
                return f
            }
            self.dayFormatter = make("EEEdMMM")
            self.dayWithYearFormatter = make("EEEdMMMy")
            self.timeFormatter = make(nil)
            self.todayKey = Context.dayKey(builder.now, timeZone: builder.calendar.timeZone)
            self.currentYear = builder.calendar.component(.year, from: builder.now)
        }

        /// Days since 1970 in the calendar's time zone: a cheap cache key.
        static func dayKey(_ date: Date, timeZone: TimeZone) -> Int {
            let local = date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))
            return Int((local / 86_400).rounded(.down))
        }

        func dayText(_ date: Date, key: Int) -> String {
            if key == todayKey { return builder.strings.today }
            if key == todayKey - 1 { return builder.strings.yesterday }
            if let cached = dayCache[key] { return cached }
            let sameYear = builder.calendar.component(.year, from: date) == currentYear
            let text = (sameYear ? dayFormatter : dayWithYearFormatter).string(from: date)
            dayCache[key] = text
            return text
        }

        func timeText(_ date: Date) -> String {
            let local = date.timeIntervalSince1970 + Double(builder.calendar.timeZone.secondsFromGMT(for: date))
            let minuteOfDay = Int((local / 60).rounded(.down)) % 1_440
            let key = minuteOfDay < 0 ? minuteOfDay + 1_440 : minuteOfDay
            if let cached = timeCache[key] { return cached }
            let text = timeFormatter.string(from: date)
            timeCache[key] = text
            return text
        }

        /// A value worth showing. Zero is treated as missing, as in the legacy list:
        /// a 0 km treadmill run or 0 bpm is an absent sensor, not a measurement.
        func metric(_ number: GCNumberWithUnit?) -> FormattedMetric? {
            guard let number = number, number.value > 0 else {
                return nil
            }
            return formatter.format(number)
        }

        func row(for input: ActivityRowInput) -> ActivityRowModel {
            let strings = builder.strings
            let key = Context.dayKey(input.date, timeZone: builder.calendar.timeZone)
            let day = dayText(input.date, key: key)
            let subtitle = input.isDay ? day : "\(day) · \(timeText(input.date))"

            let trimmed = input.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = trimmed.isEmpty ? input.typeDisplayName : trimmed

            var primary = [
                ActivityRowModel.Metric(caption: strings.distance, value: metric(input.distance)),
                ActivityRowModel.Metric(caption: strings.duration, value: metric(input.duration)),
            ]
            if !input.isDay {
                primary.append(ActivityRowModel.Metric(caption: input.isPacePreferred ? strings.pace : strings.speed,
                                                       value: metric(input.speed)))
            }

            var secondary: [ActivityRowModel.Metric] = []
            for (caption, number) in [(strings.heartRate, input.heartRate),
                                      (strings.elevation, input.elevationGain),
                                      (strings.power, input.power)] {
                if let value = metric(number) {
                    secondary.append(ActivityRowModel.Metric(caption: caption, value: value))
                }
            }

            var spoken = [title, subtitle, input.typeDisplayName]
            for m in primary + secondary {
                if let value = m.value {
                    spoken.append("\(m.caption) \(value.text)")
                }
            }

            return ActivityRowModel(
                id: input.id,
                title: title,
                subtitle: subtitle,
                typeName: input.typeDisplayName,
                sport: Theme.Sport(typeKey: input.typeKey, primaryTypeKey: input.primaryTypeKey),
                symbolName: Theme.symbolName(typeKey: input.typeKey, primaryTypeKey: input.primaryTypeKey),
                isDay: input.isDay,
                primary: primary,
                secondary: secondary,
                accessibilityLabel: spoken.joined(separator: ", "),
                isSkipped: input.isSkipped
            )
        }
    }
}
