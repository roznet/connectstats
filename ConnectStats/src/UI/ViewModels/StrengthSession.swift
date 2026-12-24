//  MIT License
//
//  Created on 24/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation

/// The exercise of a set, as far as the file says it.
enum StrengthExercise: Hashable {
    /// The file gives exactly one. No number: only its category is known.
    case named(category: String, number: Int?)
    /// The watch hesitated: display names, none of them certain.
    case candidates([String])
    case unknown

    /// The rules of the server (`exercise_view`, `connectstats_server/mcp_server/connectstats_mcp/detail.py`):
    /// in a free session the watch writes several categories for one set, or `unknown`, and there can
    /// be fewer numbers than categories. Then nothing says which belongs to which, and only the
    /// categories are kept.
    init(category: String?, subtype: String?) {
        func slots(_ text: String?) -> [String] {
            guard let text, !text.isEmpty else { return [] }
            return text.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        }
        struct Pair: Hashable { let category: String; let number: Int? }
        let categories = slots(category)
        let numbers = slots(subtype).map { Int($0) }
        let paired = categories.count == numbers.count
        var found: [Pair] = []
        for (i, name) in categories.enumerated() where !name.isEmpty && name != "unknown" {
            let pair = Pair(category: name, number: paired ? numbers[i] : nil)
            if !found.contains(pair) { found.append(pair) }
        }
        guard let first = found.first else {
            self = .unknown
            return
        }
        if found.count == 1, !categories.contains("unknown"), paired || numbers.allSatisfy({ $0 == nil }) {
            self = .named(category: first.category, number: first.number)
            return
        }
        var names: [String] = []
        for pair in found {
            let name = ExerciseNames.shared.name(category: pair.category, number: pair.number)
            if !names.contains(name) { names.append(name) }
        }
        self = .candidates(names)
    }
}

/// Garmin's exercise names: category -> number -> name (`exercise_names.json`, from the FIT
/// profile; how to regenerate it is in `designs/ui-modern-foundation.md`). In English only.
struct ExerciseNames {
    static let shared: ExerciseNames = {
        guard let url = Bundle.main.url(forResource: "exercise_names", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let table = try? JSONDecoder().decode([String: [String: String]].self, from: data) else {
            return ExerciseNames(table: [:])
        }
        return ExerciseNames(table: table)
    }()

    let table: [String: [String: String]]

    /// The category's name when the number is missing, or newer than the table.
    func name(category: String, number: Int?) -> String {
        guard let number, let name = table[category]?[String(number)] else {
            return ExerciseNames.readable(category)
        }
        // "row" is also an exercise without a band
        if category == "banded_exercises", !name.contains("band") {
            return ExerciseNames.readable("banded_" + name)
        }
        return ExerciseNames.readable(name)
    }

    /// "one_arm_row" -> "One arm row"
    static func readable(_ key: String) -> String {
        let text = key.replacingOccurrences(of: "_", with: " ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

/// One set of a strength activity, with the rest that follows it.
struct StrengthSet: Identifiable {
    /// A set recorded with 0 reps and shorter than this was skipped: the user stepped over it on the
    /// watch. Longer, it is a hold.
    static let skippedBelow: Double = 10

    /// Position among the sets of the activity, rests not counted.
    let id: Int
    let message: StrengthSetMessage
    let exercise: StrengthExercise
    /// Seconds.
    var restAfter: Double?
    var averageHeartRate: Double?
    var maxHeartRate: Double?

    var duration: Double? { message.duration }
    /// `nil` when the file has none, or has 0: a hold, or a skipped set.
    var reps: Int? { message.repetitions.flatMap { $0 >= 1 ? Int($0.rounded()) : nil } }
    /// kg. The file has 0 when none was entered.
    var weight: Double? { message.weight.flatMap { $0 > 0 ? $0 : nil } }

    var isSkipped: Bool {
        guard message.repetitions == 0, let duration else { return false }
        return duration < StrengthSet.skippedBelow
    }
}

/// The sets of an activity, interpreted. Pure: from the raw messages and the heart rate samples.
struct StrengthSession {
    let messages: [StrengthSetMessage]
    let sets: [StrengthSet]

    struct HeartRateSample {
        let time: Date
        let bpm: Double
    }

    /// `heartRate` in time order. A sample of 0 or less is a point without heart rate.
    init(messages: [StrengthSetMessage], heartRate: [HeartRateSample] = []) {
        self.messages = messages
        var sets: [StrengthSet] = []
        for message in messages {
            if message.isRest {
                // Rest before the first set follows no set
                if let duration = message.duration, !sets.isEmpty {
                    sets[sets.count - 1].restAfter = (sets[sets.count - 1].restAfter ?? 0) + duration
                }
                continue
            }
            var set = StrengthSet(id: sets.count, message: message,
                                  exercise: StrengthExercise(category: message.category, subtype: message.categorySubtype))
            if let start = message.start, let duration = message.duration, duration > 0,
               let found = StrengthSession.heartRate(heartRate, from: start, to: start.addingTimeInterval(duration)) {
                set.averageHeartRate = found.average
                set.maxHeartRate = found.max
            }
            sets.append(set)
        }
        self.sets = sets
    }

    /// `nil` for an activity that wasn't read for sets or has none. Needs the trackpoints loaded.
    init?(activity: GCActivity) {
        guard let messages = activity.strengthSetMessages, messages.contains(where: { !$0.isRest }) else { return nil }
        let points = activity.trackpoints ?? []
        self.init(messages: messages, heartRate: points.map { HeartRateSample(time: $0.time, bpm: $0.heartRateBpm) })
    }

    var done: [StrengthSet] { sets.filter { !$0.isSkipped } }
    /// `nil` when no set has reps: missing, not 0.
    var totalReps: Int? {
        let reps = done.compactMap(\.reps)
        return reps.isEmpty ? nil : reps.reduce(0, +)
    }
    var workTime: Double? {
        let durations = done.compactMap(\.duration)
        return durations.isEmpty ? nil : durations.reduce(0, +)
    }

    /// A sample holds until the next one, but no longer than this: after that, nothing was recorded.
    static let longestHold: Double = 30

    /// Average weighted by time (the watch doesn't record at a steady rate) and maximum between two times.
    static func heartRate(_ samples: [HeartRateSample], from: Date, to: Date) -> (average: Double, max: Double)? {
        var sum = 0.0, time = 0.0, highest = 0.0
        for (i, sample) in samples.enumerated() {
            if sample.time >= to { break }
            guard sample.bpm > 0 else { continue }
            var until = sample.time.addingTimeInterval(longestHold)
            if i + 1 < samples.count { until = min(until, samples[i + 1].time) }
            let seconds = min(until, to).timeIntervalSince(max(sample.time, from))
            guard seconds > 0 else { continue }
            sum += sample.bpm * seconds
            time += seconds
            highest = max(highest, sample.bpm)
        }
        return time > 0 ? (sum / time, highest) : nil
    }
}
