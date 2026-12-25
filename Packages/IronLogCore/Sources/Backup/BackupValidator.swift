import Domain
import Foundation

/// Counts to show before an import.
public struct BackupSummary: Sendable, Hashable {
    public var exportedAt: Date
    public var exercises: Int
    public var customExercises: Int
    public var routines: Int
    public var workouts: Int
    /// Checked sets in finished workouts.
    public var completedSets: Int
    public var programRuns: Int
    public var hasActiveWorkout: Bool

    public init(_ snapshot: BackupSnapshot) {
        exportedAt = snapshot.exportedAt
        exercises = snapshot.exercises.count
        customExercises = snapshot.exercises.count(where: \.isCustom)
        routines = snapshot.routines.count
        workouts = snapshot.workouts.count
        completedSets = snapshot.workouts.reduce(0) { total, workout in
            total + workout.exercises.reduce(0) { $0 + $1.sets.count(where: \.isCompleted) }
        }
        programRuns = snapshot.programRuns.count
        hasActiveWorkout = snapshot.activeWorkout != nil
    }
}

public struct BackupProblem: Sendable, Hashable {
    public enum Kind: Sendable, Hashable, CaseIterable {
        case duplicateID, missingExercise, invalidNumber, endsBeforeStart, unfinishedWorkout, multipleActivePrograms
    }

    public var kind: Kind
    /// A full sentence to show the user.
    public var message: String

    public init(kind: Kind, message: String) {
        self.kind = kind
        self.message = message
    }
}

public struct BackupReport: Sendable, Hashable {
    public var summary: BackupSummary
    /// In file order. Empty means the backup is safe to import.
    public var problems: [BackupProblem]
    public var isValid: Bool { problems.isEmpty }

    public init(summary: BackupSummary, problems: [BackupProblem]) {
        self.summary = summary
        self.problems = problems
    }
}

public enum BackupValidator {
    /// Finds every problem rather than stopping at the first.
    public static func validate(_ snapshot: BackupSnapshot) -> BackupReport {
        var check = Check(exerciseIDs: Set(snapshot.exercises.map(\.id)))
        check.settings(snapshot.settings)

        check.unique(snapshot.exercises, "exercise") { "“\($0.name)”" }
        check.unique(snapshot.routines, "routine") { "“\($0.name)”" }
        snapshot.routines.forEach { check.routine($0) }

        let active = snapshot.activeWorkout
        let workouts = snapshot.workouts + (active.map { [$0.workout] } ?? [])
        check.unique(workouts, "workout") { "“\($0.name)”" }
        // History looks these up by ID across all workouts, so they must differ everywhere.
        check.unique(workouts.flatMap(\.exercises), "workout exercise") { "\($0.id)" }
        check.unique(workouts.flatMap(\.exercises).flatMap(\.sets), "set") { "\($0.id)" }
        for workout in snapshot.workouts {
            check.workout(workout)
            if workout.endedAt == nil {
                check.add(.unfinishedWorkout, "\(check.name(workout)) is in the history but has no end time.")
            }
        }
        if let active { check.active(active) }

        check.unique(snapshot.programRuns, "program run") { "“\($0.definition.name)”" }
        snapshot.programRuns.forEach { check.run($0) }
        let activeRuns = snapshot.programRuns.filter { $0.status == .active }
        if activeRuns.count > 1 {
            let names = activeRuns.map { "“\($0.definition.name)”" }.joined(separator: ", ")
            check.add(.multipleActivePrograms, "\(activeRuns.count) programs are active, but only one can be: \(names).")
        }
        return BackupReport(summary: BackupSummary(snapshot), problems: check.problems)
    }
}

private struct Check {
    let exerciseIDs: Set<UUID>
    var problems: [BackupProblem] = []

    init(exerciseIDs: Set<UUID>) { self.exerciseIDs = exerciseIDs }

    mutating func add(_ kind: BackupProblem.Kind, _ message: String) {
        problems.append(BackupProblem(kind: kind, message: message))
    }

    /// Reports each repeated ID once.
    mutating func unique<Item: Identifiable>(
        _ items: [Item], _ noun: String, in place: String = "", describe: (Item) -> String
    ) {
        for (_, group) in Dictionary(grouping: items.enumerated(), by: \.element.id)
            .filter({ $0.value.count > 1 })
            .sorted(by: { $0.value[0].offset < $1.value[0].offset })
        {
            let names = group.map { describe($0.element) }
            let list = Set(names).count == 1 ? names[0] : names.joined(separator: ", ")
            add(.duplicateID, "\(group.count) \(noun) entries\(place) share the same ID: \(list).")
        }
    }

    mutating func exercise(_ id: UUID, in place: String) {
        guard !exerciseIDs.contains(id) else { return }
        add(.missingExercise, "\(place) uses an exercise that is not in the backup (\(id)).")
    }

    mutating func number(_ value: Double?, _ name: String, in place: String) {
        guard let value else { return }
        if !value.isFinite {
            add(.invalidNumber, "\(place) has a \(name) that is not a number.")
        } else if value < 0 {
            add(.invalidNumber, "\(place) has a negative \(name) (\(value.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never)))).")
        }
    }

    mutating func number(_ value: Int?, _ name: String, in place: String) {
        guard let value, value < 0 else { return }
        add(.invalidNumber, "\(place) has a negative \(name) (\(value)).")
    }

    /// Decoding skips `RepRange.init`, so a file can hold a range the app could never create.
    mutating func reps(_ range: RepRange?, in place: String) {
        guard let range else { return }
        number(range.min, "minimum reps", in: place)
        number(range.max, "maximum reps", in: place)
        if range.min > range.max {
            add(.invalidNumber, "\(place) has a rep range that runs backwards (\(range.min) to \(range.max)).")
        }
    }

    mutating func target(_ target: SetTarget?, in place: String) {
        guard let target else { return }
        reps(target.reps, in: place)
        number(target.weight?.kilograms, "target weight", in: place)
        number(target.duration, "target duration", in: place)
        number(target.rpe, "target RPE", in: place)
    }

    mutating func settings(_ settings: AppSettings) {
        let place = "Settings"
        number(settings.defaultRestSeconds, "default rest", in: place)
        number(settings.weightIncrement, "weight increment", in: place)
        number(settings.barWeight.kilograms, "bar weight", in: place)
        settings.plates.forEach { number($0.kilograms, "plate weight", in: place) }
    }

    mutating func routine(_ routine: Routine) {
        let place = "Routine “\(routine.name)”"
        unique(routine.exercises, "exercise", in: " in routine “\(routine.name)”") { "\($0.id)" }
        unique(routine.exercises.flatMap(\.sets), "set", in: " in routine “\(routine.name)”") { "\($0.id)" }
        for (index, item) in routine.exercises.enumerated() {
            let place = "\(place), exercise \(index + 1)"
            exercise(item.exerciseID, in: place)
            number(item.restSeconds, "rest time", in: place)
            for (index, set) in item.sets.enumerated() { target(set.target, in: "\(place), set \(index + 1)") }
        }
    }

    func name(_ workout: Workout) -> String {
        guard let day = BackupDate.text(for: workout.startedAt)?.prefix(10) else { return "Workout “\(workout.name)”" }
        return "Workout “\(workout.name)” (\(day))"
    }

    mutating func workout(_ workout: Workout) {
        let place = name(workout)
        if let endedAt = workout.endedAt, endedAt < workout.startedAt {
            add(.endsBeforeStart, "\(place) ends before it starts.")
        }
        for (index, item) in workout.exercises.enumerated() {
            let place = "\(place), exercise \(index + 1)"
            exercise(item.exerciseID, in: place)
            number(item.restSeconds, "rest time", in: place)
            for (index, set) in item.sets.enumerated() {
                let place = "\(place), set \(index + 1)"
                target(set.target, in: place)
                number(set.weight?.kilograms, "weight", in: place)
                number(set.reps, "number of reps", in: place)
                number(set.duration, "duration", in: place)
                number(set.rpe, "RPE", in: place)
            }
        }
    }

    mutating func active(_ state: ActiveWorkoutState) {
        workout(state.workout)
        if let rest = state.rest, rest.endsAt < rest.startedAt {
            add(.endsBeforeStart, "The rest timer of the workout in progress ends before it starts.")
        }
    }

    mutating func run(_ run: ProgramRun) {
        let program = run.definition
        let place = "Program “\(program.name)”"
        let suffix = " in program “\(program.name)”"
        number(run.cycle, "cycle", in: place)
        number(run.week, "week", in: place)
        number(run.dayIndex, "day", in: place)
        number(program.weeksPerCycle, "number of weeks", in: place)
        unique(program.days, "day", in: suffix) { "“\($0.name)”" }
        for day in program.days {
            // Days may share a slot so that a lift progresses on both, as the 5×5 squat does.
            unique(day.slots, "exercise", in: "\(suffix), \(day.name)") { "\($0.id)" }
            for (index, slot) in day.slots.enumerated() {
                let place = "\(place), \(day.name), exercise \(index + 1)"
                exercise(slot.exerciseID, in: place)
                number(slot.restSeconds, "rest time", in: place)
                rule(slot.rule, in: place)
            }
        }
        var seenSlots: Set<UUID> = []
        for state in run.slotStates where !seenSlots.insert(state.slotID).inserted {
            add(.duplicateID, "\(place) stores the weight of one exercise more than once (\(state.slotID)).")
        }
        for state in run.slotStates {
            number(state.weight.kilograms, "weight", in: place)
            number(state.consecutiveFailures, "number of failures", in: place)
        }
    }

    mutating func rule(_ rule: ProgressionRule, in place: String) {
        switch rule {
        case .linear(let sets, let reps, let incrementKg, let failuresBeforeDeload, let deloadFactor):
            number(sets, "number of sets", in: place)
            number(reps, "number of reps", in: place)
            number(incrementKg, "weight increment", in: place)
            number(failuresBeforeDeload, "number of failures before a deload", in: place)
            number(deloadFactor, "deload factor", in: place)
        case .doubleProgression(let sets, let range, let incrementKg):
            number(sets, "number of sets", in: place)
            reps(range, in: place)
            number(incrementKg, "weight increment", in: place)
        case .percentage(let weeks, let cycleIncrementKg):
            number(cycleIncrementKg, "weight increment", in: place)
            for set in weeks.joined() {
                number(set.fraction, "percentage", in: place)
                number(set.reps, "number of reps", in: place)
            }
        }
    }
}
