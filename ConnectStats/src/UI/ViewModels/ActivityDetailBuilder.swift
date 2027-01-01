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
import RZUtils

// MARK: - Input

/// What the detail builder needs from one `GCActivity`, read once so the builder is a
/// pure function of plain values and can be tested without a database.
struct ActivityDetailInput {

    /// One `groupedFields` group, values already read.
    struct Group {
        let key: String
        let title: String
        let value: GCNumberWithUnit
        /// Related fields: label (`displayNameWithPrimary`) and value, in the order of
        /// `groupedFields`, already converted to the primary's unit where the legacy
        /// detail did (max of a weighted mean, e.g. max pace shown as a pace).
        let related: [(label: String, value: GCNumberWithUnit)]
        let graphFieldKey: String?
    }

    struct Weather {
        let summary: String?
        let temperature: GCNumberWithUnit?
        let feelsLike: GCNumberWithUnit?
        let humidity: GCNumberWithUnit?
        let windSpeed: GCNumberWithUnit?
        let windCompassPoint: String?
        let icon: UIImage?
        /// `kGCWeatherSource...`, or nil when not known.
        let source: String?
    }

    let id: String
    let date: Date
    let name: String
    let location: String?
    let typeKey: String
    let primaryTypeKey: String
    let typeDisplayName: String
    let isDay: Bool
    let isPacePreferred: Bool
    let isSki: Bool
    let isSwim: Bool
    let isLoadingTrack: Bool
    let hasMap: Bool
    /// KPI candidates, in order of preference. Only present values become tiles.
    let distance: GCNumberWithUnit?
    let duration: GCNumberWithUnit?
    let speed: GCNumberWithUnit?
    let heartRate: GCNumberWithUnit?
    let elevationGain: GCNumberWithUnit?
    let power: GCNumberWithUnit?
    let calories: GCNumberWithUnit?
    let groups: [Group]
    /// Metadata, (key, label, text), in the legacy order.
    let info: [(key: String, label: String, text: String)]
    let weather: Weather?
    let health: [ActivityDetailModel.HealthItem.Input]
    /// `nil` while the track loads (laps come with it).
    let laps: [LapRowInput]?
    let lapChoiceName: String
    let lapChoices: [String]
    let lapChoiceSelected: Int
    /// `nil` while the track loads, and for an activity without sets.
    var strength: StrengthSession? = nil
    /// Not ready, and not asked again for now as the server had no file (`trackDownloadOnHold`).
    var isTrackUnavailable = false
    /// Not ready, and nothing will bring it (`trackCanBeDownloaded`).
    var hasNoTrack = false
}

extension ActivityDetailModel.HealthItem {
    /// A health value before formatting. Produced by `HealthItemSource`s.
    struct Input {
        let id: String
        let label: String
        let value: GCNumberWithUnit
        let date: Date?
        /// A health field, when the number has a card.
        var field: GCField? = nil
    }
}

/// Where the detail's health section gets its items: the extension point for health data.
///
/// Today one source, `LocalWeightHealthSource` (the weight at the activity date from
/// `GCHealthOrganizer`, as the legacy detail). If the app is to show server-side health
/// data (open question on issue #125), a source reading it is added to
/// `ActivityDetailInput.healthSources`; the builder and the view need no change.
protocol HealthItemSource {
    func items(for activity: GCActivity) -> [ActivityDetailModel.HealthItem.Input]
}

struct LocalWeightHealthSource: HealthItemSource {
    func items(for activity: GCActivity) -> [ActivityDetailModel.HealthItem.Input] {
        let health = GCAppGlobal.health()
        guard health.hasHealthData(),
              let measure = health.measure(for: activity.date, field: GCHealthMeasure.weight()),
              let value = measure.value else {
            return []
        }
        return [.init(id: "weight", label: L10n.string("ui.detail.health.weight"), value: value, date: measure.date,
                      field: measure.field)]
    }
}

extension ActivityDetailInput {

    static var healthSources: [HealthItemSource] = [LocalWeightHealthSource()]

    /// Reads `activity` on the calling thread. Trackpoints are not loaded here; when
    /// they are not ready the laps are left out (`isLoadingTrack`).
    init(activity: GCActivity, autoLapChoices: GCActivityAutoLapChoices?) {
        let type = activity.activityTypeDetail
        let typeKey = activity.activityType
        let isDay = typeKey == GC_TYPE_DAY
        func field(_ flag: gcFieldFlag) -> GCField? { GCField(for: flag, andActivityType: typeKey) }
        func value(_ flag: gcFieldFlag) -> GCNumberWithUnit? {
            field(flag).flatMap { activity.numberWithUnit(for: $0) }
        }
        let trackReady = activity.trackpointsReadyNoLoad()
        let trackUnavailable = !trackReady && activity.trackDownloadOnHold()
        // On the phone but not read yet, or its source can send it
        let trackComing = !trackReady && !trackUnavailable && (activity.hasTrackDb() || activity.trackCanBeDownloaded())

        // Metric groups, as the legacy detail (`displayOrganizedFields`).
        var groups: [Group] = []
        for fields in GCModernDetailBridge.groupedPrimaryFields(for: activity) {
            guard let primary = fields.first, let main = activity.numberWithUnit(for: primary) else {
                continue
            }
            var related: [(label: String, value: GCNumberWithUnit)] = []
            for other in fields.dropFirst() {
                guard let number = NumberCardSource.value(of: other, primary: primary, in: activity) else { continue }
                related.append((other.displayName(withPrimary: primary) ?? other.displayName() ?? other.key, number))
            }
            groups.append(Group(key: primary.key,
                                title: primary.displayName() ?? primary.key,
                                value: main,
                                related: related,
                                graphFieldKey: NumberCardSource.graphField(for: primary, in: activity)?.key))
        }

        // Metadata line, same keys and order as the legacy extra cell.
        var info: [(key: String, label: String, text: String)] = []
        func meta(_ key: String) -> String? {
            guard let text = activity.metaValue(forField: key)?.display?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else {
                return nil
            }
            return text
        }
        for key in [GC_META_EVENTTYPE, GC_META_DESCRIPTION, GC_META_DEVICE, GC_META_SERVICE].compactMap({ $0 }) {
            guard let text = meta(key) else { continue }
            if key == GC_META_EVENTTYPE && text == "Uncategorized" { continue }
            info.append((key, GCFields.metaFieldDisplayName(key) ?? key, text))
        }

        var weather: Weather?
        if activity.hasWeather(), let w = activity.weather, w.weatherCompleteForDisplay() {
            let compass = w.windDirectionCompassPoint.flatMap { $0 == "N/A" || w.windDirection == nil ? nil : $0.uppercased() }
            weather = Weather(summary: w.weatherTypeDesc,
                              temperature: w.temperature,
                              feelsLike: w.apparentTemperature,
                              humidity: w.relativeHumidity,
                              windSpeed: w.windSpeed?.convert(to: GCUnit.kph()),
                              windCompassPoint: compass,
                              icon: w.weatherIcon(),
                              source: w.source)
        }

        var lapChoiceName = L10n.string("ui.detail.laps.recorded")
        var lapChoices: [String] = []
        var lapSelected = 0
        if let choices = autoLapChoices {
            lapChoiceName = choices.currentHolder?.lapDescription ?? lapChoiceName
            lapSelected = Int(choices.selected)
            // Swims keep their recorded lengths (legacy: no choice list for swims).
            if !activity.garminSwimAlgorithm {
                lapChoices = choices.choicesDescriptions
            }
        }

        let location = activity.location.trimmingCharacters(in: .whitespacesAndNewlines)

        self.init(
            id: activity.activityId,
            date: activity.date,
            name: activity.displayName,
            location: location.isEmpty ? nil : location,
            typeKey: type.key,
            primaryTypeKey: type.primary().key,
            typeDisplayName: type.displayName(),
            isDay: isDay,
            isPacePreferred: type.isPacePreferred(),
            isSki: activity.isSki(),
            isSwim: activity.garminSwimAlgorithm,
            isLoadingTrack: trackComing,
            hasMap: activity.validCoordinate(),
            distance: value(.sumDistance),
            duration: value(.sumDuration),
            // On day activities these flags carry health data (GCFieldsDefs.h).
            speed: isDay ? nil : value(.weightedMeanSpeed),
            heartRate: isDay ? nil : value(.weightedMeanHeartRate),
            elevationGain: isDay ? nil : value(.altitudeMeters),
            power: isDay ? nil : value(.power),
            calories: isDay ? nil : GCField(forKey: "SumEnergy", andActivityType: typeKey).flatMap { activity.numberWithUnit(for: $0) },
            groups: groups,
            info: info,
            weather: weather,
            health: ActivityDetailInput.healthSources.flatMap { $0.items(for: activity) },
            laps: trackReady ? LapRowInput.inputs(for: activity) : nil,
            lapChoiceName: lapChoiceName,
            lapChoices: lapChoices,
            lapChoiceSelected: lapSelected,
            strength: trackReady ? StrengthSession(activity: activity) : nil,
            isTrackUnavailable: trackUnavailable,
            hasNoTrack: !trackReady && !trackUnavailable && !trackComing
        )
    }
}

// MARK: - Builder

/// Pure builder `(input, unit system, locale, calendar) -> ActivityDetailModel`.
struct ActivityDetailBuilder {
    let system: gcUnitSystem
    let locale: Locale
    let calendar: Calendar

    static let maxKpis = 4

    func model(for input: ActivityDetailInput) -> ActivityDetailModel {
        let formatter = MetricFormatter(system: system, locale: locale)
        let bundle = L10n.bundle(for: locale)
        func s(_ key: String) -> String { L10n.string(key, bundle: bundle) }

        /// Missing is not zero: nil, NaN and `<= 0` are absent (same rule as the list).
        func present(_ number: GCNumberWithUnit?) -> FormattedMetric? {
            guard let number = number, number.value > 0 else { return nil }
            return formatter.format(number)
        }

        // KPI tiles: the first four values the activity has.
        func key(_ flag: gcFieldFlag) -> String? { GCField(for: flag, andActivityType: input.primaryTypeKey)?.key }
        let candidates: [(String, GCNumberWithUnit?, String?)] = [
            (s("ui.metric.distance"), input.distance, key(.sumDistance)),
            (s("ui.metric.duration"), input.duration, key(.sumDuration)),
            (s(input.isPacePreferred ? "ui.metric.pace" : "ui.metric.speed"), input.speed, key(.weightedMeanSpeed)),
            (s("ui.metric.heartrate"), input.heartRate, key(.weightedMeanHeartRate)),
            (s("ui.metric.elevation"), input.elevationGain, key(.altitudeMeters)),
            (s("ui.metric.power"), input.power, key(.power)),
            (s("ui.metric.calories"), input.calories, "SumEnergy"),
        ]
        let strengthBuilder = StrengthBuilder(system: system, locale: locale)
        let strength = input.strength.map {
            strengthBuilder.model(for: $0, duration: input.duration?.convert(to: GCUnit.second()).value)
        }
        // Sets, reps and work time first; the work time tile also shows the duration.
        var kpis: [ActivityRowModel.Metric] = strength?.kpis ?? []
        let hasWorkTime = input.strength?.workTime != nil
        for (caption, number, fieldKey) in candidates where kpis.count < ActivityDetailBuilder.maxKpis {
            if hasWorkTime, number === input.duration { continue }
            if let value = present(number) {
                kpis.append(ActivityRowModel.Metric(caption: caption, value: value, fieldKey: fieldKey))
            }
        }

        let trimmed = input.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let header = ActivityDetailModel.Header(
            title: trimmed.isEmpty ? input.typeDisplayName : trimmed,
            dateText: dateText(input.date, isDay: input.isDay),
            location: input.location,
            typeName: input.typeDisplayName,
            sport: Theme.Sport(typeKey: input.typeKey, primaryTypeKey: input.primaryTypeKey),
            symbolName: Theme.symbolName(typeKey: input.typeKey, primaryTypeKey: input.primaryTypeKey),
            kpis: kpis
        )

        // Groups keep zero values that `groupedFields` kept (e.g. 0 m elevation gain is a
        // stored value there); only a value that cannot be formatted is dropped.
        let groups: [ActivityDetailModel.MetricGroup] = input.groups.compactMap { group in
            guard let value = formatter.format(group.value) else { return nil }
            let rows = group.related.compactMap { related -> ActivityDetailModel.MetricRow? in
                formatter.format(related.value).map { ActivityDetailModel.MetricRow(label: related.label, value: $0) }
            }
            return ActivityDetailModel.MetricGroup(id: group.key, title: group.title, value: value,
                                                   rows: rows, graphFieldKey: group.graphFieldKey)
        }

        var weather: ActivityDetailModel.Weather?
        if let w = input.weather {
            var wind: String?
            if let speed = w.windSpeed.flatMap({ formatter.format($0) }) {
                wind = [speed.text, w.windCompassPoint].compactMap { $0 }.joined(separator: " ")
            }
            weather = ActivityDetailModel.Weather(
                summary: w.summary?.isEmpty == false ? w.summary : nil,
                temperature: w.temperature.flatMap { formatter.format($0) },
                feelsLike: w.feelsLike.flatMap { formatter.format($0) },
                humidity: present(w.humidity),
                wind: wind,
                icon: w.icon,
                credit: WeatherCredit.credit(forSource: w.source))
        }

        let dayFormatter = DateFormatter()
        dayFormatter.locale = locale
        dayFormatter.calendar = calendar
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.setLocalizedDateFormatFromTemplate("dMMMy")
        let health: [ActivityDetailModel.HealthItem] = input.health.compactMap { item in
            guard let value = formatter.format(item.value) else { return nil }
            var detail: String?
            if let date = item.date, !calendar.isDate(date, inSameDayAs: input.date) {
                detail = dayFormatter.string(from: date)
            }
            var number: NumberRef?
            if let field = item.field, let date = item.date {
                number = NumberRef(fieldKey: field.key, typeKey: field.activityType, place: .measure(date: date))
            }
            return ActivityDetailModel.HealthItem(id: item.id, label: item.label, value: value, detail: detail, number: number)
        }

        var laps: ActivityDetailModel.Laps?
        if let lapInputs = input.laps, !lapInputs.isEmpty {
            let rows = LapRowBuilder(system: system, locale: locale, isSki: input.isSki, isSwim: input.isSwim)
                .rows(for: lapInputs)
            let countKey = input.isSki
                ? (rows.count == 1 ? "ui.detail.laps.count.run.one" : "ui.detail.laps.count.run.other")
                : (rows.count == 1 ? "ui.detail.laps.count.one" : "ui.detail.laps.count.other")
            laps = ActivityDetailModel.Laps(title: String(format: s(countKey), rows.count),
                                            choiceName: input.lapChoiceName,
                                            choices: input.lapChoices,
                                            selectedChoice: input.lapChoiceSelected,
                                            rows: rows)
        }

        return ActivityDetailModel(
            activityId: input.id,
            header: header,
            isLoadingTrack: input.isLoadingTrack,
            hasMap: input.hasMap,
            groups: groups,
            info: input.info.map { ActivityDetailModel.InfoRow(key: $0.key, label: $0.label, text: $0.text) },
            weather: weather,
            health: health,
            laps: laps,
            strength: strength,
            muscles: input.strength.flatMap { strengthBuilder.muscles(for: [$0]) },
            isTrackUnavailable: input.isTrackUnavailable,
            fieldTypeKey: input.primaryTypeKey,
            hasNoTrack: input.hasNoTrack
        )
    }

    private func dateText(_ date: Date, isDay: Bool) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.setLocalizedDateFormatFromTemplate("EEEdMMMy")
        let day = f.string(from: date)
        if isDay {
            return day
        }
        f.dateStyle = .none
        f.timeStyle = .short
        return "\(day) · \(f.string(from: date))"
    }
}
