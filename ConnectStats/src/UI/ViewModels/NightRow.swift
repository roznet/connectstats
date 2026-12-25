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

/// One night in the activity list: what the slim row between two activities shows
/// (`designs/ui-modern-foundation.md`, "Night rows").
struct NightRowModel: Equatable, Sendable {
    enum Stage: CaseIterable, Sendable {
        case deep, light, rem, awake
    }

    let id: String
    /// "7h 24m", or what is said while the night isn't there yet
    let title: String
    /// Garmin's word and score, "Good 82"
    let score: String?
    let hrv: String?
    let restingHR: String?
    /// "Today · Woke 06:48"
    let subtitle: String
    /// Share of each stage in the night, in the order of the bar. Empty without stages
    let stages: [(stage: Stage, share: Double)]
    /// There is no night to show: the watch hasn't sent it yet, or didn't record it
    let isPending: Bool
    let accessibilityLabel: String

    static func == (a: NightRowModel, b: NightRowModel) -> Bool {
        a.id == b.id && a.title == b.title && a.score == b.score && a.hrv == b.hrv && a.restingHR == b.restingHR
            && a.subtitle == b.subtitle && a.isPending == b.isPending && a.accessibilityLabel == b.accessibilityLabel
            && a.stages.elementsEqual(b.stages) { $0 == $1 }
    }
}

/// Where the nights go in the list. Pure.
enum NightPlacement {
    static let idPrefix = "night-"

    /// Before this hour, a last night that isn't there is a night that isn't over
    static let pendingFromHour = 4

    static func id(_ day: GarminHealthDay) -> String { idPrefix + day.date }
    static func isNight(_ id: String) -> Bool { id.hasPrefix(idPrefix) }

    /// The moment that places a day among the activities, `nil` when it has no row: a night at
    /// its waking up, and today's missing one at the start of today.
    ///
    /// A moment, not a date: it stays right across a clock change or a flight.
    static func moment(of day: GarminHealthDay, now: Date, calendar: Calendar) -> Date? {
        if day.sleep != nil, let wake = day.sleepEnd {
            return Date(timeIntervalSince1970: wake)
        }
        if day.night == .notSynced, day.date == GarminHealthDate.string(now, in: calendar.timeZone),
           calendar.component(.hour, from: now) >= pendingFromHour {
            return calendar.startOfDay(for: now)
        }
        return nil
    }

    /// The ids of the list, newest first, with each night between the activities around it.
    ///
    /// Nights older than the last activity are left out: the list would go on with nothing
    /// but nights, before the first activity or below the ones loaded so far.
    /// - Parameter activities: newest first, as the organizer has them
    static func items(activities: [(id: String, date: Date)], nights: [(id: String, moment: Date)]) -> [String] {
        let nights = nights.sorted { $0.moment > $1.moment }
        var rv: [String] = []
        rv.reserveCapacity(activities.count + nights.count)
        var next = nights.startIndex
        for activity in activities {
            while next < nights.endIndex, nights[next].moment > activity.date {
                rv.append(nights[next].id)
                next += 1
            }
            rv.append(activity.id)
        }
        return rv
    }
}

struct HealthStrings {
    let today: String
    let yesterday: String
    private let bundle: Bundle

    init(locale: Locale) {
        bundle = L10n.bundle(for: locale)
        today = L10n.string("ui.date.today", bundle: bundle)
        yesterday = L10n.string("ui.date.yesterday", bundle: bundle)
    }

    func text(_ key: String) -> String { L10n.string(key, bundle: bundle) }

    func format(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: text(key), arguments: arguments)
    }

    /// Garmin's word in the user's language. One we don't know is shown as Garmin sent it
    func quality(_ garmin: String) -> String {
        switch garmin.uppercased() {
        case "EXCELLENT": return text("ui.health.quality.excellent")
        case "GOOD": return text("ui.health.quality.good")
        case "FAIR": return text("ui.health.quality.fair")
        case "POOR": return text("ui.health.quality.poor")
        default: return garmin.prefix(1).uppercased() + garmin.dropFirst().lowercased()
        }
    }

    /// "7h 24m", rounded to the minute
    func duration(_ seconds: Double, spoken: Bool = false) -> String {
        let minutes = Int((seconds / 60).rounded())
        return format(spoken ? "ui.health.duration.spoken" : "ui.health.duration", minutes / 60, minutes % 60)
    }
}

/// Pure builder of the night rows. Rows are built one at a time, when their cell shows: years of
/// nights cost the list nothing but their place.
final class NightRowBuilder {
    private let locale: Locale
    private let strings: HealthStrings
    private let today: String
    private let yesterday: String?

    init(locale: Locale, calendar: Calendar, now: Date) {
        self.locale = locale
        strings = HealthStrings(locale: locale)
        today = GarminHealthDate.string(now, in: calendar.timeZone)
        yesterday = GarminHealthDate.adding(-1, to: today)
    }

    func row(for day: GarminHealthDay) -> NightRowModel {
        let id = NightPlacement.id(day)
        guard let sleep = day.sleep, let wake = day.sleepEnd else {
            // Only the calendar shows a day without a night: the list has no place for one
            let title = strings.text(day.night == .notSynced ? "ui.night.notsynced" : "ui.night.none")
            return NightRowModel(id: id, title: title, score: nil, hrv: nil, restingHR: nil, subtitle: dayText(day.date),
                                 stages: [], isPending: true, accessibilityLabel: "\(dayText(day.date)): \(title)")
        }
        let quality = day.sleepQuality.map(strings.quality)
        let score = day.sleepScore.map(whole)
        let wakeText = time(wake, offset: day.sleepUTCOffset)
        let hrv = day.hrv.map(whole)
        let restingHR = day.restingHR.map(whole)

        var spoken = [strings.format("ui.night.spoken.sleep", dayText(day.date), strings.duration(sleep, spoken: true), wakeText)]
        if quality != nil || score != nil {
            // Said as Garmin's: it isn't ours
            spoken.append(strings.format("ui.night.spoken.score", [score, quality].compactMap { $0 }.joined(separator: ", ")))
        }
        if let hrv { spoken.append(strings.format("ui.night.spoken.hrv", hrv)) }
        if let restingHR { spoken.append(strings.format("ui.night.spoken.restinghr", restingHR)) }

        return NightRowModel(id: id,
                             title: strings.duration(sleep),
                             score: quality == nil && score == nil ? nil : [quality, score].compactMap { $0 }.joined(separator: " "),
                             hrv: hrv,
                             restingHR: restingHR,
                             subtitle: strings.format("ui.night.woke", dayText(day.date), wakeText),
                             stages: Self.stages(day),
                             isPending: false,
                             accessibilityLabel: spoken.joined(separator: ", "))
    }

    /// The stages that are known and not empty. One alone says nothing: no bar.
    /// The bar is the whole night, time awake included; the duration beside it is Garmin's, without it.
    static func stages(_ day: GarminHealthDay) -> [(stage: NightRowModel.Stage, share: Double)] {
        let known: [(NightRowModel.Stage, Double)] = [(.deep, day.deep), (.light, day.light), (.rem, day.rem), (.awake, day.awake)]
            .compactMap { stage, seconds in seconds.flatMap { $0 > 0 ? (stage, $0) : nil } }
        let total = known.reduce(0) { $0 + $1.1 }
        guard known.count > 1 else { return [] }
        return known.map { (stage: $0.0, share: $0.1 / total) }
    }

    private func whole(_ value: Double) -> String { String(Int(value.rounded())) }

    /// The clock where the night was slept, not where the phone is now
    private func time(_ moment: Double, offset: Double?) -> String {
        timeFormatter.timeZone = offset.flatMap { TimeZone(secondsFromGMT: Int($0)) } ?? .current
        return timeFormatter.string(from: Date(timeIntervalSince1970: moment))
    }

    private func dayText(_ date: String) -> String {
        if date == today { return strings.today }
        if date == yesterday { return strings.yesterday }
        guard let noon = GarminHealthDate.noon(date) else { return date }
        return (date.prefix(4) == today.prefix(4) ? dayFormatter : dayWithYearFormatter).string(from: noon)
    }

    private lazy var timeFormatter: DateFormatter = {
        let rv = DateFormatter()
        rv.locale = locale
        rv.dateStyle = .none
        rv.timeStyle = .short
        return rv
    }()
    private lazy var dayFormatter = makeDayFormatter("EEEdMMM")
    private lazy var dayWithYearFormatter = makeDayFormatter("EEEdMMMy")

    private func makeDayFormatter(_ template: String) -> DateFormatter {
        let rv = DateFormatter()
        rv.locale = locale
        // As `GarminHealthDate.noon`
        rv.timeZone = TimeZone(secondsFromGMT: 0)
        rv.setLocalizedDateFormatFromTemplate(template)
        return rv
    }
}
