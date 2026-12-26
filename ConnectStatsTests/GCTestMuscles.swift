//  MIT License
//
//  Created on 26/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import XCTest
import SwiftUI
@testable import ConnectStats

/// Muscles targeted by strength sets (issue #194). Invented sets; the rules run on a small table of
/// their own, so that a correction in the real one never breaks them.
@MainActor
class GCTestMuscles: XCTestCase {

    let en = Locale(identifier: "en_GB")
    let table = MuscleTable(
        revision: "test",
        exercises: ["squat": ["1": .init(main: [.quads, .glutes], helping: [.hamstrings])],
                    "deadlift": ["0": .init(main: [.hamstrings], helping: [.glutes, .lowerBack])]],
        fallbacks: ["squat": .init(main: [.quads], helping: [.glutes])],
        notices: ["A licence"])

    func set(_ category: String?, _ number: String?, _ duration: Double? = 30, reps: Double? = 10) -> StrengthSetMessage {
        StrengthSetMessage(setType: "active", duration: duration, repetitions: reps, category: category, categorySubtype: number)
    }
    func session(_ messages: StrengthSetMessage...) -> StrengthSession { StrengthSession(messages: messages) }
    func model(_ sessions: StrengthSession..., table: MuscleTable? = nil, locale: Locale? = nil) -> MuscleModel? {
        StrengthBuilder(system: .metric, locale: locale ?? en).muscles(for: sessions, table: table ?? self.table)
    }

    // MARK: - Tally

    func testMainAndHelpingAreKeptApart() throws {
        let tally = MuscleTally(sessions: [session(set("squat", "1", 40), set("squat", "1", 20)), session(set("deadlift", "0", 50))],
                                table: table)
        XCTAssertEqual(tally.counted, .init(sets: 3, time: 110), "a set counts once here, whatever its muscles")
        XCTAssertEqual(tally.work[.quads]?.main, .init(sets: 2, time: 60))
        XCTAssertEqual(tally.work[.quads]?.helping, .init(sets: 0, time: nil))
        XCTAssertEqual(tally.work[.glutes]?.main, .init(sets: 2, time: 60), "a second main muscle counts in full")
        XCTAssertEqual(tally.work[.glutes]?.helping, .init(sets: 1, time: 50))
        XCTAssertEqual(tally.work[.hamstrings]?.main, .init(sets: 1, time: 50))
        XCTAssertEqual(tally.work[.hamstrings]?.helping, .init(sets: 2, time: 60))
        let exercises = try XCTUnwrap(tally.work[.glutes]?.exercises)
        XCTAssertEqual(exercises.map(\.isMain), [true, false])
        XCTAssertEqual(exercises.map(\.amount.sets), [2, 1])
        XCTAssertNil(tally.work[.chest])
    }

    func testSkippedUncertainAndUnmappedSetsAreNotDrawn() {
        let tally = MuscleTally(sessions: [session(
            set("squat", "1", 3, reps: 0),            // skipped
            set("squat", "1", 45, reps: 0),           // a hold
            set("squat", "1", 30, reps: nil),         // no reps recorded is still a set
            set("squat|deadlift", "1|0"),             // candidates
            set("unknown", nil),
            set(nil, nil),
            set("pose", "3"), set("pose", "3"))], table: table)
        XCTAssertEqual(tally.counted.sets, 2)
        XCTAssertEqual(tally.unnamed, 3)
        XCTAssertEqual(tally.unmapped.map(\.amount.sets), [2])
        XCTAssertEqual(tally.work[.quads]?.main.sets, 2)
        XCTAssertNil(tally.work[.hamstrings]?.main.time, "only helped, by the squats")
    }

    func testFallbackByCategory() {
        XCTAssertEqual(table.targets(category: "squat", number: 1)?.main, [.quads, .glutes])
        XCTAssertEqual(table.targets(category: "squat", number: nil)?.main, [.quads], "only the category is known")
        XCTAssertEqual(table.targets(category: "squat", number: 9_999)?.main, [.quads], "newer than the table")
        XCTAssertNil(table.targets(category: "deadlift", number: 9_999), "no fallback for this one")
        XCTAssertNil(table.targets(category: "new_category", number: 0))
    }

    // MARK: - Model

    func testRowsShadesAndText() throws {
        // quads 4 main; glutes 4 main + 1 helping; hamstrings 1 main + 4 helping; lower back 1 helping
        let found = try XCTUnwrap(model(session(set("squat", "1"), set("squat", "1"), set("squat", "1"), set("squat", "1"),
                                                set("deadlift", "0", 90))))
        XCTAssertEqual(found.metrics, [.sets, .time], "opens on sets")
        let rows = try XCTUnwrap(found.rows[.sets])
        XCTAssertEqual(rows.map(\.muscle), [.glutes, .quads, .hamstrings, .lowerBack])
        XCTAssertEqual(rows.map(\.value), ["4 + 1", "4", "1 + 4", "0 + 1"], "never added up")
        // Scores 4.5, 4, 3, 0.5 of 4.5
        XCTAssertEqual(rows.map(\.step), [4, 4, 3, 1])
        XCTAssertEqual(rows[0].mainFraction, 0.8, accuracy: 1e-9)
        XCTAssertEqual(rows[0].helpingFraction, 0.2, accuracy: 1e-9)
        XCTAssertEqual(rows[0].accessibilityValue, "4 sets as main muscle, 1 set helping")
        XCTAssertEqual(rows[2].exercises.map(\.isMain), [true, false], "where it is the main muscle first")
        XCTAssertEqual(rows[2].exercises.map(\.value), ["1 set", "4 sets"])

        // 120 s of squats, 90 s of deadlifts: hamstrings 90 + 60 lead
        let time = try XCTUnwrap(found.rows[.time])
        XCTAssertEqual(time.map(\.muscle), [.glutes, .hamstrings, .quads, .lowerBack])
        XCTAssertEqual(time.map(\.value), ["2:00 + 1:30", "1:30 + 2:00", "2:00", "0 + 1:30"])

        XCTAssertTrue(try XCTUnwrap(found.notTargeted).hasPrefix("Not targeted: shoulders, "))
        XCTAssertFalse(try XCTUnwrap(found.notTargeted).contains("glutes"))
        XCTAssertEqual(found.notes, [])
    }

    func testHalfOfTheHighestIsTheSecondShade() throws {
        // Three sets helping only: exactly half of the three as main muscle
        let rows = try XCTUnwrap(model(session(set("squat", "1"), set("squat", "1"), set("squat", "1")))?.rows[.sets])
        XCTAssertEqual(rows.map(\.muscle), [.glutes, .quads, .hamstrings], "equal ones in the order of the body")
        XCTAssertEqual(rows.map(\.step), [4, 4, 2])
    }

    func testMissingTime() throws {
        let none = try XCTUnwrap(model(session(set("squat", "1", nil))))
        XCTAssertEqual(none.metrics, [.sets], "no choice of time when no set has one")
        let some = try XCTUnwrap(model(session(set("squat", "1", nil), set("deadlift", "0", 60))))
        let quads = try XCTUnwrap(some.rows[.time]?.first { $0.muscle == .quads })
        XCTAssertEqual(quads.value, "—", "missing isn't zero")
        XCTAssertEqual(quads.step, 1, "and it was targeted")
        XCTAssertEqual(some.notes, ["1 set has no duration, so it is missing from Time."])
        XCTAssertEqual(none.notes, [], "nothing to say without a Time")
    }

    func testNotes() throws {
        let some = try XCTUnwrap(model(session(set("squat", "1"), set("unknown", nil), set("pose", nil), set("pose", nil))))
        XCTAssertEqual(some.notes.count, 2)
        XCTAssertTrue(some.notes[0].hasPrefix("1 set has no"))
        XCTAssertTrue(some.notes[1].hasPrefix("2 sets are of"))
        XCTAssertTrue(some.notes[1].hasSuffix("Pose"), some.notes[1])

        let nothingDrawn = try XCTUnwrap(model(session(set("unknown", nil))))
        XCTAssertEqual(nothingDrawn.rows[.sets], [])
        XCTAssertNil(nothingDrawn.notTargeted, "nothing says that they weren't")

        XCTAssertNil(model(session(set("squat", "1", 3, reps: 0))), "only skipped sets")
        XCTAssertNil(model(), "no session")
        XCTAssertNil(model(session(set("squat", "1")), table: .empty), "no table, no card")
    }

    // MARK: - Table of the build, the real one or the sample

    func testBundledTable() throws {
        let table = MuscleTable.shared
        XCTAssertFalse(table.isEmpty, "exercise_muscles.json is missing or can't be read")
        for (category, exercises) in table.exercises {
            for (number, targets) in exercises {
                XCTAssertNotNil(ExerciseNames.shared.table[category]?[number], "\(category)/\(number) has no name")
                XCTAssertFalse(targets.main.isEmpty, "\(category)/\(number)")
                XCTAssertTrue(Set(targets.main).isDisjoint(with: targets.helping), "\(category)/\(number)")
            }
        }
        for category in table.fallbacks.keys {
            XCTAssertNotNil(ExerciseNames.shared.table[category], category)
        }
        for category in ["warm_up", "cardio", "total_body", "move", "pose", "run", "bike", "banded_exercises"] {
            XCTAssertNil(table.fallbacks[category], "\(category) says nothing about muscles")
        }
        for category in ["squat", "lunge", "plank", "row", "curl"] {
            XCTAssertNotNil(table.fallbacks[category], category)
        }
    }

    func testTableOfAnotherVersionOrWithAnUnknownMuscleIsRefused() {
        func read(version: Int = 1, muscle: String = "quads", position: Int = 0, helping: String = "") -> MuscleTable? {
            MuscleTable(data: Data("""
                {"version": \(version), "revision": "a", "muscles": ["\(muscle)"], "exercises": {"squat": {"1": [[\(position)], [\(helping)]]}},
                 "fallbacks": {}, "notices": []}
                """.utf8))
        }
        XCTAssertEqual(read()?.targets(category: "squat", number: 1), .init(main: [.quads], helping: []))
        XCTAssertNil(read(version: 2))
        XCTAssertNil(read(muscle: "tail"))
        XCTAssertNil(read(position: 3))
        XCTAssertNil(read(helping: "0"), "main and helping: its sets would count twice")
    }

    // MARK: - Drawing

    func testEveryMuscleHasAShapeAndAName() {
        let drawn = Set((BodyFigure.front.shapes + BodyFigure.back.shapes).compactMap(\.muscle))
        XCTAssertEqual(drawn, Set(Muscle.allCases))
        let box = CGRect(origin: .zero, size: BodyFigure.size)
        for shape in BodyFigure.front.shapes + BodyFigure.back.shapes {
            XCTAssertTrue(box.contains(shape.path.boundingRect), "\(String(describing: shape.muscle))")
        }
        for locale in [en, Locale(identifier: "fr_FR")] {
            let builder = StrengthBuilder(system: .metric, locale: locale)
            for muscle in Muscle.allCases {
                XCTAssertFalse(builder.name(muscle).hasPrefix("ui."), muscle.rawValue)
            }
        }
    }

    func testTapFindsTheMuscle() {
        func front(_ x: CGFloat, _ y: CGFloat, _ tolerance: CGFloat = 0) -> Muscle? {
            BodyFigure.front.muscle(at: CGPoint(x: x, y: y), tolerance: tolerance)
        }
        XCTAssertEqual(front(310, 280), .chest)
        XCTAssertEqual(front(275, 720), .quads)
        XCTAssertEqual(front(265, 605), .hips)
        let quads = BodyFigure.front.shapes.first { $0.muscle == .quads }?.path
        XCTAssertEqual(quads?.contains(CGPoint(x: 265, y: 605)), false, "cut out of the quads")
        let hips = BodyFigure.front.shapes.first { $0.muscle == .hips }?.path
        XCTAssertEqual(quads?.boundingRect.minY ?? 0, hips?.boundingRect.maxY ?? -1, accuracy: 1, "no sliver left above the cut")
        XCTAssertEqual(BodyFigure.back.muscle(at: CGPoint(x: 325, y: 620), tolerance: 0), .glutes)
        XCTAssertNil(front(364, 280), "between the two sides of the chest")
        XCTAssertEqual(front(364, 280, 40), .chest, "but close enough")
        XCTAssertNil(front(364, 80, 40), "the head")
        XCTAssertNil(front(20, 20, 40), "beside the body")
    }

    /// Each shade differs from the next one and from a muscle that wasn't targeted, on the card, in
    /// light and dark: a CIE76 distance of 12, about five times what the eye can just tell apart.
    func testShadesAreApart() {
        XCTAssertEqual(Theme.Opacity.muscleSteps.count, MuscleModel.steps)
        for style in [UIUserInterfaceStyle.light, .dark] {
            func rgb(_ token: Theme.ColorToken) -> [Double] {
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                Theme.uiColor(token).resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
                return [Double(r), Double(g), Double(b)]
            }
            func lab(_ rgb: [Double]) -> [Double] {
                let c = rgb.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
                let f = { (t: Double) -> Double in t > 0.008856 ? cbrt(t) : 7.787 * t + 16.0 / 116 }
                let x = f((0.4124 * c[0] + 0.3576 * c[1] + 0.1805 * c[2]) / 0.9505)
                let y = f(0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2])
                let z = f((0.0193 * c[0] + 0.1192 * c[1] + 0.9505 * c[2]) / 1.089)
                return [116 * y - 16, 500 * (x - y), 200 * (y - z)]
            }
            let card = rgb(.card), color = rgb(.sportFitness)
            let shades = Theme.Opacity.muscleSteps.map { step in zip(color, card).map { $0 * step + $1 * (1 - step) } }
            let all = [card, rgb(.bodyNeutral)] + shades
            for (a, b) in zip(all, all.dropFirst()) {
                let distance = zip(lab(a), lab(b)).map { ($0 - $1) * ($0 - $1) }.reduce(0, +).squareRoot()
                XCTAssertGreaterThan(distance, 12, "\(style == .dark ? "dark" : "light")")
            }
        }
    }
}
