import Domain
import Foundation

public enum BuiltInPrograms {
    public static let all = [fiveByFive, fiveThreeOne, upperLower]

    /// Share of the entered one-rep max used as the first training max.
    public static let trainingMaxFraction = 0.9

    /// Starts a run at the first day.
    ///
    /// - Parameter startingWeights: keyed by **exercise ID**: a one-rep max for percentage slots, the
    ///   first working weight for the rest. An exercise left out starts at zero, which suits pull-ups
    ///   and similar; for other lifts, ask the user first.
    /// - Parameter unit: the unit the user lifts in. For pounds, the run's copy of the program gets the
    ///   usual pound steps (5 lb for each 2.5 kg), so weights go up evenly.
    public static func makeRun(
        definition: ProgramDefinition, startingWeights: [UUID: Weight], unit: WeightUnit, startedAt: Date
    ) -> ProgramRun {
        var definition = definition
        if unit == .lb {
            for day in definition.days.indices {
                for slot in definition.days[day].slots.indices {
                    definition.days[day].slots[slot].rule = definition.days[day].slots[slot].rule.withPoundSteps
                }
            }
        }
        var seen: Set<UUID> = []
        let slots = definition.days.flatMap(\.slots).filter { seen.insert($0.id).inserted }
        return ProgramRun(
            definition: definition, startedAt: startedAt,
            slotStates: slots.map { slot in
                var weight = startingWeights[slot.exerciseID] ?? Weight(kilograms: 0)
                if case .percentage = slot.rule { weight.kilograms *= trainingMaxFraction }
                return SlotState(slotID: slot.id, weight: weight)
            })
    }
}

extension ProgressionRule {
    /// Gyms treat 2.5 kg and 5 lb as the same step, so each kilogram of increment becomes two pounds.
    fileprivate var withPoundSteps: ProgressionRule {
        func pounds(_ kilograms: Double) -> Double { Weight(kilograms * 2, .lb).kilograms }
        return switch self {
        case let .linear(sets, reps, increment, failures, factor):
            .linear(
                sets: sets, reps: reps, incrementKg: pounds(increment), failuresBeforeDeload: failures,
                deloadFactor: factor)
        case let .doubleProgression(sets, reps, increment):
            .doubleProgression(sets: sets, reps: reps, incrementKg: pounds(increment))
        case let .percentage(weeks, increment):
            .percentage(weeks: weeks, cycleIncrementKg: pounds(increment))
        }
    }
}

// MARK: - Definitions

// IDs are written to saved data, so never change or reuse one.

extension BuiltInPrograms {
    /// Both days share one squat slot, so the squat goes up every session.
    public static let fiveByFive: ProgramDefinition = {
        let ids = IDs(program: 1)
        func lift(_ number: UInt8, _ exerciseID: UUID, sets: Int = 5, increment: Double = 2.5) -> ProgramSlot {
            ProgramSlot(
                id: ids.slot(number), exerciseID: exerciseID,
                rule: .linear(
                    sets: sets, reps: 5, incrementKg: increment, failuresBeforeDeload: 3, deloadFactor: 0.9))
        }
        let squat = lift(1, BuiltInExerciseID.backSquat)
        return ProgramDefinition(
            id: ids.program, name: "5×5 Linear",
            summary: "Two alternating full-body days. Add weight every time you complete all your sets.",
            weeksPerCycle: 1,
            days: [
                ProgramDay(id: ids.day(1), name: "Workout A", slots: [
                    squat,
                    lift(2, BuiltInExerciseID.benchPress),
                    lift(3, BuiltInExerciseID.barbellRow),
                ]),
                ProgramDay(id: ids.day(2), name: "Workout B", slots: [
                    squat,
                    lift(4, BuiltInExerciseID.overheadPress),
                    lift(5, BuiltInExerciseID.deadlift, sets: 1, increment: 5),
                ]),
            ])
    }()

    public static let fiveThreeOne: ProgramDefinition = {
        let ids = IDs(program: 2)
        let weeks = [
            [PercentSet(0.65, reps: 5), PercentSet(0.75, reps: 5), PercentSet(0.85, reps: 5, isAMRAP: true)],
            [PercentSet(0.70, reps: 3), PercentSet(0.80, reps: 3), PercentSet(0.90, reps: 3, isAMRAP: true)],
            [PercentSet(0.75, reps: 5), PercentSet(0.85, reps: 3), PercentSet(0.95, reps: 1, isAMRAP: true)],
            [PercentSet(0.40, reps: 5), PercentSet(0.50, reps: 5), PercentSet(0.60, reps: 5)],
        ]
        func main(_ number: UInt8, _ exerciseID: UUID, increment: Double) -> ProgramSlot {
            ProgramSlot(
                id: ids.slot(number), exerciseID: exerciseID,
                rule: .percentage(weeks: weeks, cycleIncrementKg: increment))
        }
        return ProgramDefinition(
            id: ids.program, name: "5/3/1",
            summary: "Four days, each built on one main lift. Four-week cycles based on your one-rep max.",
            weeksPerCycle: 4,
            days: [
                ProgramDay(id: ids.day(1), name: "Press Day", slots: [
                    main(1, BuiltInExerciseID.overheadPress, increment: 2.5),
                    accessory(ids.slot(2), BuiltInExerciseID.latPulldown),
                    accessory(ids.slot(3), BuiltInExerciseID.lateralRaise),
                ]),
                ProgramDay(id: ids.day(2), name: "Deadlift Day", slots: [
                    main(4, BuiltInExerciseID.deadlift, increment: 5),
                    accessory(ids.slot(5), BuiltInExerciseID.legCurl),
                    accessory(ids.slot(6), BuiltInExerciseID.seatedCableRow),
                ]),
                ProgramDay(id: ids.day(3), name: "Bench Day", slots: [
                    main(7, BuiltInExerciseID.benchPress, increment: 2.5),
                    accessory(ids.slot(8), BuiltInExerciseID.inclineDumbbellPress),
                    accessory(ids.slot(9), BuiltInExerciseID.dumbbellCurl),
                    accessory(ids.slot(10), BuiltInExerciseID.tricepsPushdown),
                ]),
                ProgramDay(id: ids.day(4), name: "Squat Day", slots: [
                    main(11, BuiltInExerciseID.backSquat, increment: 5),
                    accessory(ids.slot(12), BuiltInExerciseID.legPress, increment: 5),
                    accessory(ids.slot(13), BuiltInExerciseID.legExtension),
                    accessory(ids.slot(14), BuiltInExerciseID.standingCalfRaise),
                ]),
            ])
    }()

    public static let upperLower: ProgramDefinition = {
        let ids = IDs(program: 3)
        return ProgramDefinition(
            id: ids.program, name: "Upper/Lower",
            summary: "Two upper-body and two lower-body days. Add reps up to 12, then add weight.",
            weeksPerCycle: 1,
            days: [
                ProgramDay(id: ids.day(1), name: "Upper A", slots: [
                    accessory(ids.slot(1), BuiltInExerciseID.benchPress, rest: 150),
                    accessory(ids.slot(2), BuiltInExerciseID.barbellRow, rest: 150),
                    accessory(ids.slot(3), BuiltInExerciseID.dumbbellShoulderPress),
                    accessory(ids.slot(4), BuiltInExerciseID.dumbbellCurl),
                ]),
                ProgramDay(id: ids.day(2), name: "Lower A", slots: [
                    accessory(ids.slot(5), BuiltInExerciseID.backSquat, increment: 5, rest: 150),
                    accessory(ids.slot(6), BuiltInExerciseID.legCurl),
                    accessory(ids.slot(7), BuiltInExerciseID.legExtension),
                ]),
                ProgramDay(id: ids.day(3), name: "Upper B", slots: [
                    accessory(ids.slot(8), BuiltInExerciseID.inclineDumbbellPress, rest: 150),
                    accessory(ids.slot(9), BuiltInExerciseID.latPulldown),
                    accessory(ids.slot(10), BuiltInExerciseID.seatedCableRow),
                    accessory(ids.slot(11), BuiltInExerciseID.lateralRaise),
                    accessory(ids.slot(12), BuiltInExerciseID.tricepsPushdown),
                ]),
                ProgramDay(id: ids.day(4), name: "Lower B", slots: [
                    accessory(ids.slot(13), BuiltInExerciseID.romanianDeadlift, increment: 5, rest: 150),
                    accessory(ids.slot(14), BuiltInExerciseID.legPress, increment: 5, rest: 150),
                    accessory(ids.slot(15), BuiltInExerciseID.standingCalfRaise),
                ]),
            ])
    }()

    /// Three sets of 8 to 12.
    private static func accessory(
        _ id: UUID, _ exerciseID: UUID, increment: Double = 2.5, rest: Int = 90
    ) -> ProgramSlot {
        ProgramSlot(
            id: id, exerciseID: exerciseID,
            rule: .doubleProgression(sets: 3, reps: RepRange(8, 12), incrementKg: increment), restSeconds: rest)
    }

    private struct IDs {
        let programNumber: UInt8

        init(program: UInt8) { programNumber = program }

        var program: UUID { id(kind: 1, 0) }
        func day(_ number: UInt8) -> UUID { id(kind: 2, number) }
        func slot(_ number: UInt8) -> UUID { id(kind: 3, number) }

        private func id(kind: UInt8, _ number: UInt8) -> UUID {
            UUID(uuid: (0x1A, 0x0E, 0x5E, 0x7D, 0, programNumber, 0x40, 0, 0x80, 0, 0, 0, 0, 0, kind, number))
        }
    }
}
