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

    struct BandPoint: Identifiable, Equatable {
        let id: Int
        let piece: Int
        let low: Double
        let high: Double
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
        /// The nights that can be opened, by date. None when a bar is a week.
        let points: [ChartPoint]
    }

    struct Trend: Identifiable {
        enum Kind: String { case hrv, restingHR }
        let kind: Kind
        let title: String
        /// The 7-day average up to today. nil with too few values in these days, as for the line
        let headline: String?
        let caption: String
        /// Below, within or above the usual range. nil without a headline or a range
        let usual: String?
        let dots: [Dot]
        let line: [LinePoint]
        /// The usual range of each day
        let band: [BandPoint]
        let low: Double
        let high: Double
        /// The days that can be opened, by date
        let points: [ChartPoint]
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
        let count = min(range.days, max(Self.fewestDays, (GarminHealthDate.days(from: oldest, to: today) ?? 0) + 1))
        let dates = (0..<count).compactMap { GarminHealthDate.adding($0 - count + 1, to: today) }
        let byDate = Dictionary(days.map { ($0.date, $0) }, uniquingKeysWith: { first, _ in first })
        let shown = dates.map { byDate[$0] }

        return HealthStatsModel(axis: axis(count, today: today), sleep: sleep(dates, shown: shown, range: range, strings: strings),
                                trends: trends(days, count: count, today: today, strings: strings))
    }

    /// HRV and resting HR alone, from the day of `start` to today, to go with another graph of these
    /// dates. nil without any value in them.
    func trends(days: [GarminHealthDay], from start: Date) -> HealthStatsModel? {
        let today = GarminHealthDate.string(now, in: calendar.timeZone)
        guard let length = GarminHealthDate.days(from: GarminHealthDate.string(start, in: calendar.timeZone), to: today),
              length > 0 else { return nil }
        let trends = trends(days, count: length + 1, today: today, strings: HealthStrings(locale: locale))
        return trends.isEmpty ? nil : HealthStatsModel(axis: axis(length + 1, today: today), sleep: nil, trends: trends)
    }

    private func axis(_ count: Int, today: String) -> HealthStatsModel.Axis {
        // Not twice the same day on a very short axis
        let ids = count > 2 ? [0, (count - 1) / 2, count - 1] : Array(0..<count)
        return HealthStatsModel.Axis(days: count, ticks: ids.map {
            HealthStatsModel.Tick(id: $0, label: tick(GarminHealthDate.adding($0 - count + 1, to: today) ?? today, year: count > 366))
        })
    }

    private func trends(_ days: [GarminHealthDay], count: Int, today: String, strings: HealthStrings) -> [HealthStatsModel.Trend] {
        [trend(.hrv, \.hrv, unit: "ms", days: days, count: count, today: today, strings: strings),
         trend(.restingHR, \.restingHR, unit: strings.text("ui.day.bpm"), days: days, count: count, today: today, strings: strings)]
            .compactMap { $0 }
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

        let day = dayFormatter()
        let points = range.nightsPerBar > 1 ? [] : nights.indices.compactMap { index in
            nights[index].map { ChartPoint(id: dates[index], x: Double(index), y: $0 / 3_600, title: title(dates[index], day), value: strings.duration($0)) }
        }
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
                                      bars: bars.reversed(), points: points)
    }

    // MARK: - HRV and resting HR

    private func trend(_ kind: HealthStatsModel.Trend.Kind, _ path: KeyPath<GarminHealthDay, Double?>, unit: String, days: [GarminHealthDay],
                       count: Int, today: String, strings: HealthStrings) -> HealthStatsModel.Trend? {
        let dots = days.compactMap { day -> HealthStatsModel.Dot? in
            guard let value = day[keyPath: path], let back = GarminHealthDate.days(from: day.date, to: today),
                  (0..<count).contains(back) else { return nil }
            return .init(id: count - 1 - back, value: value)
        }.sorted { $0.id < $1.id }
        guard !dots.isEmpty else { return nil }
        let day = dayFormatter()
        let points = dots.compactMap { dot in
            GarminHealthDate.adding(dot.id - count + 1, to: today).map {
                ChartPoint(id: $0, x: Double(dot.id), y: dot.value, title: title($0, day), value: "\(Int(dot.value.rounded())) \(unit)")
            }
        }

        let usual = GarminHealthUsual(path, of: days, count: count, endingWith: today, scale: kind == .hrv ? .logarithmic : .linear)
        func average(_ index: Int) -> GarminHealthUsual.Average? {
            usual.average(at: index).flatMap { $0.count >= Self.fewestForLine ? $0 : nil }
        }
        var line: [HealthStatsModel.LinePoint] = []
        var band: [HealthStatsModel.BandPoint] = []
        for index in 0..<count {
            if let value = average(index)?.value {
                let piece = line.last.map { $0.id == index - 1 ? $0.piece : $0.piece + 1 } ?? 1
                line.append(.init(id: index, piece: piece, value: value))
            }
            if let range = usual.range(at: index) {
                let piece = band.last.map { $0.id == index - 1 ? $0.piece : $0.piece + 1 } ?? 1
                band.append(.init(id: index, piece: piece, low: range.low, high: range.high))
            }
        }

        let last = average(count - 1)
        let headline = last.map { "\(Int($0.value.rounded())) \(unit)" }
        let name = kind == .hrv ? "hrv" : "restinghr"
        let caption = headline == nil ? strings.text("ui.healthstats.none7")
            : strings.format("ui.healthstats.\(name).caption", last?.count ?? 0)
        var usualText: String?
        if let last, let range = usual.range(at: count - 1) {
            let low = Int(range.low.rounded()), high = Int(range.high.rounded())
            let position = GarminHealthUsual.position(of: last.value, in: range)
            usualText = strings.format("ui.healthstats.usual.\(position.rawValue)", (low == high ? "\(low)" : "\(low)–\(high)") + " \(unit)")
            if range.isProvisional {
                usualText! += ". " + strings.format("ui.healthstats.usual.provisional", range.count)
            }
        }
        let values = dots.map(\.value) + line.map(\.value) + band.flatMap { [$0.low, $0.high] }
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        // Room around the dots; a flat series still gets a scale
        let margin = max(2, (high - low) * 0.15)
        return HealthStatsModel.Trend(kind: kind, title: strings.text("ui.healthstats.\(name)"), headline: headline, caption: caption,
                                      usual: usualText, dots: dots, line: line, band: band, low: low - margin, high: high + margin, points: points)
    }

    // MARK: - Dates

    /// Made once for all the days of a chart
    private func dayFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return formatter
    }

    private func title(_ date: String, _ formatter: DateFormatter) -> String {
        GarminHealthDate.noon(date).map { formatter.string(from: $0) } ?? date
    }

    private func tick(_ date: String, year: Bool) -> String {
        guard let noon = GarminHealthDate.noon(date) else { return date }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.setLocalizedDateFormatFromTemplate(year ? "MMMyyyy" : "dMMM")
        return formatter.string(from: noon)
    }
}
