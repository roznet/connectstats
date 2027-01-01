//  MIT License
//
//  Created on 01/01/2027 for ConnectStats
//
//  Copyright (c) 2027 Brice Rosenzweig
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

/// Reads what the number card shows. Nothing is computed here: values come from the activities
/// as they are, and the choice of activities is the one of the field's stats screen
/// (`GCHistoryFieldDataSerie`), so that the card and the screen it opens agree.
enum NumberCardSource {

    /// Points of the history, this activity included.
    static let historyCount = 12

    // MARK: - The number

    /// Cheap, on main. `nil` when the value isn't there (any more).
    static func input(_ ref: NumberRef, organizer: GCActivitiesOrganizer, health: GCHealthOrganizer?) -> NumberCardInput? {
        guard let field = ref.field else { return nil }
        let name: String = field.displayName() ?? field.key
        switch ref.place {
        case .measure(let date):
            guard let measure = health?.measures?.first(where: { $0.field?.isEqual(to: field) == true && $0.date == date }),
                  let value = measure.value else { return nil }
            return NumberCardInput(ref: ref, title: name, place: nil, value: value, related: [], graphFieldKey: nil, lapValues: 0)

        case .activity(let id):
            guard let activity = organizer.activity(forId: id) else { return nil }
            let group = group(of: field, in: activity)
            guard let value = value(of: field, primary: group.first, in: activity) else { return nil }
            let related = group.filter { !$0.isEqual(to: field) }.compactMap { other -> NumberCardInput.Related? in
                guard let number = self.value(of: other, primary: group.first, in: activity) else { return nil }
                return .init(ref: ref.with(fieldKey: other.key),
                             label: label(other, primary: group.first), value: number)
            }
            return NumberCardInput(ref: ref, title: name, place: nil, value: value, related: related,
                                   graphFieldKey: graphField(for: field, in: activity)?.key,
                                   lapValues: lapValues(field, in: activity, unit: value.unit).filter { $0 != nil }.count)

        case .lap(let id, let index):
            guard let activity = organizer.activity(forId: id), activity.trackpointsReadyNoLoad() else { return nil }
            let unit = activity.displayUnit(for: field)
            let values = lapValues(field, in: activity, unit: unit)
            guard values.indices.contains(index), let value = values[index] else { return nil }
            var related: [NumberCardInput.Related] = []
            if let whole = activity.numberWithUnit(for: field) {
                related.append(.init(ref: ref.at(.activity(id: id)), label: L10n.string("ui.number.activity"), value: whole))
            }
            return NumberCardInput(ref: ref, title: name, place: lapTitles(activity)[index], value: value, related: related,
                                   graphFieldKey: graphField(for: field, in: activity)?.key,
                                   lapValues: values.filter { $0 != nil }.count)
        }
    }

    /// The fields shown together in the activity, the main one first (`groupedFields`).
    private static func group(of field: GCField, in activity: GCActivity) -> [GCField] {
        GCModernDetailBridge.groupedPrimaryFields(for: activity).first { $0.contains { $0.isEqual(to: field) } } ?? [field]
    }

    private static func label(_ field: GCField, primary: GCField?) -> String {
        if let primary, !primary.isEqual(to: field), let rv = field.displayName(withPrimary: primary) {
            return rv
        }
        return field.displayName() ?? field.key
    }

    /// The value of a field as the activity shows it: the maximum of an average is in the unit of
    /// the average, e.g. the fastest speed of a run as a pace.
    static func value(of field: GCField, primary: GCField?, in activity: GCActivity) -> GCNumberWithUnit? {
        guard let number = activity.numberWithUnit(for: field) else { return nil }
        if let primary, !primary.isEqual(to: field), let mean = field.correspondingWeightedMean(), mean.isEqual(to: primary),
           let main = activity.numberWithUnit(for: primary), number.unit.canConvert(to: main.unit) {
            return number.convert(to: main.unit)
        }
        return number
    }

    /// The track field that draws a number, when the activity has that track: its own, the average's
    /// for a maximum, the elevation for the distance.
    static func graphField(for field: GCField, in activity: GCActivity) -> GCField? {
        guard activity.trackpointsReadyNoLoad() else { return nil }
        let own = field.fieldFlag == .sumDistance
            ? GCField(for: .altitudeMeters, andActivityType: activity.activityType) : field
        return [own, field.correspondingWeightedMean()].compactMap { $0 }
            .first { $0.validForGraph && activity.hasTrack(for: $0) }
    }

    // MARK: - Laps

    /// Totals of laps the app worked out itself (every km, zones, ...) are only right for distance
    /// and time: the others add up what each point of the track holds, for the elevation gain its altitude.
    static func lapsHave(_ field: GCField, in activity: GCActivity) -> Bool {
        let recorded = activity.calculatedLapName == nil || activity.calculatedLapName == GC_LAPS_RECORDED
        return recorded || !field.canSum || field.fieldFlag == .sumDistance || field.fieldFlag == .sumDuration
    }

    /// One per lap, `nil` for a lap without the value. Empty while the track isn't there.
    static func lapValues(_ field: GCField, in activity: GCActivity, unit: GCUnit?) -> [GCNumberWithUnit?] {
        guard activity.trackpointsReadyNoLoad(), lapsHave(field, in: activity), let laps = activity.laps() else { return [] }
        return laps.map { lap in
            lap.numberWithUnit(for: field, in: activity).flatMap { present($0, field: field, unit: unit) }
        }
    }

    private static func lapTitles(_ activity: GCActivity) -> [String] {
        LapRowBuilder(system: GCUnit.getGlobalSystem(), locale: .autoupdatingCurrent,
                      isSki: activity.isSki(), isSwim: activity.garminSwimAlgorithm)
            .rows(for: LapRowInput.inputs(for: activity)).map(\.title)
    }

    /// This number for every lap, in the unit of the card.
    static func laps(_ ref: NumberRef, organizer: GCActivitiesOrganizer) -> NumberLapsInput? {
        guard let id = ref.activityId, let activity = organizer.activity(forId: id), let field = ref.field else { return nil }
        let shown = value(of: field, primary: group(of: field, in: activity).first, in: activity)
        let values = lapValues(field, in: activity, unit: shown?.unit ?? activity.displayUnit(for: field))
        let titles = lapTitles(activity)
        guard !values.isEmpty, titles.count == values.count else { return nil }
        return NumberLapsInput(title: field.displayName() ?? field.key,
                               rows: zip(titles, values).map { (title: $0, value: $1) })
    }

    // MARK: - History

    /// What the history needs, taken on main.
    struct HistoryRequest {
        let ref: NumberRef
        let field: GCField
        let unit: GCUnit
        /// Newest first, as the organizer keeps them.
        let activities: [GCActivity]
        let measures: [GCHealthMeasure]
        /// What the stats leave out as not plausible (a speed near 0).
        let filter: GCStatsDataSerieFilter?

        @MainActor
        init?(_ ref: NumberRef, unit: GCUnit, organizer: GCActivitiesOrganizer, health: GCHealthOrganizer?) {
            guard let field = ref.field else { return nil }
            self.ref = ref
            self.field = field
            self.unit = unit
            activities = ref.activityId == nil ? [] : organizer.activities
            measures = ref.activityId == nil ? (health?.measures ?? []) : []
            filter = organizer.standardFilter(for: field)
        }
    }

    /// Worker. Stops as soon as it has enough, so its time doesn't grow with the years of history.
    static func history(_ request: HistoryRequest) -> NumberHistoryInput {
        switch request.ref.place {
        case .measure(let date): return measures(request, until: date)
        case .activity(let id), .lap(let id, _): return activities(request, until: id)
        }
    }

    private static func activities(_ request: HistoryRequest, until id: String) -> NumberHistoryInput {
        let field = request.field
        let type = GCActivityType(forKey: request.ref.typeKey)
        let selection = GCActivityTypeSelection(activityTypeDetail: type, matchPrimaryType: true)
        let matches = selection.selectMatchBlock()
        let mode = StatsSource.ignoreMode(request.ref.typeKey)
        /// As the stats: not ignored by the user, of the same sport.
        func counts(_ activity: GCActivity) -> Bool {
            !activity.ignore(forStats: mode) && (matches?(activity) ?? true)
        }
        func value(_ activity: GCActivity) -> GCNumberWithUnit? {
            activity.numberWithUnit(for: field).flatMap { comparable($0, request) }
        }
        func plausible(_ activity: GCActivity) -> GCNumberWithUnit? {
            value(activity).flatMap { request.filter?.keeps($0) == false ? nil : $0 }
        }

        var points: [NumberHistoryInput.Point] = []
        if let start = request.activities.firstIndex(where: { $0.activityId == id }) {
            let current = request.activities[start]
            points.append(.init(activityId: id, date: current.date, value: value(current), isCurrent: true))
            for activity in request.activities[(start + 1)...] {
                if points.count == historyCount { break }
                guard counts(activity) else { continue }
                points.append(.init(activityId: activity.activityId, date: activity.date, value: plausible(activity), isCurrent: false))
            }
        }
        // The stats have every activity, later ones too: two are enough to have something to show
        var statsValues = 0
        for activity in request.activities where counts(activity) && plausible(activity) != nil {
            statsValues += 1
            if statsValues > 1 { break }
        }
        return NumberHistoryInput(typeName: type.displayName(), isMeasure: false, isTotal: field.canSum,
                                  points: points.reversed(), statsValues: statsValues)
    }

    private static func measures(_ request: HistoryRequest, until date: Date) -> NumberHistoryInput {
        let all = request.measures.filter { $0.field?.isEqual(to: request.field) == true && $0.date != nil }
        let points = all.filter { $0.date <= date }.sorted { $0.date > $1.date }.prefix(historyCount).map { measure in
            NumberHistoryInput.Point(activityId: nil, date: measure.date,
                                     value: measure.value.flatMap { comparable($0, request) },
                                     isCurrent: measure.date == date)
        }
        return NumberHistoryInput(typeName: "", isMeasure: true, isTotal: false, points: points.reversed(), statsValues: all.count)
    }

    /// In the unit of the card's own value (`value(of:primary:in:)`, so a pace for the fastest speed of a run):
    /// the points share one axis. A value in a unit that can't be converted to it is a gap.
    static func comparable(_ number: GCNumberWithUnit, _ request: HistoryRequest) -> GCNumberWithUnit? {
        guard number.unit.canConvert(to: request.unit) else { return nil }
        return present(number, field: request.field, unit: request.unit)
    }

    // MARK: - Values

    /// In `unit`. `nil` when there is no real value: a 0 only counts for the fields that can be 0
    /// (no elevation gain, freezing point), not for a heart rate.
    static func present(_ number: GCNumberWithUnit, field: GCField, unit: GCUnit?) -> GCNumberWithUnit? {
        guard number.isValidValue() else { return nil }
        if number.value == 0 {
            let isTemperature = GCUnit(forKey: "celsius").map { number.unit.canConvert(to: $0) } ?? false
            guard isTemperature || (field.isZeroValid && field.fieldFlag != .sumDuration) else { return nil }
        }
        guard let unit, number.unit.canConvert(to: unit) else { return number }
        let rv = number.convert(to: unit)
        return rv.isValidValue() ? rv : nil
    }
}

extension GCStatsDataSerieFilter {
    /// The limits of `filteredSerieFrom:`, for one value.
    func keeps(_ number: GCNumberWithUnit) -> Bool {
        let value = unit.map { number.convert(to: $0).value } ?? number.value
        return !(filterMinValue && value < minValue) && !(filterMaxValue && value > maxValue)
    }
}
