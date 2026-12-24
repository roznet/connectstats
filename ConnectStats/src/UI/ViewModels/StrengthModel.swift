//  MIT License
//
//  Created on 24/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils

/// The exercises card of the activity detail, ready to render.
struct StrengthModel {

    struct SetRow: Identifiable, Hashable {
        /// `StrengthSet.id`, what the set screen takes.
        let id: Int
        let exercise: String
        /// "Set 2", counted within its exercise.
        let title: String
        /// "12 reps", "45 s", "Skipped – 0 reps".
        let effort: String
        let weight: String?
        /// Only when `effort` isn't already the time.
        let duration: String?
        let averageHeartRate: String?
        let maxHeartRate: String?
        let rest: String?
        let isSkipped: Bool
    }

    struct Group: Identifiable, Hashable {
        /// The first set of the exercise.
        let id: Int
        let title: String
        /// "12 · 12 · 10 × 16 kg"
        let summary: String
        /// Lowest and highest of the maximum heart rate of the sets, "118–126".
        let heartRate: String?
        let isSkipped: Bool
        let rows: [SetRow]
    }

    /// One piece of the session's timeline, as fractions of its length.
    struct Segment: Identifiable, Hashable {
        enum Kind: Hashable { case work, rest, skipped }
        let id: Int
        let start: Double
        let length: Double
        let kind: Kind
    }

    /// "9 sets · 81 reps"
    let title: String
    let groups: [Group]
    /// In the order they were done.
    let sets: [SetRow]
    let timeline: [Segment]
    /// Header tiles: sets, reps, work time. Only what the activity has.
    let kpis: [ActivityRowModel.Metric]
}

/// The set screen: values under the chart, and everything the file says about the set.
struct StrengthSetDetailModel {
    let index: Int
    let count: Int
    let title: String
    let subtitle: String
    let values: [ActivityDetailModel.MetricRow]
    let recorded: [ActivityDetailModel.MetricRow]
}

/// Pure builder `(session, unit system, locale) -> StrengthModel, StrengthSetDetailModel`.
struct StrengthBuilder {
    let system: gcUnitSystem
    let locale: Locale

    private var bundle: Bundle { L10n.bundle(for: locale) }
    private func s(_ key: String) -> String { L10n.string(key, bundle: bundle) }

    // MARK: Card

    /// - Parameter duration: of the activity, seconds, for "12:10 of 21:40".
    func model(for session: StrengthSession, duration: Double?) -> StrengthModel {
        let titles = setTitles(session)
        let rows = session.sets.map { row(for: $0, title: titles[$0.id] ?? "") }

        var order: [StrengthExercise] = []
        var byExercise: [StrengthExercise: [StrengthSet]] = [:]
        for set in session.sets {
            if byExercise[set.exercise] == nil { order.append(set.exercise) }
            byExercise[set.exercise, default: []].append(set)
        }
        let groups = order.compactMap { exercise -> StrengthModel.Group? in
            guard let sets = byExercise[exercise], let first = sets.first else { return nil }
            return StrengthModel.Group(id: first.id, title: name(exercise), summary: summary(sets),
                                       heartRate: heartRateRange(sets), isSkipped: sets.allSatisfy(\.isSkipped),
                                       rows: sets.map { rows[$0.id] })
        }

        let done = session.done.count
        var kpis: [ActivityRowModel.Metric] = []
        var title: [String] = []
        if done > 0 {
            title.append(plural("ui.strength.sets", done))
            kpis.append(.init(caption: s("ui.strength.kpi.sets"), value: FormattedMetric(value: "\(done)", unit: "")))
        }
        if let reps = session.totalReps {
            title.append(plural("ui.strength.reps", reps))
            kpis.append(.init(caption: s("ui.strength.kpi.reps"), value: FormattedMetric(value: "\(reps)", unit: "")))
        }
        if let work = session.workTime {
            var of = ""
            if let duration, duration > 0 {
                of = String(format: s("ui.strength.kpi.of"), clock(duration))
            }
            kpis.append(.init(caption: s("ui.strength.kpi.work"), value: FormattedMetric(value: clock(work), unit: of)))
        }
        if title.isEmpty {
            title.append(s("ui.strength.skipped"))
        }
        return StrengthModel(title: title.joined(separator: " · "), groups: groups, sets: rows,
                             timeline: timeline(session.messages), kpis: kpis)
    }

    /// "Set 2" within the exercise, by set id.
    private func setTitles(_ session: StrengthSession) -> [Int: String] {
        var counts: [StrengthExercise: Int] = [:]
        var rv: [Int: String] = [:]
        for set in session.sets {
            counts[set.exercise, default: 0] += 1
            rv[set.id] = String(format: s("ui.strength.set"), counts[set.exercise] ?? 1)
        }
        return rv
    }

    func row(for set: StrengthSet, title: String) -> StrengthModel.SetRow {
        StrengthModel.SetRow(
            id: set.id, exercise: name(set.exercise), title: title, effort: effort(set),
            weight: weight(set),
            duration: set.reps != nil || set.isSkipped ? set.duration.map(time) : nil,
            averageHeartRate: set.averageHeartRate.map(bpm), maxHeartRate: set.maxHeartRate.map(bpm),
            rest: set.restAfter.map(time), isSkipped: set.isSkipped)
    }

    /// What was done in a set, alone: reps, else the time it was held.
    private func effort(_ set: StrengthSet) -> String {
        if set.isSkipped { return s("ui.strength.skipped") }
        if let reps = set.reps { return plural("ui.strength.reps", reps) }
        return set.duration.map(time) ?? "—"
    }

    /// "12 · 12 · 10 × 16 kg", or each set with its own weight when they differ. Skipped sets come
    /// last, once.
    private func summary(_ sets: [StrengthSet]) -> String {
        let done = sets.filter { !$0.isSkipped }
        let skipped = sets.count - done.count
        let short = { (set: StrengthSet) -> String in set.reps.map(String.init) ?? set.duration.map(time) ?? "—" }
        let weights = done.map(weight)
        var parts: [String]
        if let first = weights.first, let common = first, weights.allSatisfy({ $0 == common }) {
            parts = [done.map(short).joined(separator: " · ") + " × " + common]
        } else {
            parts = zip(done, weights).map { set, weight in
                weight.map { "\(short(set)) × \($0)" } ?? short(set)
            }
        }
        if skipped > 0 {
            parts.append(s("ui.strength.skipped") + (skipped > 1 ? " (\(skipped))" : ""))
        }
        return parts.joined(separator: " · ")
    }

    private func heartRateRange(_ sets: [StrengthSet]) -> String? {
        let values = sets.filter { !$0.isSkipped }.compactMap(\.maxHeartRate).map { Int($0.rounded()) }
        guard let low = values.min(), let high = values.max() else { return nil }
        return low == high ? "\(low)" : "\(low)–\(high)"
    }

    private func timeline(_ messages: [StrengthSetMessage]) -> [StrengthModel.Segment] {
        // By start time, so a pause leaves a hole; one after the other when a start is missing.
        var starts: [Double] = []
        if let first = messages.first?.start, messages.allSatisfy({ $0.start != nil }) {
            starts = messages.map { $0.start!.timeIntervalSince(first) }
        } else {
            var at = 0.0
            for message in messages {
                starts.append(at)
                at += max(0, message.duration ?? 0)
            }
        }
        let total = zip(starts, messages).map { $0 + max(0, $1.duration ?? 0) }.max() ?? 0
        guard total > 0 else { return [] }
        return zip(starts, messages).enumerated().compactMap { i, item in
            let (start, message) = item
            guard let duration = message.duration, duration > 0 else { return nil }
            let kind: StrengthModel.Segment.Kind
            if message.isRest {
                kind = .rest
            } else {
                kind = StrengthSet(id: 0, message: message, exercise: .unknown).isSkipped ? .skipped : .work
            }
            return .init(id: i, start: start / total, length: duration / total, kind: kind)
        }
    }

    // MARK: Set screen

    func detail(for session: StrengthSession, index: Int) -> StrengthSetDetailModel? {
        guard session.sets.indices.contains(index) else { return nil }
        let set = session.sets[index]
        let row = row(for: set, title: setTitles(session)[index] ?? "")
        var values: [ActivityDetailModel.MetricRow] = []
        func add(_ rows: inout [ActivityDetailModel.MetricRow], _ key: String, _ text: String?) {
            guard let text else { return }
            rows.append(.init(label: s(key), value: FormattedMetric(value: text, unit: "")))
        }
        add(&values, "ui.strength.kpi.reps", set.isSkipped ? row.effort : set.reps.map(String.init))
        add(&values, "ui.strength.weight", row.weight)
        add(&values, "ui.metric.duration", set.duration.map(time))
        add(&values, "ui.strength.hr.average", row.averageHeartRate.map { "\($0) bpm" })
        add(&values, "ui.strength.hr.max", row.maxHeartRate.map { "\($0) bpm" })
        add(&values, "ui.strength.rest", row.rest)

        // As the file has it, no rule applied: this is where a wrong rule can be seen.
        let raw = set.message
        var recorded: [ActivityDetailModel.MetricRow] = []
        add(&recorded, "ui.strength.raw.type", raw.setType)
        add(&recorded, "ui.strength.raw.category", raw.category?.replacingOccurrences(of: "|", with: ", "))
        add(&recorded, "ui.strength.raw.number", raw.categorySubtype?.replacingOccurrences(of: "|", with: ", "))
        if case .candidates(let names) = set.exercise {
            add(&recorded, "ui.strength.raw.candidates", names.joined(separator: ", "))
        }
        add(&recorded, "ui.strength.raw.reps", raw.repetitions.map { decimal($0) } ?? s("ui.strength.raw.missing"))
        add(&recorded, "ui.strength.raw.weight", raw.weight.map { "\(decimal($0, digits: 3)) kg" } ?? s("ui.strength.raw.missing"))
        add(&recorded, "ui.strength.raw.unit", raw.weightUnit)
        add(&recorded, "ui.strength.raw.duration", raw.duration.map { "\(decimal($0, digits: 3)) s" })
        add(&recorded, "ui.strength.raw.start", raw.start.map(clockTime))
        add(&recorded, "ui.strength.raw.workout", raw.workoutStep.map { String(format: s("ui.strength.raw.step"), $0 + 1) }
            ?? s("ui.strength.raw.free"))

        return StrengthSetDetailModel(
            index: index, count: session.sets.count, title: row.exercise,
            subtitle: [row.title, String(format: s("ui.strength.position"), index + 1, session.sets.count)].joined(separator: " · "),
            values: values, recorded: recorded)
    }

    // MARK: Text

    func name(_ exercise: StrengthExercise) -> String {
        switch exercise {
        case .unknown:
            return s("ui.strength.unknown")
        case let .named(category, number):
            return ExerciseNames.shared.name(category: category, number: number)
        case .candidates(let names):
            guard names.count > 1, let last = names.last else {
                return (names.first ?? s("ui.strength.unknown")) + "?"
            }
            // "Deadlift, lunge or squat"
            let others = names.dropLast().enumerated().map { $0 == 0 ? $1 : $1.lowercased() }
            return String(format: s("ui.strength.or"), others.joined(separator: ", "), last.lowercased())
        }
    }

    private func plural(_ key: String, _ count: Int) -> String {
        String(format: s(key + (count == 1 ? ".one" : ".other")), count)
    }

    private func bpm(_ value: Double) -> String { "\(Int(value.rounded()))" }

    /// "45 s", then "1:15".
    private func time(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return total < 60 ? "\(total) s" : clock(seconds)
    }

    /// "0:45", "12:10", "1:02:10"
    private func clock(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let (h, m, sec) = (total / 3_600, total / 60 % 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    private func clockTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.dateStyle = .none
        f.timeStyle = .medium
        return f.string(from: date)
    }

    private func decimal(_ value: Double, digits: Int = 1) -> String {
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.maximumFractionDigits = digits
        return f.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// In the unit the user works in, which the file gives: plates are in kg or in lb whatever the
    /// app's units. Else the app's.
    private func weight(_ set: StrengthSet) -> String? {
        guard let kg = set.weight else { return nil }
        let pounds: Bool
        switch set.message.weightUnit {
        case "pound": pounds = true
        case "kilogram": pounds = false
        default: pounds = system == .imperial
        }
        // The file rounds to 1/16 kg: one decimal gives 35 lb back
        return pounds ? "\(decimal(kg / 0.45359237)) lb" : "\(decimal(kg, digits: 2)) kg"
    }
}
