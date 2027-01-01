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

/// One row of the activity list, ready to render (`designs/ui-modernization.md` §4.3).
/// Every string is final: the view does no formatting, conversion or lookup.
struct ActivityRowModel: Hashable, Identifiable, Sendable {

    struct Metric: Hashable, Sendable {
        let caption: String
        /// `nil` when the activity has no such value. Shown as a dash, never as 0.
        let value: FormattedMetric?
        /// The field, for a number that opens its card. `nil` for a plain one.
        var fieldKey: String? = nil
    }

    /// The activity id. Also the item identifier in the list's diffable data source.
    let id: String
    let title: String
    /// Date, and time of day for activities, e.g. "Today · 07:42", "Mon 3 Nov · 18:10".
    let subtitle: String
    let typeName: String
    let sport: Theme.Sport
    let symbolName: String
    /// A `GC_TYPE_DAY` row (daily summary). Rendered with the generic card for now.
    let isDay: Bool
    /// Fixed slots: distance, duration and pace or speed; distance and duration for days.
    let primary: [Metric]
    /// Only the values the activity has: heart rate, elevation gain, power.
    let secondary: [Metric]
    let accessibilityLabel: String
    /// Ignored in stats (`skipAlways`). The card shows an "Ignored" tag (not dimmed: a
    /// dimmed card would drop its text under the contrast minimum).
    var isSkipped: Bool = false
}
