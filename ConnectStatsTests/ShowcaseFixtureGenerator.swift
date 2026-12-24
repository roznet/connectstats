//  MIT License
//
//  Created on 10/12/2026 for ConnectStatsXCTests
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
import CoreLocation
@testable import ConnectStats
import RZUtils

/// Writes the showcase fixture of the UI tests and App Store screenshots (issue #152,
/// `designs/ui-testing.md`): two years of an invented athlete, built through the app's own
/// model code (`GCActivity`, `GCTrackPoint`, `GCLap`, the organizer), so the databases have
/// the schema the app writes today.
///
/// Nothing here comes from a real activity. Routes are drawn in Centennial Park, Sydney and
/// in the Blue Mountains; values come from a simple model of a runner who also rides, swims,
/// hikes, lifts and skis. The output is deterministic for a given seed and anchor.
final class ShowcaseFixtureGenerator {

    // MARK: - Settings

    /// Day of the newest activity. The app moves every date at install so this day becomes
    /// today (`UITestFixture.shiftDates`).
    static let anchor = DateComponents(year: 2026, month: 12, day: 6)
    static let weeks = 104
    /// Only activities this recent get a track db: older ones are summary only (no map),
    /// which keeps the fixture small. The screenshots use recent activities.
    static let trackDays = 42
    static let seed: UInt64 = 152
    static let timeZone = TimeZone(identifier: "Australia/Sydney")!
    static let device = "Pacer 9"
    static let idBase = 9_000_000

    var calendar: Calendar
    var rng: SeededGenerator
    let output: URL
    let db: FMDatabase
    let organizer: GCActivitiesOrganizer
    private(set) var count = 0
    private(set) var tracks = 0

    init(output: URL) throws {
        self.output = output
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ShowcaseFixtureGenerator.timeZone
        calendar.firstWeekday = 2
        self.calendar = calendar
        self.rng = SeededGenerator(seed: ShowcaseFixtureGenerator.seed)

        let fm = FileManager.default
        try? fm.removeItem(at: output)
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        db = FMDatabase(path: output.appendingPathComponent("activities.db").path)
        db.open()
        GCActivitiesOrganizer.ensureDbStructure(db)
        GCHealthOrganizer.ensureDbStructure(db)
        organizer = GCActivitiesOrganizer(testModeWithDb: db)
    }

    // MARK: - Plan

    enum Kind {
        case easyRun, innerLoop, intervals, tempo, longRun, halfRace, tenKRace
        case parkRide, recoveryRide, poolSwim, strength, hike, ski
    }

    struct Planned {
        let kind: Kind
        let start: Date
    }

    /// The whole history, oldest first. Each weekday has its habit, skipped now and then;
    /// the season moves rides and hikes, and a ski week in late January replaces everything.
    func plan() -> [Planned] {
        let anchorDay = calendar.date(from: ShowcaseFixtureGenerator.anchor)!
        let first = calendar.date(byAdding: .day, value: -7 * ShowcaseFixtureGenerator.weeks + 1, to: anchorDay)!
        var rv: [Planned] = []
        var day = first
        while day <= anchorDay {
            let weekday = calendar.component(.weekday, from: day) // 1 = Sunday
            let month = calendar.component(.month, from: day)
            let dayOfMonth = calendar.component(.day, from: day)
            let summer = [11, 12, 1, 2, 3].contains(month)  // southern hemisphere
            let isAnchor = calendar.isDate(day, inSameDayAs: anchorDay)
            func at(_ hour: Int, _ minute: Int) -> Date {
                let jitter = Int(rng.uniform(-12, 12))
                return calendar.date(bySettingHour: hour, minute: max(0, min(59, minute + jitter)), second: 0, of: day)!
            }
            func add(_ kind: Kind, _ hour: Int, _ minute: Int, _ probability: Double) {
                if isAnchor || rng.chance(probability) {
                    rv.append(Planned(kind: kind, start: at(hour, minute)))
                }
            }
            // Ski week: the third week of July.
            if month == 7 && (14...20).contains(dayOfMonth) && (2...6).contains(weekday) {
                add(.ski, 9, 30, 0.95)
                day = calendar.date(byAdding: .day, value: 1, to: day)!
                continue
            }
            switch weekday {
            case 2: add(.strength, 18, 30, 0.7)
            case 3:
                let kind: Kind = rng.chance(0.6) ? .easyRun : .innerLoop
                add(kind, 6, 45, 0.85)
            case 4: add(.poolSwim, 19, 10, 0.75)
            case 5:
                let week = calendar.component(.weekOfYear, from: day)
                add(week % 2 == 0 ? .intervals : .tempo, 6, 40, 0.8)
            case 6: if summer { add(.recoveryRide, 7, 0, 0.25) }
            case 7: add(.parkRide, 7, 30, summer ? 0.85 : 0.45)
            case 1:
                if month == 5 && (15...21).contains(dayOfMonth) {
                    add(.halfRace, 8, 0, 1)
                } else if month == 9 && (1...7).contains(dayOfMonth) {
                    add(.tenKRace, 8, 30, 1)
                } else if (4...10).contains(month) && (8...14).contains(dayOfMonth) && !isAnchor {
                    add(.hike, 9, 0, 0.9)
                } else {
                    add(.longRun, 8, 10, 0.85)
                }
            default: break
            }
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return rv
    }

    // MARK: - Generate

    /// Write `activities.db`, the recent `track_<id>.db` files and `settings.plist`.
    func generate() throws {
        let anchorDay = calendar.date(from: ShowcaseFixtureGenerator.anchor)!
        let trackFrom = calendar.date(byAdding: .day, value: -ShowcaseFixtureGenerator.trackDays, to: anchorDay)!
        for planned in plan() {
            try autoreleasepool {
                try write(planned, withTrack: planned.start >= trackFrom)
            }
        }
        db.close()
        try writeSettings()
    }

    /// Years since the start, so the athlete gets a little faster over the two years.
    func fitness(_ date: Date) -> Double {
        let anchorDay = calendar.date(from: ShowcaseFixtureGenerator.anchor)!
        let years = anchorDay.timeIntervalSince(date) / (365.25 * 86_400)
        return 1.0 - 0.025 * years
    }

    func write(_ planned: Planned, withTrack: Bool) throws {
        count += 1
        let id = "__connectstats__\(ShowcaseFixtureGenerator.idBase + count)"
        let f = fitness(planned.start)
        var session: Session
        switch planned.kind {
        case .easyRun:
            session = run(name: "Easy loops", route: CentennialPark.grandDrive, distance: rng.uniform(8_400, 10_400),
                          pace: { _ in 2.95 * f })
        case .innerLoop:
            session = run(name: "Inner loop", route: CentennialPark.innerLoop, distance: rng.uniform(6_000, 9_000),
                          pace: { _ in 2.9 * f })
        case .intervals:
            let hard = 3.95 * f, easy = 2.7 * f
            session = run(name: "Intervals 5 × 1 km", route: CentennialPark.grandDrive, distance: 9_000,
                          pace: { s in
                              if s < 2_000 || s >= 7_000 { return easy }
                              return (s - 2_000).truncatingRemainder(dividingBy: 1_000) < 700 ? hard : easy * 0.85
                          },
                          laps: [2_000, 2_700, 3_000, 3_700, 4_000, 4_700, 5_000, 5_700, 6_000, 6_700, 7_000])
        case .tempo:
            session = run(name: "Tempo loop", route: CentennialPark.grandDrive, distance: rng.uniform(9_500, 11_000),
                          pace: { s in s < 1_500 ? 2.85 * f : 3.5 * f })
        case .longRun:
            session = run(name: "Long loops", route: CentennialPark.grandDrive, distance: rng.uniform(14_500, 21_500),
                          pace: { s in 2.85 * f * (1 - 0.000_002 * s) })
        case .halfRace:
            session = run(name: "Half marathon", route: CentennialPark.grandDrive, distance: 21_097,
                          pace: { _ in 3.55 * f }, effort: 1.08)
        case .tenKRace:
            session = run(name: "10K race", route: CentennialPark.grandDrive, distance: 10_000,
                          pace: { _ in 3.85 * f }, effort: 1.1)
        case .parkRide:
            let loops = Int(rng.uniform(10, 17))
            session = ride(name: "Park laps", loops: loops, speed: 7.7 * f, power: 205 / f)
        case .recoveryRide:
            session = ride(name: "Recovery spin", loops: 7, speed: 6.7 * f, power: 150 / f)
        case .poolSwim:
            session = summaryOnly(name: "Pool swim", type: GCActivityType(forKey: "lap_swimming"),
                                  distance: (rng.uniform(2_000, 3_000) / 100).rounded() * 100, speed: 0.86 * f,
                                  heartRate: 132, location: "Sydney")
        case .strength:
            session = summaryOnly(name: "Strength", type: GCActivityType(forKey: GCActivity.strengthTypeKey), distance: nil,
                                  duration: rng.uniform(2_400, 3_300), heartRate: 108, location: "Sydney")
            if withTrack {
                addSets(to: &session, seed: UInt64(count))
            }
        case .hike:
            session = hike()
        case .ski:
            session = summaryOnly(name: "Ski day", type: GCActivityType(forKey: GC_TYPE_SKI_DOWN),
                                  distance: rng.uniform(24_000, 41_000), speed: 3.2, heartRate: 121, location: "Thredbo")
        }
        try save(session, id: id, start: planned.start, withTrack: withTrack)
    }

    // MARK: - Sessions

    /// What is written for one activity: its summary, and the samples its track and laps
    /// come from (empty when it has no GPS).
    struct Session {
        var name: String
        var type: GCActivityType
        var location: String
        var samples: [Sample]
        var laps: [Double]           // lap start distances in meters, after 0
        var summary: [gcFieldFlag: Double] = [:]
        var extra: [String: (Double, String)] = [:]  // field key -> (value, unit key)
        /// Strength only: the sets and rests, `start` counted from 1970, and heart rate every 4 s.
        var sets: [StrengthSetMessage] = []
        var setHeartRates: [Double] = []
    }

    struct Sample {
        var t: Double
        var s: Double
        var coordinate: CLLocationCoordinate2D
        var altitude: Double
        var heartRate: Double
        var speed: Double
        var cadence: Double
        var power: Double?
    }

    /// Simulate one session on a route: speed follows `pace` with a little noise and slows
    /// uphill, heart rate lags behind the effort and drifts up, a sample every `step` s.
    func simulate(route: Route, distance: Double, step: Double, pace: (Double) -> Double,
                  restHR: Double, maxHR: Double, threshold: Double, effort: Double,
                  cadence: (Double) -> Double, power: ((Double, Double) -> Double)?) -> [Sample] {
        var samples: [Sample] = []
        var t = 0.0, s = 0.0
        var noise = 0.0
        var heartRate = restHR + 25
        var previousAltitude = route.altitude(at: 0)
        while true {
            let position = route.position(at: s)
            let altitude = route.altitude(at: s)
            let grade = s > 0 ? (altitude - previousAltitude) / max(1, samples.last.map { s - $0.s } ?? 1) : 0
            previousAltitude = altitude
            noise = 0.8 * noise + 0.2 * rng.gaussian() * 0.06
            var speed = pace(s) * (1 + noise) * (1 - min(0.35, max(-0.15, grade * 4)))
            speed = max(0.4, speed)
            let intensity = speed / threshold * effort + max(0, grade) * 3
            let target = min(maxHR, restHR + (maxHR - restHR) * min(1.0, 0.35 + 0.55 * intensity) + t / 3_600 * 4)
            heartRate += (target - heartRate) * min(1, step / 25)
            let jitter = CLLocationCoordinate2D(latitude: position.latitude + rng.gaussian() * 0.000_012,
                                                longitude: position.longitude + rng.gaussian() * 0.000_015)
            samples.append(Sample(t: t, s: s, coordinate: jitter, altitude: altitude + rng.gaussian() * 0.3,
                                  heartRate: (heartRate + rng.gaussian()).rounded(), speed: speed,
                                  cadence: cadence(speed).rounded(),
                                  power: power.map { max(0, ($0(speed, grade) + rng.gaussian() * 18).rounded()) }))
            if s >= distance { break }
            let dt = min(step, (distance - s) / speed)
            t += dt
            s = min(distance, s + speed * dt)
            if dt < step && s >= distance {
                // one last sample exactly at the end
                continue
            }
        }
        return samples
    }

    func run(name: String, route: Route, distance: Double, pace: @escaping (Double) -> Double,
             laps: [Double]? = nil, effort: Double = 1.0) -> Session {
        let samples = simulate(route: route, distance: distance, step: 4, pace: pace,
                               restHR: 52, maxHR: 186, threshold: 3.75, effort: effort,
                               cadence: { 160 + ($0 - 2.5) * 12 + self.rng.gaussian() * 1.5 }, power: nil)
        let autoLaps = stride(from: 1_000.0, to: distance, by: 1_000).map { $0 }
        return Session(name: name, type: GCActivityType.running(), location: "Centennial Park", samples: samples,
                       laps: laps ?? autoLaps)
    }

    func ride(name: String, loops: Int, speed: Double, power: Double) -> Session {
        let route = CentennialPark.grandDrive
        let distance = route.length * Double(loops)
        let samples = simulate(route: route, distance: distance, step: 5, pace: { _ in speed },
                               restHR: 52, maxHR: 178, threshold: 10, effort: 1.0,
                               cadence: { 82 + ($0 - 6) * 3 + self.rng.gaussian() * 2 },
                               power: { v, grade in power * (v / speed) * (1 + grade * 9) })
        let laps = (1..<loops).map { route.length * Double($0) }
        return Session(name: name, type: GCActivityType.cycling(), location: "Centennial Park", samples: samples, laps: laps)
    }

    func hike() -> Session {
        let route = BlueMountains.outAndBack
        let samples = simulate(route: route, distance: route.length, step: 6, pace: { s in s < route.length / 2 ? 0.95 : 1.25 },
                               restHR: 52, maxHR: 180, threshold: 2.4, effort: 1.0,
                               cadence: { 98 + ($0 - 1) * 20 }, power: nil)
        return Session(name: "Blue Mountains hike", type: GCActivityType.hiking(), location: "Blue Mountains",
                       samples: samples, laps: [route.length / 2])
    }

    func summaryOnly(name: String, type: GCActivityType, distance: Double?, speed: Double = 0,
                     duration: Double? = nil, heartRate: Double, location: String) -> Session {
        var session = Session(name: name, type: type, location: location, samples: [], laps: [])
        let seconds = duration ?? (distance! / speed) * rng.uniform(0.97, 1.03)
        session.summary[.sumDuration] = seconds.rounded()
        if let distance {
            session.summary[.sumDistance] = distance
            session.summary[.weightedMeanSpeed] = distance / seconds
        }
        session.summary[.weightedMeanHeartRate] = (heartRate + rng.gaussian() * 4).rounded()
        session.extra["MaxHeartRate"] = ((heartRate + 28 + rng.gaussian() * 4).rounded(), "bpm")
        session.extra["SumEnergy"] = ((seconds / 60 * rng.uniform(6.5, 8.5)).rounded(), "kilocalorie")
        return session
    }

    /// A planned workout of six exercises, the last one skipped. Its own random stream: the other
    /// activities stay as they were.
    func addSets(to session: inout Session, seed: UInt64) {
        var rng = SeededGenerator(seed: ShowcaseFixtureGenerator.seed &+ seed &* 7_919)
        struct Exercise { let category: String; let number: Int; let reps: [Int?]; let weight: Double }
        let plan = [
            Exercise(category: "squat", number: 37, reps: [12, 12, 10], weight: 16),       // goblet_squat
            Exercise(category: "push_up", number: 77, reps: [15, 12, 12], weight: 0),      // push_up
            Exercise(category: "row", number: 13, reps: [10, 10, 10], weight: 14),         // one_arm_bent_over_row
            Exercise(category: "plank", number: 43, reps: [nil, nil], weight: 0),          // plank
            Exercise(category: "deadlift", number: 0, reps: [8, 8, 6], weight: 60),        // barbell_deadlift
            Exercise(category: "lunge", number: 21, reps: [0], weight: 0),                 // dumbbell_lunge, skipped
        ]
        var t = 0.0
        func add(_ type: String, _ seconds: Double, _ fill: (inout StrengthSetMessage) -> Void = { _ in }) {
            // Milliseconds as in a FIT file; starts in whole seconds
            let duration = (seconds * 1_000).rounded() / 1_000
            var message = StrengthSetMessage(setType: type, start: Date(timeIntervalSince1970: t.rounded(.down)), duration: duration)
            fill(&message)
            session.sets.append(message)
            t += duration
        }
        for (step, exercise) in plan.enumerated() {
            for reps in exercise.reps {
                let seconds = reps.map { $0 == 0 ? 3 : Double($0) * rng.uniform(2.8, 3.6) } ?? rng.uniform(40, 60)
                add("active", seconds) {
                    $0.repetitions = reps.map(Double.init)
                    $0.weight = exercise.weight
                    $0.weightUnit = "kilogram"
                    $0.category = Array(repeating: exercise.category, count: 3).joined(separator: "|")
                    $0.categorySubtype = Array(repeating: "\(exercise.number)", count: 3).joined(separator: "|")
                    $0.workoutStep = step
                }
                add("rest", rng.uniform(50, 95))
            }
        }
        // Heart rate climbs in a set and falls back in a rest
        var heartRate = 92.0
        for at in stride(from: 0.0, through: t, by: 4) {
            let current = session.sets.last { $0.start!.timeIntervalSince1970 <= at }
            heartRate += ((current?.isRest == false ? 142 : 96) - heartRate) * 0.07
            session.setHeartRates.append((heartRate + rng.gaussian()).rounded())
        }
        session.summary[.sumDuration] = t.rounded()
        session.summary[.weightedMeanHeartRate] = (session.setHeartRates.reduce(0, +) / Double(session.setHeartRates.count)).rounded()
        session.extra["MaxHeartRate"] = (session.setHeartRates.max()!, "bpm")
        session.extra["SumEnergy"] = ((t / 60 * 6).rounded(), "kilocalorie")
    }

    // MARK: - Save

    func field(_ flag: gcFieldFlag, _ type: String) -> GCField {
        GCField(for: flag, andActivityType: type)!
    }

    func value(_ field: GCField, _ unit: String, _ v: Double) -> GCActivitySummaryValue {
        GCActivitySummaryValue(for: field, value: GCNumberWithUnit(unit: GCUnit(forKey: unit)!, andValue: v))
    }

    /// Summary of the samples between two distances, in the store units.
    func summary(of samples: ArraySlice<Sample>, cadenceUnit: String) -> [gcFieldFlag: (Double, String)] {
        guard let first = samples.first, let last = samples.last, last.t > first.t else { return [:] }
        var rv: [gcFieldFlag: (Double, String)] = [:]
        let duration = last.t - first.t
        let distance = last.s - first.s
        rv[.sumDuration] = (duration.rounded(), "second")
        rv[.sumDistance] = (distance, "meter")
        rv[.weightedMeanSpeed] = (distance / duration, "mps")
        rv[.weightedMeanHeartRate] = ((samples.map(\.heartRate).reduce(0, +) / Double(samples.count)).rounded(), "bpm")
        rv[.cadence] = ((samples.map(\.cadence).reduce(0, +) / Double(samples.count)).rounded(), cadenceUnit)
        let powers = samples.compactMap(\.power)
        if !powers.isEmpty {
            rv[.power] = ((powers.reduce(0, +) / Double(powers.count)).rounded(), "watt")
        }
        return rv
    }

    func save(_ session: Session, id: String, start: Date, withTrack: Bool) throws {
        let act = GCActivity()
        act.activityId = id
        act.activityName = session.name
        act.location = session.location
        act.date = start
        act.changeActivityType(session.type)
        act.downloadMethod = .methodFitFile   // local data: never downloads a track
        act.db = db
        let type = act.activityType ?? GC_TYPE_OTHER
        let cadenceUnit = GCTrackPoint.unit(forField: .cadence, andActivityType: type)?.key ?? "stepsPerMinute"

        var values: [GCField: GCActivitySummaryValue] = [:]
        if session.samples.isEmpty {
            for (flag, v) in session.summary {
                let unit = GCTrackPoint.unit(forField: flag, andActivityType: type)?.key ?? "dimensionless"
                values[field(flag, type)] = value(field(flag, type), unit, v)
            }
        } else {
            let samples = session.samples
            for (flag, (v, unit)) in summary(of: samples[...], cadenceUnit: cadenceUnit) {
                values[field(flag, type)] = value(field(flag, type), unit, v)
            }
            var gain = 0.0, loss = 0.0
            var last = samples[0].altitude
            for sample in samples.dropFirst() {
                let d = sample.altitude - last
                if abs(d) >= 0.8 { // ignore the sensor noise, as a device does
                    if d > 0 { gain += d } else { loss -= d }
                    last = sample.altitude
                }
            }
            let duration = samples.last!.t
            var extra: [String: (Double, String)] = [
                "GainElevation": (gain.rounded(), "meter"),
                "LossElevation": (loss.rounded(), "meter"),
                "MaxHeartRate": (samples.map(\.heartRate).max()!, "bpm"),
                "MaxSpeed": (samples.map(\.speed).max()!, "mps"),
                "MaxElevation": (samples.map(\.altitude).max()!.rounded(), "meter"),
                "MinElevation": (samples.map(\.altitude).min()!.rounded(), "meter"),
            ]
            let powers = samples.compactMap(\.power)
            if !powers.isEmpty {
                extra["MaxPower"] = (powers.max()!, "watt")
                extra["SumEnergy"] = ((powers.reduce(0, +) / Double(powers.count)) * duration / 1_000, "kilocalorie")
            } else {
                extra["SumEnergy"] = ((samples.last!.s / 1_000 * 68).rounded(), "kilocalorie")
            }
            for (key, (v, unit)) in extra {
                if let f = GCField(forKey: key, andActivityType: type) {
                    values[f] = value(f, unit, v)
                }
            }
            act.beginCoordinate = samples[0].coordinate
        }
        for (key, (v, unit)) in session.extra {
            if let f = GCField(forKey: key, andActivityType: type) {
                values[f] = value(f, unit, v)
            }
        }
        act.updateSummaryData(values)
        act.updateMetaData([
            GC_META_DEVICE: GCActivityMetaValue(forDisplay: ShowcaseFixtureGenerator.device, andField: GC_META_DEVICE),
        ])
        guard organizer.registerActivity(act, forActivityId: id) else {
            throw NSError(domain: "ShowcaseFixture", code: 1, userInfo: [NSLocalizedDescriptionKey: "not registered: \(id) \(session.name)"])
        }
        guard withTrack, !session.samples.isEmpty || !session.sets.isEmpty else { return }

        let trackdb = FMDatabase(path: output.appendingPathComponent("track_\(id).db").path)
        trackdb.open()
        act.trackdb = trackdb
        var points: [GCTrackPoint] = []
        for (i, bpm) in session.setHeartRates.enumerated() {
            let hr = field(.weightedMeanHeartRate, type)
            if let point = GCTrackPoint(coordinate2D: CLLocationCoordinate2D(latitude: 0, longitude: 0),
                                        at: start.addingTimeInterval(Double(i) * 4), for: [hr: value(hr, "bpm", bpm)], in: act) {
                points.append(point)
                act.trackFlags |= point.trackFlags
            }
        }
        if !session.sets.isEmpty {
            act.strengthSetMessages = session.sets.map {
                var message = $0
                message.start = $0.start.map { start.addingTimeInterval($0.timeIntervalSince1970) }
                return message
            }
        }
        for sample in session.samples {
            let pointValues: [GCField: GCActivitySummaryValue] = [
                field(.sumDistance, type): value(field(.sumDistance, type), "meter", sample.s),
                field(.weightedMeanSpeed, type): value(field(.weightedMeanSpeed, type), "mps", sample.speed),
                field(.weightedMeanHeartRate, type): value(field(.weightedMeanHeartRate, type), "bpm", sample.heartRate),
                field(.altitudeMeters, type): value(field(.altitudeMeters, type), "meter", sample.altitude),
                field(.cadence, type): value(field(.cadence, type), cadenceUnit, sample.cadence),
            ].merging(sample.power.map { [field(.power, type): value(field(.power, type), "watt", $0)] } ?? [:]) { a, _ in a }
            if let point = GCTrackPoint(coordinate2D: sample.coordinate, at: start.addingTimeInterval(sample.t),
                                        for: pointValues, in: act) {
                points.append(point)
                act.trackFlags |= point.trackFlags
            }
        }
        var laps: [GCLap] = []
        let bounds = [0.0] + session.laps + [Double.infinity]
        for i in 0..<(bounds.count - 1) {
            let slice = session.samples[...].filter { $0.s >= bounds[i] && $0.s <= bounds[i + 1] }
            guard let first = slice.first else { continue }
            var lapValues: [GCField: GCActivitySummaryValue] = [:]
            for (flag, (v, unit)) in summary(of: slice[...], cadenceUnit: cadenceUnit) {
                lapValues[field(flag, type)] = value(field(flag, type), unit, v)
            }
            if let lap = GCLap(summaryValues: lapValues, starting: start.addingTimeInterval(first.t),
                               at: first.coordinate, for: act) {
                laps.append(lap)
            }
        }
        act.saveTrackpoints(points, andLaps: laps)
        trackdb.close()
        tracks += 1
    }

    // MARK: - Settings

    /// A profile with no service (nothing to sign in to), the modern UI, no refresh at
    /// start, metric units, and the first-run flow already seen.
    func writeSettings() throws {
        let profiles = GCAppProfiles.singleProfile(withValues: [
            CONFIG_REFRESH_STARTUP: false,
        ])!
        let settings = NSMutableDictionary()
        profiles.save(toSettings: settings)
        settings[CONFIG_LAST_USED_VERSION] = 1
        settings[CONFIG_LEGACY_UI] = 0   // modern UI (the default; explicit so a fixture never opens legacy)
        settings[CONFIG_UNIT_SYSTEM] = gcUnitSystem.metric.rawValue
        let url = output.appendingPathComponent("settings.plist")
        guard settings.write(to: url, atomically: true) else {
            throw NSError(domain: "ShowcaseFixture", code: 2, userInfo: [NSLocalizedDescriptionKey: "can't write \(url.path)"])
        }
    }
}

// MARK: - Randomness

/// SplitMix64, so the fixture is the same on every machine and Swift version
/// (`Double.random(in:using:)` makes no such promise).
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(UInt64(1) << 53) }
    mutating func uniform(_ low: Double, _ high: Double) -> Double { low + (high - low) * unit() }
    mutating func chance(_ p: Double) -> Bool { unit() < p }
    mutating func gaussian() -> Double {
        let u1 = max(unit(), 1e-12), u2 = unit()
        return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}

// MARK: - Routes

/// A route drawn in km in a local frame (`u` along `bearing`, `v` 90° to its left), with an
/// altitude model. Closed routes repeat.
struct Route {
    let origin: CLLocationCoordinate2D
    let bearing: Double
    let points: [(u: Double, v: Double)]
    let closed: Bool
    let altitudeModel: (Double, Double) -> Double
    let cumulative: [Double]

    init(origin: CLLocationCoordinate2D, bearing: Double, points: [(u: Double, v: Double)], closed: Bool,
         altitude: @escaping (Double, Double) -> Double) {
        self.origin = origin
        self.bearing = bearing
        self.points = closed ? points + [points[0]] : points
        self.closed = closed
        self.altitudeModel = altitude
        var cumulative = [0.0]
        for i in 1..<self.points.count {
            let a = self.points[i - 1], b = self.points[i]
            cumulative.append(cumulative[i - 1] + ((b.u - a.u) * (b.u - a.u) + (b.v - a.v) * (b.v - a.v)).squareRoot() * 1_000)
        }
        self.cumulative = cumulative
    }

    /// Length in meters of one pass.
    var length: Double { cumulative.last! }

    func local(at s: Double) -> (u: Double, v: Double) {
        var d = closed ? s.truncatingRemainder(dividingBy: length) : min(s, length)
        if d < 0 { d += length }
        var i = 1
        while i < cumulative.count - 1 && cumulative[i] < d { i += 1 }
        let a = points[i - 1], b = points[i]
        let span = cumulative[i] - cumulative[i - 1]
        let f = span > 0 ? (d - cumulative[i - 1]) / span : 0
        return (a.u + (b.u - a.u) * f, a.v + (b.v - a.v) * f)
    }

    func position(at s: Double) -> CLLocationCoordinate2D {
        let p = local(at: s)
        let b = bearing * .pi / 180, left = b - .pi / 2
        let north = p.u * cos(b) + p.v * cos(left)
        let east = p.u * sin(b) + p.v * sin(left)
        return CLLocationCoordinate2D(latitude: origin.latitude + north / 111.32,
                                      longitude: origin.longitude + east / (111.32 * cos(origin.latitude * .pi / 180)))
    }

    func altitude(at s: Double) -> Double {
        let p = local(at: s)
        return altitudeModel(p.u, p.v)
    }

    /// Corners cut at `r` km on each side, so a track turns like a path, not a ruler.
    static func rounded(_ points: [(u: Double, v: Double)], closed: Bool, r: Double = 0.06) -> [(u: Double, v: Double)] {
        var rv: [(u: Double, v: Double)] = []
        let n = points.count
        for i in 0..<n {
            let p = points[i]
            guard closed || (i > 0 && i < n - 1) else { rv.append(p); continue }
            let a = points[(i - 1 + n) % n], b = points[(i + 1) % n]
            func toward(_ q: (u: Double, v: Double)) -> (u: Double, v: Double) {
                let d = ((q.u - p.u) * (q.u - p.u) + (q.v - p.v) * (q.v - p.v)).squareRoot()
                let f = min(0.45, r / max(d, 1e-9))
                return (p.u + (q.u - p.u) * f, p.v + (q.v - p.v) * f)
            }
            rv.append(toward(a))
            rv.append(toward(b))
        }
        return rv
    }
}

/// Centennial Park, Sydney. Grand Drive, the ~3.6 km loop runners and cyclists lap, drawn
/// as a slightly irregular oval around the park's centre (`u` north, `v` west), and a
/// shorter inner loop on the park's paths.
enum CentennialPark {
    static let origin = CLLocationCoordinate2D(latitude: -33.8975, longitude: 151.2330)

    static func altitude(_ u: Double, _ v: Double) -> Double {
        // The park rises gently to the south-east.
        38 - 9 * u - 6 * v + 3 * sin(u * 7)
    }

    static func oval(_ a: Double, _ b: Double, wobble: Double) -> [(u: Double, v: Double)] {
        (0..<72).map { i in
            let t = Double(i) / 72 * 2 * .pi
            let r = 1 + wobble * sin(3 * t + 0.7)
            return (a * r * cos(t), b * r * sin(t))
        }
    }

    static let grandDrive = Route(origin: origin, bearing: 0, points: oval(0.66, 0.52, wobble: 0.05),
                                  closed: true, altitude: altitude)
    static let innerLoop = Route(origin: origin, bearing: 0, points: oval(0.42, 0.31, wobble: 0.08),
                                 closed: true, altitude: altitude)
}

/// Wentworth Falls, Blue Mountains: switchbacks down into the valley and back up.
enum BlueMountains {
    static let origin = CLLocationCoordinate2D(latitude: -33.7280, longitude: 150.3760)

    static let down: [(u: Double, v: Double)] = (0...14).map { i in
        let u = Double(i) * 0.125
        return (u, i == 0 || i == 14 ? 0 : (i % 2 == 0 ? 0.09 : -0.09))
    }

    static let outAndBack = Route(origin: origin, bearing: 180,
                                  points: Route.rounded(down + down.reversed().dropFirst(), closed: false, r: 0.03),
                                  closed: false,
                                  altitude: { u, _ in
                                      let x = min(1, max(0, u / 1.75))
                                      return 870 - 310 * x * x * (3 - 2 * x)
                                  })
}
