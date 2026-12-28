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

/// One day of Garmin's health data, by the date of waking up. Contract: `health_days` in
/// `designs/api-endpoints.md` of connectstats_server.
///
/// `nil` is a value that wasn't measured or isn't known, never 0. Times are seconds since 1970.
struct GarminHealthDay: Equatable, Sendable {
    enum Night: String, Sendable {
        case recorded
        /// The watch may still send it
        case notSynced = "not_synced"
        case noData = "no_data"
    }

    /// `YYYY-MM-DD`, Garmin's calendar date. It has no time zone: never turn it into a moment.
    let date: String
    /// `nil` for a value this version doesn't know
    var night: Night?
    /// The watch has sent the whole day: its values won't grow any more
    var isComplete = false
    /// Garmin's word for the sleep, as sent (`EXCELLENT`, `GOOD`, `FAIR`, `POOR`)
    var sleepQuality: String?

    var sleepStart: Double?
    var sleepEnd: Double?
    /// Time zone of the night: its times are shown with it, wherever the phone is now
    var sleepUTCOffset: Double?
    /// Without the time awake
    var sleep: Double?
    var deep: Double?
    var light: Double?
    var rem: Double?
    var awake: Double?
    var nap: Double?
    var sleepScore: Double?
    var hrv: Double?
    var respiration: Double?
    var skinTemperatureDeviation: Double?
    var spo2Average: Double?
    var spo2Min: Double?
    var restingHR: Double?
    var steps: Double?
    var stressAverage: Double?
    var bodyBatteryHigh: Double?
    var bodyBatteryLow: Double?
    var bodyBatteryAtWake: Double?

    init(date: String) {
        self.date = date
    }

    /// Every number of a day: its name, in the server's answer and as database column, and where
    /// it goes. A new one is added here (and gets its column by itself), never only in one place.
    static let numbers: [(name: String, path: WritableKeyPath<GarminHealthDay, Double?>)] = [
        ("sleep_start_ts", \.sleepStart),
        ("sleep_end_ts", \.sleepEnd),
        ("sleep_utc_offset_s", \.sleepUTCOffset),
        ("sleep_s", \.sleep),
        ("deep_s", \.deep),
        ("light_s", \.light),
        ("rem_s", \.rem),
        ("awake_s", \.awake),
        ("nap_s", \.nap),
        ("sleep_score", \.sleepScore),
        ("hrv_ms", \.hrv),
        ("respiration_brpm", \.respiration),
        ("skin_temp_deviation_c", \.skinTemperatureDeviation),
        ("spo2_avg_pct", \.spo2Average),
        ("spo2_min_pct", \.spo2Min),
        ("resting_hr_bpm", \.restingHR),
        ("steps", \.steps),
        ("stress_avg", \.stressAverage),
        ("body_battery_high", \.bodyBatteryHigh),
        ("body_battery_low", \.bodyBatteryLow),
        ("body_battery_at_wake", \.bodyBatteryAtWake),
    ]

    /// `nil` without a valid date
    init?(answer: [String: Any]) {
        guard let date = answer["date"] as? String, Self.isValid(date: date) else {
            return nil
        }
        self.init(date: date)
        night = (answer["night"] as? String).flatMap(Night.init(rawValue:))
        isComplete = Self.flag(answer["day_complete"])
        sleepQuality = (answer["sleep_quality"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        for (name, path) in Self.numbers {
            self[keyPath: path] = Self.number(answer[name])
        }
    }

    /// Whether anything was measured. The server also names days it has nothing for.
    var hasData: Bool {
        Self.numbers.contains { self[keyPath: $0.path] != nil }
    }

    static func isValid(date: String) -> Bool {
        let bytes = Array(date.utf8)
        guard bytes.count == 10 else { return false }
        return bytes.enumerated().allSatisfy { index, byte in
            index == 4 || index == 7 ? byte == UInt8(ascii: "-") : (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
        }
    }

    /// A number in a string is accepted too, as in the other answers of the server
    static func number(_ value: Any?) -> Double? {
        let rv = (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init)
        return rv.flatMap { $0.isFinite ? $0 : nil }
    }

    static func flag(_ value: Any?) -> Bool {
        number(value).map { $0 != 0 } ?? false
    }
}

/// One answer of `health_days`: what changed since a cursor.
struct GarminHealthPage {
    struct State: Equatable {
        let date: String
        let night: GarminHealthDay.Night?
        let isComplete: Bool
    }

    /// The days on the phone are to be deleted first
    let reset: Bool
    /// In the order they changed. Each replaces the whole earlier one
    let days: [GarminHealthDay]
    /// `night` and `day_complete` of the last weeks, days without any data included: they can
    /// change without the day being sent again
    let recent: [State]
    /// First day the server has
    let dataSince: String?
    let watchSyncedUntil: Double?
    let cursor: String
    let more: Bool

    /// `nil` for anything that isn't a whole answer: then nothing is stored
    init?(answer: [String: Any]) {
        guard let cursor = answer["cursor"] as? String, !cursor.isEmpty,
              let days = answer["days"] as? [Any] else {
            return nil
        }
        self.cursor = cursor
        self.days = days.compactMap { ($0 as? [String: Any]).flatMap(GarminHealthDay.init(answer:)) }
        reset = GarminHealthDay.flag(answer["reset"])
        more = GarminHealthDay.flag(answer["more"])
        dataSince = answer["data_since"] as? String
        watchSyncedUntil = GarminHealthDay.number(answer["watch_synced_until_ts"])
        recent = (answer["recent"] as? [Any] ?? []).compactMap { entry in
            guard let entry = entry as? [String: Any], let day = GarminHealthDay(answer: entry) else { return nil }
            return State(date: day.date, night: day.night, isComplete: day.isComplete)
        }
    }
}

/// One answer of `health_day`: the curves of a day, for its screen.
struct GarminHealthDetail: Equatable, Sendable {
    enum Stage: String, Sendable {
        case deep, light, rem, awake
        /// The watch couldn't tell
        case unmeasurable
    }

    struct Block: Equatable, Sendable {
        let stage: Stage
        let start: Double
        let end: Double
    }

    struct Point: Equatable, Sendable {
        let time: Double
        let value: Double
    }

    let day: GarminHealthDay
    let dayStart: Double?
    /// Time zone of the day, for its curves. The night has its own (`GarminHealthDay.sleepUTCOffset`)
    let dayUTCOffset: Double?
    /// How far the watch has sent the day
    let dataUntil: Double?
    /// In time order, without the ones this version doesn't know
    let stages: [Block]
    /// Starts with the night, so on the evening before
    let bodyBattery: [Point]

    init?(answer: [String: Any]) {
        guard let entry = answer["day"] as? [String: Any], let day = GarminHealthDay(answer: entry) else { return nil }
        self.day = day
        dayStart = GarminHealthDay.number(answer["day_start_ts"])
        dayUTCOffset = GarminHealthDay.number(answer["day_utc_offset_s"])
        dataUntil = GarminHealthDay.number(answer["day_data_until_ts"])
        stages = (answer["sleep_stages"] as? [Any] ?? []).compactMap { entry -> Block? in
            guard let entry = entry as? [String: Any],
                  let stage = (entry["stage"] as? String).flatMap(Stage.init(rawValue:)),
                  let start = GarminHealthDay.number(entry["start_ts"]), let end = GarminHealthDay.number(entry["end_ts"]),
                  end > start else { return nil }
            return Block(stage: stage, start: start, end: end)
        }.sorted { $0.start < $1.start }
        bodyBattery = (answer["body_battery"] as? [Any] ?? []).compactMap { entry -> Point? in
            guard let pair = entry as? [Any], pair.count == 2,
                  let time = GarminHealthDay.number(pair[0]), let value = GarminHealthDay.number(pair[1]) else { return nil }
            return Point(time: time, value: value)
        }.sorted { $0.time < $1.time }
    }
}

/// Averages of the app over the last 7 or 28 days. Definition and test cases are shared with the
/// server (`setup/health_cases/` there): the mean of the values present in the days ending with
/// `date`, rounded to one decimal, with how many there are. Ours, never Garmin's "HRV Status".
struct GarminHealthAverage: Equatable, Sendable {
    /// `nil` when no day has a value
    let value: Double?
    let count: Int

    init(_ path: KeyPath<GarminHealthDay, Double?>, of days: [GarminHealthDay], over length: Int, endingWith date: String) {
        guard let first = GarminHealthDate.adding(1 - length, to: date) else {
            value = nil
            count = 0
            return
        }
        // Dates in this format sort as text
        let values = days.filter { $0.date >= first && $0.date <= date }.compactMap { $0[keyPath: path] }
        count = values.count
        value = values.isEmpty ? nil : (values.reduce(0, +) / Double(values.count) * 10).rounded() / 10
    }
}

/// `YYYY-MM-DD` dates. The calculations are in UTC, which has no clock change to skip a day on.
enum GarminHealthDate {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    /// Noon UTC of the date, to format it with a UTC formatter
    static func noon(_ date: String) -> Date? {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard GarminHealthDay.isValid(date: date), parts.count == 3 else { return nil }
        return utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    static func adding(_ days: Int, to date: String) -> String? {
        noon(date).map { string($0.addingTimeInterval(Double(days) * 86_400), in: utc.timeZone) }
    }

    static func days(from: String, to: String) -> Int? {
        guard let a = noon(from), let b = noon(to) else { return nil }
        return Int((b.timeIntervalSince(a) / 86_400).rounded())
    }

    /// The date it is at a moment, in a time zone
    static func string(_ moment: Date, in timeZone: TimeZone) -> String {
        let local = moment.addingTimeInterval(Double(timeZone.secondsFromGMT(for: moment)))
        let parts = utc.dateComponents([.year, .month, .day], from: local)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
