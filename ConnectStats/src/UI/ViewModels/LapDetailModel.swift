//  MIT License
//
//  Created on 03/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils

/// The summary under the chart of a lap or swim lap screen (`designs/ui-modernization.md`
/// §5.2): the lap row, the lap's values by category, and for swims its lengths with the
/// stroke. Same values as the legacy `GCActivityLapViewController` and
/// `GCActivitySwimLapViewController`.
struct LapDetailModel {

    struct Group: Identifiable {
        var id: String { title }
        let title: String
        let rows: [ActivityDetailModel.MetricRow]
    }

    struct Length: Identifiable {
        let id: Int
        /// "Len 3", or "Int 3" with its length count for a drill made of several.
        let title: String
        /// Stroke name; `nil` for a rest.
        let stroke: String?
        let isRest: Bool
        let distance: FormattedMetric?
        let duration: FormattedMetric?
        let pace: FormattedMetric?
        /// Strokes (cadence).
        let strokes: FormattedMetric?
    }

    let lapIndex: Int
    let lapCount: Int
    let row: LapRowModel?
    let groups: [Group]
    /// Swim activities only.
    let lengths: [Length]
}

/// What the lap builder needs from one lap, read once.
struct LapDetailInput {

    struct Length {
        let isActive: Bool
        let stroke: String?
        let lengthCount: Double?
        let distance: GCNumberWithUnit?
        let duration: GCNumberWithUnit?
        let speed: GCNumberWithUnit?
        let cadence: GCNumberWithUnit?
    }

    let lapIndex: Int
    let lapCount: Int
    let rows: [LapRowInput]
    let isSki: Bool
    let isSwim: Bool
    /// Category title and values in the legacy order (`categorizeAndOrderFields`). The field key only
    /// for a number that opens its card.
    let groups: [(title: String, values: [(label: String, value: GCNumberWithUnit, fieldKey: String?)])]
    let lengths: [Length]?
}

extension LapDetailInput {

    /// Reads lap `lapIndex` of `activity`, as the legacy lap screen
    /// (`GCCellGrid setupForLap:key:andActivity:`, `setupForSwimTrackpoint:`). Needs the
    /// trackpoints: call where they are loaded.
    init?(activity: GCActivity, lapIndex: Int) {
        guard lapIndex >= 0, lapIndex < Int(activity.lapCount()), let lap = activity.lapNumber(UInt(lapIndex)) else {
            return nil
        }
        let type = activity.activityType
        var groups: [(title: String, values: [(label: String, value: GCNumberWithUnit, fieldKey: String?)])] = []
        let fields = lap.availableFields(in: activity)
        for category in GCFields.categorizeAndOrder(fields) {
            var values: [(label: String, value: GCNumberWithUnit, fieldKey: String?)] = []
            for listed in category.fields {
                guard let field = GCField(forKey: GCFields.field(forLapField: listed.key, andActivityType: type), andActivityType: type),
                      let number = lap.numberWithUnit(for: field, in: activity) else { continue }
                let unit = activity.displayUnit(for: field)
                let hasCard = NumberCardSource.lapsHave(field, in: activity)
                    && NumberCardSource.present(number, field: field, unit: unit) != nil
                values.append((field.displayName() ?? field.key, number.convert(to: unit), hasCard ? field.key : nil))
            }
            if !values.isEmpty {
                groups.append((category.category ?? "", values))
            }
        }

        var lengths: [Length]?
        if activity.garminSwimAlgorithm, let points = activity.trackpoints {
            func field(_ flag: gcFieldFlag) -> GCField? { GCField(for: flag, andActivityType: type) }
            let lengthsField = GCField(forKey: "SumNumLengths", andActivityType: GC_TYPE_SWIMMING)
            lengths = points.filter { $0.lapNumber == lapIndex }.map { point in
                func value(_ field: GCField?) -> GCNumberWithUnit? {
                    field.flatMap { point.numberWithUnit(for: $0, in: activity) }
                }
                return Length(isActive: point.active,
                              stroke: GCFields.swimStrokeName(point.directSwimStroke),
                              lengthCount: value(lengthsField)?.value,
                              distance: value(field(.sumDistance))?.convert(to: activity.distanceDisplayUnit),
                              duration: value(field(.sumDuration)),
                              speed: value(field(.weightedMeanSpeed))?.convert(to: activity.speedDisplayUnit),
                              cadence: value(field(.cadence)))
            }
        }
        self.init(lapIndex: lapIndex, lapCount: Int(activity.lapCount()), rows: LapRowInput.inputs(for: activity),
                  isSki: activity.isSki(), isSwim: activity.garminSwimAlgorithm, groups: groups, lengths: lengths)
    }
}

/// Pure builder `(lap input, unit system, locale) -> LapDetailModel`.
struct LapDetailBuilder {
    let system: gcUnitSystem
    let locale: Locale

    func model(for input: LapDetailInput) -> LapDetailModel {
        let formatter = MetricFormatter(system: system, locale: locale)
        let bundle = L10n.bundle(for: locale)
        let rows = LapRowBuilder(system: system, locale: locale, isSki: input.isSki, isSwim: input.isSwim)
            .rows(for: input.rows)
        // Lap values keep a stored 0 (0 m of ascent is a value), as the legacy screen.
        let groups = input.groups.compactMap { group -> LapDetailModel.Group? in
            let values = group.values.compactMap { item in
                formatter.format(item.value).map { ActivityDetailModel.MetricRow(label: item.label, value: $0, fieldKey: item.fieldKey) }
            }
            return values.isEmpty ? nil : LapDetailModel.Group(title: group.title, rows: values)
        }
        func present(_ number: GCNumberWithUnit?) -> FormattedMetric? {
            guard let number, number.isValidValue(), number.value > 0 else { return nil }
            return formatter.format(number)
        }
        let lengthFormat = L10n.string("ui.lap.length", bundle: bundle)
        let intervalFormat = L10n.string("ui.lap.interval", bundle: bundle)
        let lengths = (input.lengths ?? []).enumerated().map { index, length in
            var title = String(format: lengthFormat, index + 1)
            if let count = length.lengthCount, count > 1, length.isActive {
                title = String(format: intervalFormat, index + 1, Int(count))
            }
            return LapDetailModel.Length(
                id: index, title: title,
                stroke: length.isActive ? length.stroke : nil,
                isRest: !length.isActive,
                distance: length.isActive ? present(length.distance) : nil,
                duration: present(length.duration),
                pace: length.isActive ? present(length.speed) : nil,
                strokes: length.isActive ? present(length.cadence) : nil)
        }
        return LapDetailModel(lapIndex: input.lapIndex, lapCount: input.lapCount,
                              row: input.lapIndex < rows.count ? rows[input.lapIndex] : nil,
                              groups: groups, lengths: lengths)
    }
}
