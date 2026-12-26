//  MIT License
//
//  Created on 26/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation

/// The muscles card, ready to render: a body shaded by how much each muscle was targeted, and the
/// numbers behind it.
struct MuscleModel {
    enum Metric: Hashable { case sets, time }

    struct ExerciseRow: Identifiable, Hashable {
        let id: Int
        let title: String
        /// "3 sets", "2:15".
        let value: String
        let isMain: Bool
    }

    struct Row: Identifiable, Hashable {
        var id: Muscle { muscle }
        let muscle: Muscle
        let title: String
        /// "15 + 12": as main and as helping muscle, never added up. "15" when it never helped.
        let value: String
        let accessibilityValue: String
        /// Of the bar of the longest row.
        let mainFraction: Double
        let helpingFraction: Double
        /// Shade, 1...`MuscleModel.steps`.
        let step: Int
        let exercises: [ExerciseRow]
    }

    static let steps = 4
    /// Of a set, for the shading and the order only.
    static let helpingWeight = 0.5

    /// What can be chosen, the first one is shown.
    let metrics: [Metric]
    /// The most targeted muscle first. Empty when no set could be drawn.
    let rows: [Metric: [Row]]
    /// "Not targeted: chest, triceps". `nil` when all were, or none could be drawn.
    let notTargeted: String?
    /// The sets that aren't drawn, and why.
    let notes: [String]
}

extension StrengthBuilder {

    /// `nil` when there is nothing to say: no set done, or no table.
    /// - Parameter isPartial: some sessions of the period aren't in `sessions`.
    func muscles(for sessions: [StrengthSession], table: MuscleTable = .shared, isPartial: Bool = false) -> MuscleModel? {
        guard !table.isEmpty else { return nil }
        let tally = MuscleTally(sessions: sessions, table: table)
        guard !tally.work.isEmpty || tally.unnamed > 0 || !tally.unmapped.isEmpty else { return nil }

        let metrics: [MuscleModel.Metric] = tally.counted.time == nil ? [.sets] : [.sets, .time]
        var rows: [MuscleModel.Metric: [MuscleModel.Row]] = [:]
        for metric in metrics { rows[metric] = muscleRows(tally, metric) }

        var notTargeted: String?
        let missing = Muscle.allCases.filter { tally.work[$0] == nil }
        if !tally.work.isEmpty, !missing.isEmpty {
            notTargeted = String(format: s(isPartial ? "ui.muscles.not.targeted.partial" : "ui.muscles.not.targeted"),
                                 missing.map { name($0).lowercased(with: locale) }.joined(separator: ", "))
        }
        var notes: [String] = []
        if tally.unnamed > 0 { notes.append(plural("ui.muscles.unnamed", tally.unnamed)) }
        if !tally.unmapped.isEmpty {
            let count = tally.unmapped.reduce(0) { $0 + $1.amount.sets }
            let names = tally.unmapped.map { name($0.exercise) }.joined(separator: ", ")
            notes.append(plural("ui.muscles.unmapped", count) + " " + names)
        }
        if metrics.contains(.time), tally.untimed > 0 { notes.append(plural("ui.muscles.untimed", tally.untimed)) }
        return MuscleModel(metrics: metrics, rows: rows, notTargeted: notTargeted, notes: notes)
    }

    func name(_ muscle: Muscle) -> String { s("ui.muscle.\(muscle.rawValue)") }

    private func muscleRows(_ tally: MuscleTally, _ metric: MuscleModel.Metric) -> [MuscleModel.Row] {
        func number(_ amount: MuscleTally.Amount) -> Double {
            metric == .sets ? Double(amount.sets) : amount.time ?? 0
        }
        func score(_ work: MuscleTally.Work) -> Double {
            number(work.main) + MuscleModel.helpingWeight * number(work.helping)
        }
        func text(_ amount: MuscleTally.Amount) -> String {
            if metric == .sets { return "\(amount.sets)" }
            return amount.sets == 0 ? "0" : amount.time.map(time) ?? "—"
        }
        func spoken(_ amount: MuscleTally.Amount) -> String {
            metric == .sets ? plural("ui.strength.sets", amount.sets) : text(amount)
        }

        let worked = Muscle.allCases.compactMap { muscle in tally.work[muscle].map { (muscle: muscle, work: $0, score: score($0)) } }
        let highest = worked.map(\.score).max() ?? 0
        let longest = worked.map { number($0.work.main) + number($0.work.helping) }.max() ?? 0
        // Equal scores stay in the order of the body: `sorted` doesn't promise to keep it
        let order = worked.enumerated().sorted { ($1.element.score, $0.offset) < ($0.element.score, $1.offset) }.map(\.element)
        return order.map { muscle, work, score in
            // A muscle that was worked is never without a shade, even when its sets have no time.
            // A little less before rounding up: half of the highest is step 2 also when it isn't exact.
            let step = highest > 0 ? Int((score / highest * Double(MuscleModel.steps) - 1e-9).rounded(.up)) : 1
            var value = text(work.main)
            var accessible: [String] = []
            if work.main.sets > 0 { accessible.append(String(format: s("ui.muscles.main.n"), spoken(work.main))) }
            if work.helping.sets > 0 {
                value += " + " + text(work.helping)
                accessible.append(String(format: s("ui.muscles.helping.n"), spoken(work.helping)))
            }
            return MuscleModel.Row(
                muscle: muscle, title: name(muscle), value: value, accessibilityValue: accessible.joined(separator: ", "),
                mainFraction: longest > 0 ? number(work.main) / longest : 0,
                helpingFraction: longest > 0 ? number(work.helping) / longest : 0,
                step: min(max(step, 1), MuscleModel.steps),
                exercises: (work.exercises.filter(\.isMain) + work.exercises.filter { !$0.isMain }).enumerated().map { i, exercise in
                    MuscleModel.ExerciseRow(id: i, title: name(exercise.exercise), value: spoken(exercise.amount), isMain: exercise.isMain)
                })
        }
    }
}
