//  MIT License
//
//  Created on 01/12/2026 for ConnectStats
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

import UIKit

/// The modern activity detail screen, ready to render (`designs/ui-modernization.md` §5.2).
/// Every string is final: the view does no formatting, conversion or lookup.
///
/// The track-based parts (map, chart) need the trackpoints, which may still be loading,
/// so they live in their own models (`ActivityMapModel`, `TrackChartModel`) built
/// separately by the store.
struct ActivityDetailModel {

    struct Header {
        let title: String
        /// Date and time, e.g. "Mon 3 Nov 2026 · 07:42".
        let dateText: String
        /// Place name, when the activity has one.
        let location: String?
        let typeName: String
        let sport: Theme.Sport
        let symbolName: String
        /// Up to four tiles, only fields the activity has (never a placeholder label).
        let kpis: [ActivityRowModel.Metric]
    }

    /// One `groupedFields` group: a primary field (e.g. heart rate) and its related
    /// fields (max heart rate, ...).
    struct MetricGroup: Identifiable {
        /// The primary field key, stable across rebuilds.
        let id: String
        let title: String
        let value: FormattedMetric
        let rows: [MetricRow]
        /// The track field the group graphs, when the activity has that track: tapping
        /// the graph button opens the track graph for it, the rest of the group the number's card.
        let graphFieldKey: String?
    }

    /// A number of this activity, as its card needs it.
    func number(_ fieldKey: String) -> NumberRef {
        NumberRef(fieldKey: fieldKey, typeKey: fieldTypeKey, place: .activity(id: activityId))
    }

    struct MetricRow: Hashable, Identifiable {
        var id: String { label }
        let label: String
        let value: FormattedMetric
        /// The field, for a number that opens its card. `nil` for a plain one.
        var fieldKey: String? = nil
    }

    struct Weather {
        let summary: String?
        let temperature: FormattedMetric?
        let feelsLike: FormattedMetric?
        let humidity: FormattedMetric?
        /// Wind speed and compass point, e.g. "12 km/h NW".
        let wind: String?
        /// The legacy weather icon (asset image), when there is one for the type.
        let icon: UIImage?
        /// Who the weather comes from, when known.
        let credit: WeatherCredit?
    }

    /// Metadata line: event type, description, device, service.
    struct InfoRow: Hashable, Identifiable {
        var id: String { key }
        let key: String
        let label: String
        let text: String
    }

    /// The health section. **Extension point:** today it holds the local weight at the
    /// activity date (as the legacy detail did). Server-side health data (sleep, HRV,
    /// resting HR, body battery... see `connectstats_server/designs/health-mcp.md`), if
    /// the app ever shows it, is added as more items through `HealthItemSource`, without
    /// touching the view.
    struct HealthItem: Hashable, Identifiable {
        let id: String
        let label: String
        let value: FormattedMetric
        /// E.g. the date the value was measured, when it is not the activity's.
        let detail: String?
        /// Opens its card, when it has one.
        var number: NumberRef? = nil
    }

    struct Laps {
        /// "5 Laps", "3 Runs".
        let title: String
        /// The current auto-lap choice, e.g. "As Recorded", "1 km".
        let choiceName: String
        /// Every `GCActivityAutoLapChoices` option. Empty when the choice cannot be
        /// changed (swims, as in the legacy screen).
        let choices: [String]
        let selectedChoice: Int
        let rows: [LapRowModel]
    }

    let activityId: String
    let header: Header
    /// Trackpoints are not loaded yet (on device or downloading). False when none will come.
    let isLoadingTrack: Bool
    /// The activity has a valid start coordinate, so a map card is worth showing.
    let hasMap: Bool
    let groups: [MetricGroup]
    let info: [InfoRow]
    let weather: Weather?
    let health: [HealthItem]
    /// `nil` while the track is loading or when the activity has no laps.
    let laps: Laps?
    /// Exercises and sets, when the activity's FIT file has some.
    var strength: StrengthModel?
    /// Muscles its sets targeted.
    var muscles: MuscleModel?
    /// The server had no track file when last asked: say so instead of loading.
    var isTrackUnavailable = false
    /// The activity type of its fields, a primary type.
    var fieldTypeKey = ""
    /// There is no track and none will come (#234): the screen just has no map, chart or laps.
    var hasNoTrack = false
}
