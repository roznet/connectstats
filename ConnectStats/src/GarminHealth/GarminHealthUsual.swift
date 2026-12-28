//  MIT License
//
//  Created on 28/12/2026 for ConnectStats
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

/// The 7-day average of a value and the user's own usual range to read it against (issue #209).
/// Ours, never Garmin's "HRV Status", and no judgement: below or above isn't bad or good.
///
/// - The range of a date comes from the 60 days before its last 7: the week isn't compared with itself.
///   It moves with the date, so an old week is read against what was usual then.
/// - Average +/- `width` standard deviations of the daily values. HRV is on the logarithm, average
///   included, then back to ms: a plain average is always a little higher, and would lean to "above".
/// - A missing day is left out, never 0.
///
/// Days are indexes: 0 is the first of `count` days, the last one is `today`.
struct GarminHealthUsual {
    enum Scale {
        case linear, logarithmic
    }

    struct Average: Equatable {
        let value: Double
        let count: Int
    }

    struct Range: Equatable {
        let low: Double
        let high: Double
        /// Values it is from
        let count: Int
        /// There are fewer than 60 days since the very first value
        let isProvisional: Bool
    }

    enum Position: String {
        case below, within, above
    }

    static let weekDays = 7
    static let rangeDays = 60
    static let fewestForRange = 21
    /// Half of the range, in standard deviations. Nights in a row are alike, so with nothing unusual the
    /// 7-day average is still outside on about 35 to 45% of days at 0.5, 15 to 25% at 0.75, 5 to 12% at 1.
    /// 0.75 chosen by the owner: 0.5 speaks too often to be heard, 1 misses a real drift.
    static let width = 0.75
    /// Garmin sends whole numbers: a flat series still gets half a unit on each side
    static let smallestMargin = 0.5

    private static let before = weekDays + rangeDays - 1
    private let scale: Scale
    /// On the scale, from `before` days before the first day
    private let values: [Double?]
    /// Index in `values` of the first value there ever was, negative when older
    private let first: Int

    init(_ path: KeyPath<GarminHealthDay, Double?>, of days: [GarminHealthDay], count: Int, endingWith today: String, scale: Scale) {
        self.scale = scale
        var values = [Double?](repeating: nil, count: count + Self.before)
        var first = Int.max
        for day in days {
            guard let value = day[keyPath: path], scale == .linear || value > 0,
                  let back = GarminHealthDate.days(from: day.date, to: today), back >= 0 else { continue }
            let index = values.count - 1 - back
            first = min(first, index)
            if index >= 0 {
                values[index] = scale == .linear ? value : log(value)
            }
        }
        self.values = values
        self.first = first
    }

    /// Of the 7 days ending with the day. nil without any value
    func average(at day: Int) -> Average? {
        let end = day + Self.before
        let week = values[(end - Self.weekDays + 1)...end].compactMap { $0 }
        return week.isEmpty ? nil : Average(value: back(Self.mean(week)), count: week.count)
    }

    /// nil with fewer than 21 values in the 60 days
    func range(at day: Int) -> Range? {
        let known = values[day..<(day + Self.rangeDays)].compactMap { $0 }
        guard known.count >= Self.fewestForRange else { return nil }
        let mean = Self.mean(known)
        let deviation = (known.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(known.count - 1)).squareRoot()
        let middle = back(mean)
        return Range(low: min(back(mean - Self.width * deviation), middle - Self.smallestMargin),
                     high: max(back(mean + Self.width * deviation), middle + Self.smallestMargin),
                     count: known.count, isProvisional: first > day)
    }

    /// Compared as shown, in whole units, so that the words never contradict the numbers
    static func position(of average: Double, in range: Range) -> Position {
        let value = average.rounded()
        return value < range.low.rounded() ? .below : value > range.high.rounded() ? .above : .within
    }

    private func back(_ value: Double) -> Double { scale == .linear ? value : exp(value) }

    private static func mean(_ values: [Double]) -> Double { values.reduce(0, +) / Double(values.count) }
}
