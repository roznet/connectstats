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

/// The Day screen: what Garmin has for one date, with the activities of that day
/// (`designs/ui-modern-foundation.md`, "Day screen"). Texts and chart values only.
struct HealthDayModel {
    struct StageTime: Identifiable {
        let stage: NightRowModel.Stage
        let name: String
        let text: String
        var id: NightRowModel.Stage { stage }
    }

    struct StageBlock: Identifiable {
        let id: Int
        let stage: NightRowModel.Stage
        let start: Double
        let end: Double
    }

    struct Night {
        let duration: String
        /// "23:10 to 06:48", on the clock of the night
        let times: String
        let score: String?
        /// Says that score and word are Garmin's: "Garmin · Good"
        let scoreCaption: String
        let stageTimes: [StageTime]
        /// Stages through the night. Empty until the curves are there
        let blocks: [StageBlock]
        let nap: String?
    }

    struct Tile: Identifiable {
        let id: String
        let caption: String
        let value: String
        let unit: String
        let detail: String
    }

    struct Battery {
        struct Point: Identifiable {
            let id: Int
            /// Points of one piece are joined by a line: nothing is drawn where nothing was measured
            let piece: Int
            let time: Double
            let value: Double
        }

        struct Band: Identifiable {
            let id: String
            let start: Double
            let end: Double
            let name: String
            /// nil for the night
            let sport: Theme.Sport?
        }

        struct Tick: Identifiable {
            let time: Double
            let label: String
            var id: Double { time }
        }

        let points: [Point]
        /// Those a line can't show, as they are a piece on their own
        var lonePoints: [Point] {
            Dictionary(grouping: points, by: \.piece).values.filter { $0.count == 1 }.flatMap { $0 }.sorted { $0.time < $1.time }
        }
        let night: Band?
        let activities: [Band]
        let ticks: [Tick]
        let start: Double
        let end: Double
        /// "33 at 21:00"
        let last: String
        let wake: (time: Double, value: Double, label: String)?
        let accessibilityLabel: String
    }

    let title: String
    let subtitle: String
    /// The day isn't over, or not wholly sent
    let note: String?
    let night: Night?
    /// Instead of `night`
    let nightMessage: String?
    let tiles: [Tile]
    let battery: Battery?
}

/// An activity as the Body Battery chart marks it
struct HealthDayActivity {
    let id: String
    let name: String
    let sport: Theme.Sport
    let start: Double
    let duration: Double
}

/// Pure builder of the Day screen.
struct HealthDayBuilder {
    /// Two measures further apart than this aren't joined (the watch was off the wrist)
    static let longestGap: Double = 30 * 60

    let locale: Locale
    let calendar: Calendar
    let now: Date
    /// °F instead of °C
    var fahrenheit = false

    /// - Parameters:
    ///   - days: every synced day, for the averages
    ///   - detail: the curves, when they could be had
    func model(date: String, days: [GarminHealthDay], detail: GarminHealthDetail?, activities: [HealthDayActivity]) -> HealthDayModel {
        let strings = HealthStrings(locale: locale)
        let day = days.first { $0.date == date } ?? detail?.day ?? GarminHealthDay(date: date)
        let today = GarminHealthDate.string(now, in: calendar.timeZone)

        var title = longDate(date, "EEEE")
        if date == today { title = strings.today }
        if date == GarminHealthDate.adding(-1, to: today) { title = strings.yesterday }

        var note: String?
        if date == today {
            note = strings.text("ui.day.note.today")
        } else if !day.isComplete, day.hasData {
            note = strings.text("ui.day.note.incomplete")
        }

        let night = self.night(day, detail: detail, strings: strings)
        return HealthDayModel(
            title: title,
            subtitle: longDate(date, date.prefix(4) == today.prefix(4) ? "EEEEdMMMM" : "EEEEdMMMMy"),
            note: note,
            night: night,
            nightMessage: night != nil ? nil : strings.text(day.night == .notSynced ? "ui.night.notsynced" : "ui.night.none"),
            tiles: tiles(day, days: days, strings: strings),
            battery: detail.flatMap { battery($0, day: day, activities: activities, strings: strings) })
    }

    /// When a date starts and ends. The server's start is the watch's; without it, the phone's calendar.
    func interval(of date: String, detail: GarminHealthDetail?) -> DateInterval? {
        guard let noon = GarminHealthDate.noon(date) else { return nil }
        // Noon of that date on the phone's clock
        let onPhone = noon.addingTimeInterval(-Double(calendar.timeZone.secondsFromGMT(for: noon)))
        guard let phoneDay = calendar.dateInterval(of: .day, for: onPhone) else { return nil }
        guard let start = detail?.dayStart, start != phoneDay.start.timeIntervalSince1970 else {
            // 23 or 25 hours when the clocks change
            return phoneDay
        }
        return DateInterval(start: Date(timeIntervalSince1970: start), duration: 86_400)
    }

    // MARK: - Night

    private func night(_ day: GarminHealthDay, detail: GarminHealthDetail?, strings: HealthStrings) -> HealthDayModel.Night? {
        guard let sleep = day.sleep, let end = day.sleepEnd else { return nil }
        let wake = clock(end, offset: day.sleepUTCOffset)
        let times = day.sleepStart.map { strings.format("ui.day.times", clock($0, offset: day.sleepUTCOffset), wake) }
            ?? strings.format("ui.day.woke", wake)
        let stageTimes = [(NightRowModel.Stage.awake, day.awake), (.rem, day.rem), (.light, day.light), (.deep, day.deep)]
            .compactMap { stage, seconds in
                seconds.map { HealthDayModel.StageTime(stage: stage, name: strings.stage(stage), text: strings.duration($0)) }
            }
        let blocks = (detail?.stages ?? []).enumerated().compactMap { index, block -> HealthDayModel.StageBlock? in
            // What the watch couldn't tell stays a hole
            Self.stage(block.stage).map { HealthDayModel.StageBlock(id: index, stage: $0, start: block.start, end: block.end) }
        }
        return HealthDayModel.Night(
            duration: strings.duration(sleep),
            times: times,
            score: day.sleepScore.map { String(Int($0.rounded())) },
            scoreCaption: (["Garmin"] + [day.sleepQuality.map(strings.quality)].compactMap { $0 }).joined(separator: " · "),
            stageTimes: stageTimes,
            blocks: blocks,
            nap: day.nap.flatMap { $0 >= 60 ? strings.format("ui.day.nap", strings.duration($0)) : nil })
    }

    private static func stage(_ stage: GarminHealthDetail.Stage) -> NightRowModel.Stage? {
        switch stage {
        case .deep: return .deep
        case .light: return .light
        case .rem: return .rem
        case .awake: return .awake
        case .unmeasurable: return nil
        }
    }

    // MARK: - Tiles

    /// Only the ones with a value
    private func tiles(_ day: GarminHealthDay, days: [GarminHealthDay], strings: HealthStrings) -> [HealthDayModel.Tile] {
        var rv: [HealthDayModel.Tile] = []
        func average(_ path: KeyPath<GarminHealthDay, Double?>) -> String {
            let average = GarminHealthAverage(path, of: days, over: 28, endingWith: day.date)
            return average.value.map { strings.format("ui.day.average28", number($0, digits: 0), average.count) } ?? ""
        }
        if let hrv = day.hrv {
            rv.append(.init(id: "hrv", caption: strings.text("ui.day.hrv"), value: number(hrv, digits: 0), unit: "ms", detail: average(\.hrv)))
        }
        if let restingHR = day.restingHR {
            rv.append(.init(id: "restinghr", caption: strings.text("ui.day.restinghr"), value: number(restingHR, digits: 0),
                            unit: strings.text("ui.day.bpm"), detail: average(\.restingHR)))
        }
        if let breathing = day.respiration {
            rv.append(.init(id: "breathing", caption: strings.text("ui.day.breathing"), value: number(breathing, digits: 1), unit: "/min",
                            detail: strings.text("ui.day.breathing.detail")))
        }
        if let skin = day.skinTemperatureDeviation {
            // A difference: no 32 to add in °F
            let value = fahrenheit ? skin * 1.8 : skin
            rv.append(.init(id: "skin", caption: strings.text("ui.day.skin"), value: number(value, digits: 1, signed: true),
                            unit: fahrenheit ? "°F" : "°C", detail: strings.text("ui.day.skin.detail")))
        }
        return rv
    }

    private func number(_ value: Double, digits: Int, signed: Bool = false) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.minimumFractionDigits = digits
        formatter.maximumFractionDigits = digits
        formatter.minimumIntegerDigits = 1
        let scale = digits == 0 ? 1.0 : 10.0
        let rounded = (value * scale).rounded() / scale
        if signed, rounded > 0 { formatter.positivePrefix = "+" }
        return formatter.string(from: NSNumber(value: rounded == 0 ? 0 : rounded)) ?? ""
    }

    // MARK: - Body Battery

    private func battery(_ detail: GarminHealthDetail, day: GarminHealthDay, activities: [HealthDayActivity],
                         strings: HealthStrings) -> HealthDayModel.Battery? {
        guard let first = detail.bodyBattery.first, let last = detail.bodyBattery.last, first.time < last.time,
              let interval = interval(of: day.date, detail: detail) else { return nil }
        let offset = detail.dayUTCOffset
        let start = min(first.time, interval.start.timeIntervalSince1970)
        let end = max(last.time, interval.end.timeIntervalSince1970)

        var piece = 0
        var previous = first.time
        let points = detail.bodyBattery.enumerated().map { index, point -> HealthDayModel.Battery.Point in
            if point.time - previous > Self.longestGap { piece += 1 }
            previous = point.time
            return .init(id: index, piece: piece, time: point.time, value: point.value)
        }

        var night: HealthDayModel.Battery.Band?
        if let from = day.sleepStart, let to = day.sleepEnd, to > start, from < end {
            night = .init(id: "night", start: max(from, start), end: min(to, end), name: strings.text("ui.day.night"), sport: nil)
        }
        let bands = activities.compactMap { activity -> HealthDayModel.Battery.Band? in
            let to = min(activity.start + activity.duration, end)
            guard activity.duration > 0, activity.start < end, to > start else { return nil }
            return .init(id: activity.id, start: max(activity.start, start), end: to, name: activity.name, sport: activity.sport)
        }

        let ticks = stride(from: interval.start.timeIntervalSince1970, to: end, by: 6 * 3_600).map {
            HealthDayModel.Battery.Tick(time: $0, label: clock($0, offset: offset))
        }
        let lastText = strings.format("ui.day.battery.last", number(last.value, digits: 0), clock(last.time, offset: offset))
        var wake: (time: Double, value: Double, label: String)?
        if let value = day.bodyBatteryAtWake, let time = day.sleepEnd, time >= start, time <= end {
            wake = (time, value, strings.format("ui.day.battery.wake", number(value, digits: 0)))
        }
        let spoken = [strings.text("ui.day.battery"), wake?.label, lastText].compactMap { $0 }
            + bands.map { strings.format("ui.day.battery.activity", $0.name, clock($0.start, offset: offset)) }
        return HealthDayModel.Battery(points: points, night: night, activities: bands, ticks: ticks, start: start, end: end,
                                      last: lastText, wake: wake, accessibilityLabel: spoken.joined(separator: ", "))
    }

    // MARK: - Dates

    private func clock(_ moment: Double, offset: Double?) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        formatter.timeZone = offset.flatMap { TimeZone(secondsFromGMT: Int($0)) } ?? calendar.timeZone
        return formatter.string(from: Date(timeIntervalSince1970: moment))
    }

    private func longDate(_ date: String, _ template: String) -> String {
        guard let noon = GarminHealthDate.noon(date) else { return date }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.setLocalizedDateFormatFromTemplate(template)
        let text = formatter.string(from: noon)
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

extension HealthStrings {
    func stage(_ stage: NightRowModel.Stage) -> String {
        switch stage {
        case .deep: return text("ui.health.stage.deep")
        case .light: return text("ui.health.stage.light")
        case .rem: return text("ui.health.stage.rem")
        case .awake: return text("ui.health.stage.awake")
        }
    }
}
