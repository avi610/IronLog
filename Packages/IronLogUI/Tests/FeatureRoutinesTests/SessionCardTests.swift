import Domain
import Foundation
import Programs
import TestSupport
import Testing
@testable import FeatureRoutines

struct SessionCardTests {
    private let names: [UUID: String] = [
        BuiltInExerciseID.backSquat: "Squat", BuiltInExerciseID.benchPress: "Bench", BuiltInExerciseID.barbellRow: "Row",
        BuiltInExerciseID.overheadPress: "Press", BuiltInExerciseID.deadlift: "Deadlift",
        BuiltInExerciseID.latPulldown: "Pulldown", BuiltInExerciseID.lateralRaise: "Raise",
        BuiltInExerciseID.dumbbellShoulderPress: "Shoulder press", BuiltInExerciseID.dumbbellCurl: "Curl",
    ]

    private func card(
        _ definition: ProgramDefinition, weights: [UUID: Weight], unit: WeightUnit = .kg,
        _ change: (inout ProgramRun) -> Void = { _ in }
    ) -> SessionCardContent {
        var run = BuiltInPrograms.makeRun(
            definition: definition, startingWeights: weights, unit: unit, startedAt: Fixtures.now)
        change(&run)
        return SessionCardContent(
            session: ProgressionEngine.plan(run, settings: .defaults(for: unit)), run: run,
            names: { names[$0] ?? "?" }, unit: unit)
    }

    private func lines(_ row: SessionCardContent.Row) -> [String] {
        row.groups.map { [$0.label, $0.reps, $0.weight].compactMap(\.self).joined(separator: " | ") }
    }

    @Test func fiveByFive() {
        let weights = [
            BuiltInExerciseID.backSquat: Weight(100, .kg), BuiltInExerciseID.overheadPress: Weight(42.5, .kg),
            BuiltInExerciseID.deadlift: Weight(120, .kg),
        ]
        let first = card(BuiltInPrograms.fiveByFive, weights: weights)
        #expect(first.title == "Workout A")
        #expect(first.context == "5×5 Linear · Day 1 of 2")
        #expect(first.rows.map(\.name) == ["Squat", "Bench", "Row"])

        // The squat slot is shared by both days.
        let second = card(BuiltInPrograms.fiveByFive, weights: weights) { $0.dayIndex = 1 }
        #expect(second.title == "Workout B")
        #expect(second.context == "5×5 Linear · Day 2 of 2")
        #expect(second.rows.map(\.summary) == ["5 × 5", "5 × 5", "1 × 5"])
        #expect(second.rows.map { $0.groups.first?.weight } == ["100 kg", "42.5 kg", "120 kg"])
        #expect(second.rows.last?.spokenText == "Deadlift. 1 set of 5 reps, 120 kilograms")
    }

    @Test func fiveThreeOne() {
        // A one-rep max of 100 gives a training max of 90.
        let weights = [BuiltInExerciseID.overheadPress: Weight(100, .kg), BuiltInExerciseID.latPulldown: Weight(50, .kg)]
        let first = card(BuiltInPrograms.fiveThreeOne, weights: weights)
        #expect(first.title == "Press Day")
        #expect(first.context == "5/3/1 · Cycle 1, week 1 of 4, day 1 of 4")
        #expect(first.rows[0].summary == nil)
        #expect(lines(first.rows[0]) == ["Set 1 | 5 | 57.5 kg", "Set 2 | 5 | 67.5 kg", "Set 3 | 5+ | 77.5 kg"])
        #expect(first.rows[1].summary == "3 × 8–12")
        #expect(first.rows[1].spokenText == "Pulldown. 3 sets of 8 to 12 reps, 50 kilograms")

        let third = card(BuiltInPrograms.fiveThreeOne, weights: weights) { $0.cycle = 1; $0.week = 2 }
        #expect(third.context == "5/3/1 · Cycle 2, week 3 of 4, day 1 of 4")
        #expect(lines(third.rows[0]) == ["Set 1 | 5 | 67.5 kg", "Set 2 | 3 | 77.5 kg", "Set 3 | 1+ | 85 kg"])
        #expect(third.rows[0].spokenText == """
            Press. Set 1, 5 reps, 67.5 kilograms. Set 2, 3 reps, 77.5 kilograms. Set 3, 1 or more reps, 85 kilograms
            """)
    }

    @Test func upperLowerInPounds() {
        let card = card(
            BuiltInPrograms.upperLower, weights: [BuiltInExerciseID.benchPress: Weight(135, .lb)], unit: .lb)
        #expect(card.title == "Upper A")
        #expect(card.context == "Upper/Lower · Day 1 of 4")
        #expect(card.rows.map(\.summary) == Array(repeating: "3 × 8–12", count: 4))
        // No weight was entered for the others.
        #expect(card.rows.map { $0.groups.first?.weight } == ["135 lb", nil, nil, nil])
        #expect(card.rows[1].spokenText == "Row. 3 sets of 8 to 12 reps")
    }

    @Test func equalNeighboursShareALine() {
        func set(_ reps: Int) -> SetEntry { SetEntry(target: SetTarget(reps: RepRange(reps))) }
        let run = BuiltInPrograms.makeRun(
            definition: BuiltInPrograms.fiveByFive, startingWeights: [:], unit: .kg, startedAt: Fixtures.now)
        let session = PlannedSession(programRunID: run.id, name: "Day", exercises: [
            WorkoutExercise(exerciseID: UUID(), sets: [set(5), set(5), set(3), set(5)]),
        ])
        let card = SessionCardContent(session: session, run: run, names: { _ in "Lift" }, unit: .kg)
        #expect(lines(card.rows[0]) == ["Sets 1–2 | 5", "Set 3 | 3", "Set 4 | 5"])
    }

    @Test func aPositionOutOfRangeReadsAsTheFirst() {
        let card = card(BuiltInPrograms.fiveThreeOne, weights: [:]) { $0.week = 9; $0.dayIndex = 9 }
        #expect(card.title == "Press Day")
        #expect(card.context == "5/3/1 · Cycle 1, week 1 of 4, day 1 of 4")
    }
}
