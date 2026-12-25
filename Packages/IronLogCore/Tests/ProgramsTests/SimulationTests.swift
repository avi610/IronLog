import Domain
import Foundation
import Programs
import Testing
import TestSupport

/// Expected weights here are worked out by hand from docs/specs/programs.md.
@Suite("Built-in programs, week by week")
struct SimulationTests {
    private typealias ID = BuiltInExerciseID

    /// The planned weights of each exercise, one row per exercise.
    private func weights(_ plan: PlannedSession, in unit: WeightUnit = .kg) -> [[Double]] {
        plan.exercises.map { $0.sets.map { set in
            ((set.weight?.value(in: unit) ?? -1) * 100).rounded() / 100
        } }
    }

    private func topWeights(_ plan: PlannedSession, in unit: WeightUnit = .kg) -> [Double] {
        weights(plan, in: unit).map { $0[0] }
    }

    @Test("Definitions are well formed")
    func definitions() {
        #expect(BuiltInPrograms.all.map(\.name) == ["5×5 Linear", "5/3/1", "Upper/Lower"])
        #expect(Set(BuiltInPrograms.all.map(\.id)).count == 3)
        #expect(BuiltInPrograms.all.map(\.days.count) == [2, 4, 4])
        let days = BuiltInPrograms.all.flatMap(\.days)
        #expect(Set(days.map(\.id)).count == 10)
        // Reusing a slot ID means the same slot on another day.
        for (_, slots) in Dictionary(grouping: days.flatMap(\.slots), by: \.id) {
            #expect(Set(slots).count == 1)
        }
        // These are in saved data.
        #expect(BuiltInPrograms.fiveByFive.id.uuidString == "1A0E5E7D-0001-4000-8000-000000000100")
        #expect(BuiltInPrograms.upperLower.days[3].slots[2].id.uuidString == "1A0E5E7D-0003-4000-8000-00000000030F")
    }

    @Test("5×5 for three weeks in kg, missing one bench session")
    func fiveByFive() {
        var run = BuiltInPrograms.makeRun(
            definition: BuiltInPrograms.fiveByFive,
            startingWeights: [
                ID.backSquat: Weight(60, .kg), ID.benchPress: Weight(50, .kg), ID.barbellRow: Weight(40, .kg),
                ID.overheadPress: Weight(30, .kg), ID.deadlift: Weight(80, .kg),
            ],
            startedAt: Fixtures.now)
        // A is squat, bench, row. B is squat, press, deadlift. Bench is missed in the third session.
        let expected: [(String, [Double])] = [
            ("Workout A", [60, 50, 40]), ("Workout B", [62.5, 30, 80]),
            ("Workout A", [65, 52.5, 42.5]), ("Workout B", [67.5, 32.5, 85]),
            ("Workout A", [70, 52.5, 45]), ("Workout B", [72.5, 35, 90]),
            ("Workout A", [75, 55, 47.5]),
        ]
        for (index, (name, weights)) in expected.enumerated() {
            let plan = ProgressionEngine.plan(run, settings: kg)
            #expect(plan.name == name)
            #expect(topWeights(plan) == weights)
            #expect(plan.exercises.map(\.sets.count) == (name == "Workout A" ? [5, 5, 5] : [5, 5, 1]))
            run = ProgressionEngine.advance(run, with: perform(plan) { exercise in
                if index == 2, exercise.exerciseID == ID.benchPress { setReps([5, 5, 5, 4, 3], &exercise) }
            }).run
        }
        #expect((run.cycle, run.week, run.dayIndex) == (3, 0, 1))
    }

    @Test("5×5 in lb: steps of 2.5 kg are 5.51 lb, rounded to 5 lb")
    func fiveByFivePounds() {
        let lb = AppSettings.defaults(for: .lb)
        var run = BuiltInPrograms.makeRun(
            definition: BuiltInPrograms.fiveByFive,
            startingWeights: [ID.backSquat: Weight(135, .lb), ID.deadlift: Weight(185, .lb)], startedAt: Fixtures.now)
        // Stored squat: 135, 140.51, 146.02, 151.53, 157.05, 162.56, 168.07.
        // Stored deadlift, every other session: 185, 196.02, 207.05.
        var squats: [Double] = []
        var deadlifts: [Double] = []
        for _ in 0..<7 {
            let plan = ProgressionEngine.plan(run, settings: lb)
            for (exercise, weight) in zip(plan.exercises, topWeights(plan, in: .lb)) {
                if exercise.exerciseID == ID.backSquat { squats.append(weight) }
                if exercise.exerciseID == ID.deadlift { deadlifts.append(weight) }
            }
            run = ProgressionEngine.advance(run, with: perform(plan)).run
        }
        #expect(squats == [135, 140, 145, 150, 155, 165, 170])
        #expect(deadlifts == [185, 195, 205])
    }

    @Test("5/3/1 for a full cycle and into the next")
    func fiveThreeOne() {
        // One-rep maxes of 60, 180, 100 and 140 give training maxes of 54, 162, 90 and 126.
        var run = BuiltInPrograms.makeRun(
            definition: BuiltInPrograms.fiveThreeOne,
            startingWeights: [
                ID.overheadPress: Weight(60, .kg), ID.deadlift: Weight(180, .kg),
                ID.benchPress: Weight(100, .kg), ID.backSquat: Weight(140, .kg), ID.latPulldown: Weight(40, .kg),
            ],
            startedAt: Fixtures.now)
        let mainLifts: [[Double]] = [
            // Week 1, 65/75/85%: press, deadlift, bench, squat.
            [35, 40, 45], [105, 122.5, 137.5], [57.5, 67.5, 77.5], [82.5, 95, 107.5],
            // Week 2, 70/80/90%.
            [37.5, 42.5, 47.5], [112.5, 130, 145], [62.5, 72.5, 80], [87.5, 100, 112.5],
            // Week 3, 75/85/95%.
            [40, 45, 52.5], [122.5, 137.5, 155], [67.5, 77.5, 85], [95, 107.5, 120],
            // Week 4, 40/50/60%.
            [22.5, 27.5, 32.5], [65, 80, 97.5], [35, 45, 55], [50, 62.5, 75],
            // Cycle 2, week 1, from training maxes of 56.5, 167, 92.5 and 131.
            [37.5, 42.5, 47.5], [107.5, 125, 142.5], [60, 70, 77.5], [85, 97.5, 112.5],
        ]
        let reps = [[5, 5, 5], [3, 3, 3], [5, 3, 1], [5, 5, 5], [5, 5, 5]]
        let names = ["Press Day", "Deadlift Day", "Bench Day", "Squat Day"]
        for (session, expected) in mainLifts.enumerated() {
            #expect((run.cycle, run.week, run.dayIndex) == (session / 16, session / 4 % 4, session % 4))
            let plan = ProgressionEngine.plan(run, settings: kg)
            #expect(plan.name == names[session % 4])
            #expect(weights(plan)[0] == expected, "session \(session)")
            #expect(plan.exercises[0].sets.map(\.reps) == reps[session / 4])
            let hasAMRAP = session / 4 != 3
            #expect(plan.exercises[0].sets.map { $0.target?.isAMRAP } == [false, false, hasAMRAP])
            // The pulldown reaches 12 reps every week, so it gains 2.5 a week.
            if session % 4 == 0 { #expect(topWeights(plan)[1] == 40 + 2.5 * Double(session / 4)) }

            let result = ProgressionEngine.advance(run, with: perform(plan) { exercise in
                if exercise.exerciseID == ID.latPulldown { setReps([12, 12, 12], &exercise) }
            })
            run = result.run
            let raised = result.changes.filter { $0.reason == .increased }.map(\.exerciseID)
            switch session {
            case 15: #expect(Set(raised) == [ID.overheadPress, ID.deadlift, ID.benchPress, ID.backSquat])
            case _ where session % 4 == 0: #expect(raised == [ID.latPulldown])
            default: #expect(raised.isEmpty)
            }
        }
    }

    @Test("Upper/Lower for five weeks")
    func upperLower() {
        var run = BuiltInPrograms.makeRun(
            definition: BuiltInPrograms.upperLower,
            startingWeights: [ID.benchPress: Weight(60, .kg), ID.backSquat: Weight(80, .kg)], startedAt: Fixtures.now)
        // Bench needs four weeks to reach 12, 12, 12. Squat gets there every second week.
        let benchReps = [[8, 8, 8], [10, 10, 9], [12, 12, 11], [12, 12, 12], [9, 8, 8]]
        let benchWeights = [60.0, 60, 60, 60, 62.5]
        let squatReps = [[10, 10, 10], [12, 12, 12], [10, 9, 8], [12, 12, 12], [8, 8, 8]]
        let squatWeights = [80.0, 80, 85, 85, 90]
        for week in 0..<5 {
            for (day, name) in ["Upper A", "Lower A", "Upper B", "Lower B"].enumerated() {
                #expect((run.cycle, run.week, run.dayIndex) == (week, 0, day))
                let plan = ProgressionEngine.plan(run, settings: kg)
                #expect(plan.name == name)
                #expect(plan.exercises.allSatisfy { $0.sets.count == 3 })
                if day == 0 { #expect(topWeights(plan)[0] == benchWeights[week]) }
                if day == 1 { #expect(topWeights(plan)[0] == squatWeights[week]) }
                run = ProgressionEngine.advance(run, with: perform(plan) { exercise in
                    if exercise.exerciseID == ID.benchPress { setReps(benchReps[week], &exercise) }
                    if exercise.exerciseID == ID.backSquat { setReps(squatReps[week], &exercise) }
                }).run
            }
        }
    }
}
