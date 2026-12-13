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

import Foundation
import RZUtils

/// One lap of the detail screen's lap list (`designs/ui-modernization.md` §4.3).
struct LapRowModel: Hashable, Identifiable, Sendable {
    /// Lap index in `GCActivity.laps`, also what the lap screen takes.
    let id: Int
    /// The lap's own label, else "Lap 3" / "Run 3" (ski), or for a swim interval with
    /// a known length count "Int 3 · 4 len" (legacy swim lap cell).
    let title: String
    /// Swim stroke of an active swim lap ("Freestyle"), else `nil`.
    let stroke: String?
    /// Distance, or "Rest" for a swim rest interval.
    let distance: FormattedMetric?
    let isRest: Bool
    let duration: FormattedMetric?
    /// Pace or speed, in the activity's display unit.
    let speed: FormattedMetric?
    /// Heart rate, or elevation (gain, or loss when preferred) for ski runs.
    let secondary: FormattedMetric?
    /// Power when recorded, else cadence.
    let tertiary: FormattedMetric?
    /// Speed relative to the fastest lap, 0...1, for the bar. `nil` when the lap has no
    /// speed (rest, missing): no bar rather than an empty one, missing is not zero.
    let relativeSpeed: Double?
}

/// What the lap builder needs from one `GCLap`, read once.
struct LapRowInput {
    let label: String?
    let distance: GCNumberWithUnit?
    let duration: GCNumberWithUnit?
    let speed: GCNumberWithUnit?
    let secondary: GCNumberWithUnit?
    let tertiary: GCNumberWithUnit?
    /// Swims: stroke name and number of lengths (`SumNumLengths`), when known.
    var stroke: String? = nil
    var lengthCount: Double? = nil
}

extension LapRowInput {

    /// Reads the laps of `activity` the way the legacy lap cell does
    /// (`GCCellGrid setupForLap:andActivity:`): distance and speed in the activity's
    /// display units, HR / power / cadence only when the activity has that track.
    static func inputs(for activity: GCActivity) -> [LapRowInput] {
        guard let laps = activity.laps(), !laps.isEmpty else {
            return []
        }
        let type = activity.activityType
        func field(_ flag: gcFieldFlag) -> GCField? { GCField(for: flag, andActivityType: type) }
        func keyField(_ key: String) -> GCField? { GCField(forKey: key, andActivityType: type) }

        let distanceField = field(.sumDistance)
        let speedField = field(.weightedMeanSpeed)
        let durationField = field(.sumDuration)
        let hrField = activity.hasTrackField(.weightedMeanHeartRate) ? field(.weightedMeanHeartRate) : nil
        let cadenceField = activity.hasTrackField(.cadence) ? field(.cadence) : nil
        let powerField = activity.hasTrackField(.power) ? field(.power) : nil
        let isSki = activity.isSki()
        let elevationKeys = activity.activityTypeDetail.isElevationLossPreferred()
            ? ["LossElevation", "LossCorrectedElevation", "LossUncorrectedElevation"]
            : ["GainElevation", "GainCorrectedElevation", "GainUncorrectedElevation"]

        let distanceUnit = activity.distanceDisplayUnit
        let speedUnit = activity.speedDisplayUnit
        let isSwim = activity.garminSwimAlgorithm
        let lengthsField = isSwim ? GCField(forKey: "SumNumLengths", andActivityType: GC_TYPE_SWIMMING) : nil
        // `directSwimStroke` reads "Drill" when the lap has no stroke: missing is not a stroke.
        let strokeField = isSwim ? GCField(forKey: INTERNAL_DIRECT_STROKE_TYPE, andActivityType: GC_TYPE_ALL) : nil

        return laps.map { lap in
            func value(_ field: GCField?) -> GCNumberWithUnit? {
                guard let field = field else { return nil }
                return lap.numberWithUnit(for: field, in: activity)
            }
            var secondary = value(hrField)
            if isSki {
                secondary = elevationKeys.lazy.compactMap { value(keyField($0)) }.first
            }
            return LapRowInput(
                label: lap.label,
                distance: value(distanceField)?.convert(to: distanceUnit),
                duration: value(durationField),
                speed: value(speedField)?.convert(to: speedUnit),
                secondary: secondary,
                tertiary: value(powerField) ?? value(cadenceField),
                stroke: value(strokeField) != nil ? GCFields.swimStrokeName(lap.directSwimStroke) : nil,
                lengthCount: value(lengthsField)?.value
            )
        }
    }
}

/// Pure builder `(lap inputs, unit system, locale) -> [LapRowModel]`.
struct LapRowBuilder {
    let system: gcUnitSystem
    let locale: Locale
    let isSki: Bool
    let isSwim: Bool

    func rows(for inputs: [LapRowInput]) -> [LapRowModel] {
        let formatter = MetricFormatter(system: system, locale: locale)
        let bundle = L10n.bundle(for: locale)
        let lapFormat = L10n.string(isSki ? "ui.detail.lap.run" : "ui.detail.lap.lap", bundle: bundle)
        let rest = L10n.string("ui.detail.lap.rest", bundle: bundle)
        let intervalFormat = L10n.string("ui.lap.interval", bundle: bundle)

        func present(_ number: GCNumberWithUnit?) -> GCNumberWithUnit? {
            guard let number = number, number.isValidValue(), number.value > 0 else {
                return nil
            }
            return number
        }
        // Compare speeds in their reference unit (m/s for speed and pace units): the
        // bar is a ratio of speeds, never of paces.
        let speeds: [Double?] = inputs.map { input in
            guard let speed = present(input.speed) else { return nil }
            guard let reference = speed.unit.reference else { return speed.value }
            return speed.convert(to: reference).value
        }
        let fastest = speeds.compactMap { $0 }.max()

        return inputs.enumerated().map { index, input in
            let trimmed = input.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            // A swim lap with no distance is a rest interval (legacy lap cell).
            let isRest = isSwim && (input.distance?.value ?? 0) == 0
            var title = trimmed.isEmpty ? String(format: lapFormat, index + 1) : trimmed
            if trimmed.isEmpty, isSwim, !isRest, let count = input.lengthCount, count >= 1 {
                title = String(format: intervalFormat, index + 1, Int(count.rounded()))
            }
            let stroke = input.stroke?.trimmingCharacters(in: .whitespacesAndNewlines)
            var relative: Double?
            if !isRest, let speed = speeds[index], let fastest = fastest, fastest > 0 {
                relative = min(1, speed / fastest)
            }
            return LapRowModel(
                id: index,
                title: title,
                stroke: isSwim && !isRest && stroke?.isEmpty == false ? stroke : nil,
                distance: isRest ? FormattedMetric(value: rest, unit: "") : present(input.distance).flatMap(formatter.format),
                isRest: isRest,
                duration: present(input.duration).flatMap(formatter.format),
                speed: isRest ? nil : present(input.speed).flatMap(formatter.format),
                secondary: present(input.secondary).flatMap(formatter.format),
                tertiary: present(input.tertiary).flatMap(formatter.format),
                relativeSpeed: relative
            )
        }
    }
}
