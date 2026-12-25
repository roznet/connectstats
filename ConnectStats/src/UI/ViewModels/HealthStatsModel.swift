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

/// Health in the Stats tab: sleep, HRV and resting HR over time
/// (`designs/ui-modern-foundation.md`, "Health in Stats"). Texts and chart values only.
struct HealthStatsModel {
    enum Range: String, CaseIterable, Sendable {
        case fourWeeks, threeMonths, year

        var days: Int {
            switch self {
            case .fourWeeks: return 28
            case .threeMonths: return 91
            case .year: return 364
            }
        }

        /// A bar per night would be thinner than a point over a year: one a week then
        var nightsPerBar: Int { self == .year ? 7 : 1 }
    }

    /// Positions on the time axis are days since `Chart.first`.
    struct Bar: Identifiable, Equatable {
        /// First day of the bar
        let id: Int
        let length: Int
        let hours: Double
    }

    struct Dot: Identifiable, Equatable {
        let id: Int
        let value: Double
    }

    struct LinePoint: Identifiable, Equatable {
        let id: Int
        /// Points of one piece are joined
        let piece: Int
        let value: Double
    }

    struct Tick: Identifiable, Equatable {
        let id: Int
        let label: String
    }

    struct Axis: Equatable {
        let days: Int
        let ticks: [Tick]
    }

    struct Sleep {
        let headline: String
        let caption: String
        let averageHours: Double
        let bars: [Bar]
    }

    struct Trend: Identifiable {
        enum Kind: String { case hrv, restingHR }
        let kind: Kind
        let title: String
        /// The 7-day average up to today. nil with too few values in these days, as for the line
        let headline: String?
        let caption: String
        let dots: [Dot]
        let line: [LinePoint]
        let low: Double
        let high: Double
        var id: Kind { kind }
    }

    let axis: Axis
    let sleep: Sleep?
    let trends: [Trend]

    var isEmpty: Bool { sleep == nil && trends.isEmpty }
}

/// Pure builder of the Health stats.
struct HealthStatsBuilder {
    let locale: Locale
    let calendar: Calendar
    let now: Date

    /// With little history the axis starts at the first day there is, but shows at least this many
    static let fewestDays = 14
    /// The 7-day average, line and headline, needs this many values: below, there are only the dots
    static let fewestForLine = 3

    func model(days: [GarminHealthDay], range: HealthStatsModel.Range) -> HealthStatsModel {
        let strings = HealthStrings(locale: locale)
        let today = GarminHealthDate.string(now, in: calendar.timeZone)
        let oldest = days.lazy.filter { $0.hasData }.map(\.date).min() ?? today
        let count = min(range.days, max(Self.fewestDays, (Self.days(from: oldest, to: today) ?? 0) + 1))
        let dates = (0..<count).compactMap { GarminHealthDate.adding($0 - count + 1, to: today) }
        // The days before the window count in its first averages
        let byDate = Dictionary(days.map { ($0.date, $0) }, uniquingKeysWith: { first, _ in first })
        let shown = dates.map { byDate[$0] }

        let axis = HealthStatsModel.Axis(days: count, ticks: [0, (count - 1) / 2, count - 1].map {
            HealthStatsModel.Tick(id: $0, label: tick(dates[$0]))
        })
        let trends = [trend(.hrv, \.hrv, unit: "ms", dates: dates, shown: shown, byDate: byDate, strings: strings),
                      trend(.restingHR, \.restingHR, unit: strings.text("ui.day.bpm"), dates: dates, shown: shown, byDate: byDate, strings: strings)]
        return HealthStatsModel(axis: axis, sleep: sleep(dates, shown: shown, range: range, strings: strings),
                                trends: trends.compactMap { $0 })
    }

    // MARK: - Sleep

    private func sleep(_ dates: [String], shown: [GarminHealthDay?], range: HealthStatsModel.Range,
                       strings: HealthStrings) -> HealthStatsModel.Sleep? {
        let nights = shown.map { $0?.sleep }
        let known = nights.compactMap { $0 }
        guard let first = nights.firstIndex(where: { $0 != nil }), !known.isEmpty else { return nil }
        // Before the first night there was nothing to miss, and one that isn't synced yet isn't missing
        let missing = (first..<nights.count).filter { nights[$0] == nil && shown[$0]?.night != .notSynced }.count
        let average = known.reduce(0, +) / Double(known.count)

        var bars: [HealthStatsModel.Bar] = []
        // From today back, so that the last bar is a whole week
        var end = nights.count
        while end > 0 {
            let start = max(0, end - range.nightsPerBar)
            let values = nights[start..<end].compactMap { $0 }
            if !values.isEmpty {
                bars.append(.init(id: start, length: end - start, hours: values.reduce(0, +) / Double(values.count) / 3_600))
            }
            end = start
        }
        var caption = strings.format("ui.healthstats.sleep.caption", known.count)
        if missing > 0 {
            caption += ", " + strings.format("ui.healthstats.sleep.missing", missing)
        }
        if range.nightsPerBar > 1 {
            caption += ". " + strings.text("ui.healthstats.sleep.weekly")
        }
        return HealthStatsModel.Sleep(headline: strings.duration(average), caption: caption, averageHours: average / 3_600,
                                      bars: bars.reversed())
    }

    // MARK: - HRV and resting HR

    private func trend(_ kind: HealthStatsModel.Trend.Kind, _ path: KeyPath<GarminHealthDay, Double?>, unit: String, dates: [String],
                       shown: [GarminHealthDay?], byDate: [String: GarminHealthDay], strings: HealthStrings) -> HealthStatsModel.Trend? {
        let dots = shown.enumerated().compactMap { index, day in
            day?[keyPath: path].map { HealthStatsModel.Dot(id: index, value: $0) }
        }
        guard !dots.isEmpty else { return nil }

        func average(_ date: String) -> GarminHealthAverage {
            let week = (0..<7).compactMap { back in GarminHealthDate.adding(-back, to: date).flatMap { byDate[$0] } }
            return GarminHealthAverage(path, of: week, over: 7, endingWith: date)
        }
        var line: [HealthStatsModel.LinePoint] = []
        var piece = 0
        var previous = -1
        for (index, date) in dates.enumerated() {
            let week = average(date)
            guard let value = week.value, week.count >= Self.fewestForLine else { continue }
            if index != previous + 1 { piece += 1 }
            previous = index
            line.append(.init(id: index, piece: piece, value: value))
        }

        let last = dates.last.map(average).flatMap { $0.count >= Self.fewestForLine ? $0 : nil }
        let headline = last?.value.map { "\(Int($0.rounded())) \(unit)" }
        let name = kind == .hrv ? "hrv" : "restinghr"
        let caption = headline == nil ? strings.text("ui.healthstats.none7")
            : strings.format("ui.healthstats.\(name).caption", last?.count ?? 0)
        let values = dots.map(\.value) + line.map(\.value)
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        // Room around the dots; a flat series still gets a scale
        let margin = max(2, (high - low) * 0.15)
        return HealthStatsModel.Trend(kind: kind, title: strings.text("ui.healthstats.\(name)"), headline: headline, caption: caption,
                                      dots: dots, line: line, low: low - margin, high: high + margin)
    }

    // MARK: - Dates

    private static func days(from: String, to: String) -> Int? {
        guard let a = GarminHealthDate.noon(from), let b = GarminHealthDate.noon(to) else { return nil }
        return Int((b.timeIntervalSince(a) / 86_400).rounded())
    }

    private func tick(_ date: String) -> String {
        guard let noon = GarminHealthDate.noon(date) else { return date }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.setLocalizedDateFormatFromTemplate("dMMM")
        return formatter.string(from: noon)
    }
}
