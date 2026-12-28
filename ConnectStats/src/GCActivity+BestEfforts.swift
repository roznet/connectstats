//
//  GCActivity+BestEfforts.swift
//  ConnectStats
//
//  The best power, heart rate and pace curves of an activity, calculated by the BestEfforts library of
//  FitFileParser. The definition is the server's (connectstats_server, designs/best-efforts.md).
//

import Foundation
import BestEfforts
import FitFileParser
import RZUtils
import RZUtilsSwift

extension GCActivity {

    /// The points of every curve: the same for all activities, in order. A curve is always the beginning of this list, as
    /// an activity long enough for one is long enough for those before. `GCDerivedOrganizer` relies on it: it compares
    /// curves index by index.
    ///
    /// It has the standard grid (`standardSerieSample(forXUnit:)`), the server's points, and enough between for a smooth graph.
    static let bestEffortSizes: BestEfforts.Sizes = {
        func merged(_ sizes: [Double], _ xUnit: GCUnit, _ server: [Double]) -> [Double] {
            var all = sizes + server
            if let standard = GCActivity.standardSerieSample(forXUnit: xUnit) {
                for index in 0 ..< standard.count() {
                    all.append(standard.dataPoint(at: index).x_data)
                }
            }
            // The same distance can come from two sums, a rounding error apart
            var kept: [Double] = []
            for x in all.sorted() where x > 0 {
                if let last = kept.last, x - last <= 1e-3 { continue }
                kept.append(x)
            }
            return kept
        }
        // One range at a time: in one expression, Xcode 26 gives up on the types
        func grid(_ ranges: [(from: Double, to: Double, by: Double)], last: Double) -> [Double] {
            var all: [Double] = []
            for range in ranges {
                all += Array(stride(from: range.from, to: range.to, by: range.by))
            }
            all.append(last)
            return all
        }
        let seconds: [Double] = grid([(5, 60, 5), (60, 300, 15), (300, 1200, 60), (1200, 3600, 300),
                                      (3600, 21_600, 600), (21_600, 86_400, 1800)], last: 86_400)
        let meters: [Double] = grid([(100, 2000, 100), (2000, 10_000, 500), (10_000, 50_000, 1000),
                                     (50_000, 200_000, 5000)], last: 200_000)
        let durations = merged(seconds, GCUnit.second(), BestEfforts.Sizes.standard.power)
        return BestEfforts.Sizes(power: durations, heartRate: durations, climbRate: [],
                                 pace: merged(meters, GCUnit.meter(), BestEfforts.Sizes.standard.pace))
    }()

    /// Whether the activity can have a curve for this field. No speed curve for cycling: wind, descents and drafting
    /// decide it more than the rider does.
    @objc func canHaveBestEfforts(for field: GCField) -> Bool {
        switch field.fieldFlag {
        case .weightedMeanSpeed:
            return [GC_TYPE_RUNNING, GC_TYPE_HIKING, GC_TYPE_WALKING].contains(activityType)
        case .weightedMeanHeartRate, .power:
            return activityType != GC_TYPE_SWIMMING
        default:
            return false
        }
    }

    /// The curves the activity has, by best rolling field. x is in seconds, or in meters for speed. All of them at once: reading
    /// the FIT file is most of the time. Off the main thread.
    @objc func bestEffortSeries() -> [GCField: GCStatsDataSerieWithUnit] {
        return bestEffortSeries(from: bestEffortsFromCachedFitFile() ?? bestEffortsFromTrackpoints())
    }

    /// Only the unbroken efforts: a curve never joins what is on both sides of a pause.
    func bestEffortSeries(from curves: [BestEfforts.Metric: BestEfforts.Curve]) -> [GCField: GCStatsDataSerieWithUnit] {
        var rv: [GCField: GCStatsDataSerieWithUnit] = [:]
        let metrics: [(BestEfforts.Metric, gcFieldFlag, GCUnit, GCUnit)] = [
            (.power, .power, GCUnit.watt(), GCUnit.second()),
            (.heartRate, .weightedMeanHeartRate, GCUnit.bpm(), GCUnit.second()),
            (.pace, .weightedMeanSpeed, GCUnit.mps(), GCUnit.meter()),
        ]
        for (metric, flag, unit, xUnit) in metrics {
            guard let points = curves[metric]?.points, let first = points.first,
                  let field = GCField(for: flag, andActivityType: activityType), canHaveBestEfforts(for: field),
                  let bestField = field.correspondingBestRolling() else { continue }
            let value: (BestEfforts.Point) -> Double = { metric == .pace ? $0.size / $0.value : $0.value }
            let serie = GCStatsDataSerie()!
            // The graphs and the history start at 0: the best that there is
            serie.addDataPointWith(x: 0, andY: value(first))
            for point in points {
                serie.addDataPointWith(x: point.size, andY: value(point))
            }
            guard let serieWithUnit = GCStatsDataSerieWithUnit(unit, xUnit: xUnit, andSerie: serie) else { continue }
            if metric == .pace {
                serieWithUnit.convert(to: speedDisplayUnit)
            }
            rv[bestField] = serieWithUnit
        }
        return rv
    }

    // MARK: - Input

    /// From the records as the watch wrote them, when the file is still on the phone. `nil` when it isn't, or doesn't
    /// have this activity.
    func bestEffortsFromCachedFitFile() -> [BestEfforts.Metric: BestEfforts.Curve]? {
        for name in cachedFitFileNames() {
            guard let path = RZFileOrganizer.writeableFilePathIfExists(name),
                  let data = try? Data(contentsOf: URL(fileURLWithPath: path)), data.count > 13 else { continue }
            if let curves = bestEfforts(fitFile: FitFile(data: data)) {
                return curves
            }
        }
        return nil
    }

    func bestEfforts(fitFile: FitFile) -> [BestEfforts.Metric: BestEfforts.Curve]? {
        var input = BestEfforts.Activity(fitFile: fitFile)
        if input.columns["power"] == nil {
            input.columns["power"] = GCActivity.developerPower(fitFile)
        }
        // Several sports in one file: the session of this activity
        let own = input.sessions.count == 1 ? 0 : input.sessions.firstIndex {
            $0.startTime.map { abs($0 - date.timeIntervalSince1970) < 1 } ?? false
        }
        guard let own else {
            RZSLog.info("best efforts: none of the \(input.sessions.count) sessions of the file starts with \(activityId ?? "?"), using its track points")
            return nil
        }
        return BestEfforts.curves(of: input, sizes: GCActivity.bestEffortSizes)[own]
    }

    /// The power of a foot pod (Stryd) is a developer field, which the server's definition doesn't read. The app shows it as
    /// the activity's power everywhere else (`FITFitEnumMap`), so it has a curve too.
    static func developerPower(_ fitFile: FitFile) -> [Double?]? {
        let records = fitFile.messages(forMessageType: FitMessageType.record)
        for key in ["developer_power", "developer_Power"] {
            let column = records.map { record -> Double? in
                let field = record.interpretedField(key: key)
                return field?.valueUnit?.value ?? field?.value
            }
            if column.contains(where: { $0 != nil }) {
                return column
            }
        }
        return nil
    }

    /// For the activities without a file (Strava, HealthKit, a file that was cleared): the same columns, from the track.
    func bestEffortsFromTrackpoints() -> [BestEfforts.Metric: BestEfforts.Curve] {
        guard let points = trackpoints, let start = points.first?.time.timeIntervalSince1970 else { return [:] }
        func column(_ flag: gcFieldFlag, _ value: (GCTrackPoint) -> Double) -> [Double?] {
            return points.map { $0.trackFlags & flag.rawValue != 0 ? value($0) : nil }
        }
        let events: [BestEfforts.Event] = points.compactMap { point in
            let type: String
            switch point.trackEventType {
            case .start: type = "start"
            case .stop: type = "stop"
            case .stopAll: type = "stop_all"
            default: return nil
            }
            return BestEfforts.Event(event: "timer", eventType: type, timestamp: point.time.timeIntervalSince1970)
        }
        let input = BestEfforts.Activity(
            sessions: [BestEfforts.Session(sport: activityType, startTime: start)], events: events,
            columns: ["timestamp": points.map { $0.time.timeIntervalSince1970 },
                      "power": column(.power) { $0.power },
                      "heart_rate": column(.weightedMeanHeartRate) { $0.heartRateBpm },
                      "distance": column(.sumDistance) { $0.distanceMeters },
                      "speed": column(.weightedMeanSpeed) { $0.speed },
                      "altitude": column(.altitudeMeters) { $0.altitude }])
        return BestEfforts.curves(of: input, sizes: GCActivity.bestEffortSizes)[0]
    }
}
