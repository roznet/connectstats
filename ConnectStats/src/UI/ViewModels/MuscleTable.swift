//  MIT License
//
//  Created on 26/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation

/// The muscles the app shows, from the top of the body down. The raw values are the keys of
/// `exercise_muscles.json`, each has a shape in `BodyFigure` and a name `ui.muscle.<raw value>`.
enum Muscle: String, CaseIterable, Hashable {
    case shoulders, traps, chest, lats, biceps, triceps, forearm
    case abs, obliques
    case lowerBack = "lower_back"
    case hips, glutes, abductors, adductors, quads, hamstrings, calves
}

/// Which muscles an exercise works: `exercise_muscles.json`, written by the build
/// (`scripts/exercise_muscles.py`; the schema is in `designs/ui-modern-foundation.md`).
struct MuscleTable {
    struct Targets: Equatable {
        let main: [Muscle]
        let helping: [Muscle]
    }

    /// Changes with the content, "sample" for the short table of a build without the real one.
    /// Anything saved from this table is stale when it differs.
    let revision: String
    /// Category -> number -> muscles.
    let exercises: [String: [String: Targets]]
    /// Category -> muscles, when the exercise itself isn't in the table.
    let fallbacks: [String: Targets]
    /// Licence texts of its sources, to be shown.
    let notices: [String]

    static let version = 1
    static let empty = MuscleTable(revision: "", exercises: [:], fallbacks: [:], notices: [])

    static let shared: MuscleTable = {
        guard let url = Bundle.main.url(forResource: "exercise_muscles", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return .empty }
        return MuscleTable(data: data) ?? .empty
    }()

    var isEmpty: Bool { exercises.isEmpty && fallbacks.isEmpty }

    /// `nil` for an exercise whose muscles aren't known.
    func targets(category: String, number: Int?) -> Targets? {
        number.flatMap { exercises[category]?[String($0)] } ?? fallbacks[category]
    }
}

extension MuscleTable {
    private struct File: Decodable {
        let version: Int
        let revision: String
        let muscles: [String]
        /// `[main, helping]`, as positions in `muscles`.
        let exercises: [String: [String: [[Int]]]]
        let fallbacks: [String: [[Int]]]
        let notices: [String]
    }

    /// `nil` when it isn't the version this app reads, names a muscle it doesn't know, or has an exercise
    /// with a muscle twice, which would count its sets twice: no card rather than a wrong one. The build
    /// checks the same.
    init?(data: Data) {
        guard let file = try? JSONDecoder().decode(File.self, from: data), file.version == MuscleTable.version else { return nil }
        let muscles = file.muscles.compactMap(Muscle.init(rawValue:))
        guard muscles.count == file.muscles.count else { return nil }
        func targets(_ positions: [[Int]]) -> Targets? {
            let all = Array(positions.joined())
            guard positions.count == 2, all.allSatisfy(muscles.indices.contains), Set(all).count == all.count else { return nil }
            return Targets(main: positions[0].map { muscles[$0] }, helping: positions[1].map { muscles[$0] })
        }
        let exercises = file.exercises.mapValues { $0.compactMapValues(targets) }
        let fallbacks = file.fallbacks.compactMapValues(targets)
        // One left out would take the muscles of its category without a word
        guard fallbacks.count == file.fallbacks.count,
              exercises.allSatisfy({ $1.count == file.exercises[$0]?.count }) else { return nil }
        self.init(revision: file.revision,
                  exercises: exercises,
                  fallbacks: fallbacks,
                  notices: file.notices)
    }
}

/// How much each muscle was targeted by the sets of some sessions. Pure.
struct MuscleTally {
    struct Amount: Equatable {
        var sets = 0
        /// Seconds. `nil` when no set has a duration: missing, not 0.
        var time: Double?

        fileprivate mutating func add(_ set: StrengthSet) {
            sets += 1
            if let duration = set.duration { time = (time ?? 0) + duration }
        }
    }

    struct Exercise: Equatable {
        let exercise: StrengthExercise
        /// Whether the muscle is a main one of the exercise.
        let isMain: Bool
        var amount = Amount()
    }

    struct Work: Equatable {
        var main = Amount()
        var helping = Amount()
        /// In the order they were done.
        var exercises: [Exercise] = []
    }

    /// Only the muscles that were targeted.
    private(set) var work: [Muscle: Work] = [:]
    /// The sets behind `work`, each counted once.
    private(set) var counted = Amount()
    /// Those of `counted` without a duration, missing from every time.
    private(set) var untimed = 0
    /// Sets whose exercise isn't certain or isn't known at all: never guessed.
    private(set) var unnamed = 0
    /// Sets of exercises whose muscles the table doesn't have, in the order they were done.
    private(set) var unmapped: [Exercise] = []

    init(sessions: [StrengthSession], table: MuscleTable) {
        for set in sessions.flatMap(\.done) {
            guard case let .named(category, number) = set.exercise else {
                unnamed += 1
                continue
            }
            guard let targets = table.targets(category: category, number: number) else {
                MuscleTally.add(set, to: &unmapped, isMain: false)
                continue
            }
            counted.add(set)
            if set.duration == nil { untimed += 1 }
            for muscle in targets.main {
                work[muscle, default: Work()].main.add(set)
                MuscleTally.add(set, to: &work[muscle, default: Work()].exercises, isMain: true)
            }
            for muscle in targets.helping {
                work[muscle, default: Work()].helping.add(set)
                MuscleTally.add(set, to: &work[muscle, default: Work()].exercises, isMain: false)
            }
        }
    }

    private static func add(_ set: StrengthSet, to exercises: inout [Exercise], isMain: Bool) {
        let index = exercises.firstIndex { $0.exercise == set.exercise } ?? exercises.count
        if index == exercises.count { exercises.append(Exercise(exercise: set.exercise, isMain: isMain)) }
        exercises[index].amount.add(set)
    }
}
