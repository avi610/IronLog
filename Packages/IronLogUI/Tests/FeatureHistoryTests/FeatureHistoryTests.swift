import Domain
import Foundation
import TestSupport
import Testing

@testable import FeatureHistory

@Suite("History list")
@MainActor
struct HistoryListTests {
    @Test("A workout near midnight belongs to the month it has in the user's time zone")
    func monthsFollowTimeZone() {
        let workouts = [summary("Late", "2026-01-31T23:30:00Z"), summary("Early", "2026-01-02T10:00:00Z")]
        let utc = HistoryListModel.months(workouts, exerciseNames: [:], calendar: calendar("UTC"))
        #expect(utc.map(\.title) == ["January 2026"])
        #expect(utc[0].rows.map(\.day) == ["31", "2"])

        let tokyo = HistoryListModel.months(workouts, exerciseNames: [:], calendar: calendar("Asia/Tokyo"))
        #expect(tokyo.map(\.title) == ["February 2026", "January 2026"])
        #expect(tokyo[0].rows.map(\.day) == ["1"])
        #expect(tokyo[0].rows.map(\.weekday) == ["Sun"])
    }

    @Test("Months and workouts are newest first, and the same month of two years stays apart")
    func order() {
        let months = HistoryListModel.months(
            [
                summary("A", "2025-03-10T10:00:00Z"), summary("B", "2026-03-01T10:00:00Z"),
                summary("C", "2026-03-20T10:00:00Z"),
            ], exerciseNames: [:], calendar: calendar("Europe/London"))
        #expect(months.map { $0.rows.map(\.workout.name) } == [["C", "B"], ["A"]])
    }

    @Test("An exercise done twice is listed once, and a missing one is still mentioned")
    func rowNames() {
        let workout = summary("A", "2026-01-01T10:00:00Z", exercises: [Fixtures.bench, Fixtures.squat, Fixtures.bench])
        let months = HistoryListModel.months(
            [workout], exerciseNames: [Fixtures.bench.id: "Bench Press"], calendar: calendar("UTC"))
        #expect(months[0].rows[0].exerciseNames == "Bench Press, Unknown exercise")
    }

    @Test(
        "Search matches every word in workout or exercise names, ignoring case and accents",
        arguments: [
            ("push", ["Push Day"]), ("SQUAT", ["Légs"]), ("legs", ["Légs"]), ("  ", ["Push Day", "Légs"]),
            ("push bench", ["Push Day"]), ("push squat", []), ("curl", []),
        ])
    func search(text: String, expected: [String]) {
        let workouts = [
            summary("Push Day", "2026-01-02T10:00:00Z", exercises: [Fixtures.bench]),
            summary("Légs", "2026-01-01T10:00:00Z", exercises: [Fixtures.squat]),
        ]
        let found = HistorySearch.filter(workouts, exerciseNames: catalog.mapValues(\.name), matching: text)
        #expect(found.map(\.name) == expected)
    }

    @Test("The list follows saved changes and separates no workouts from no matches")
    func follows() async throws {
        let store = store()
        let model = HistoryListModel(
            workouts: store.workouts, exercises: store.exercises, settings: store.settings, calendar: { calendar("UTC") })
        #expect(model.months == nil)
        let task = Task { await model.follow() }
        defer { task.cancel() }
        #expect(await eventually { model.months == [] })
        #expect(!model.hasWorkouts)

        let bench = WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [Fixtures.completedSet(80, x: 5)])
        try await store.workouts.save(Fixtures.workout(daysAgo: 1, exercises: [bench]))
        #expect(await eventually { model.months?.count == 1 })

        model.searchText = "squat"
        #expect(model.months == [])
        #expect(model.hasWorkouts)
    }

    @Test("Grouping and searching 1,000 workouts is quick")
    func large() {
        let workouts = (0..<1_000).map { index in
            WorkoutSummary(
                id: UUID(), name: "Workout \(index)", startedAt: Fixtures.daysAgo(Double(index)),
                endedAt: Fixtures.daysAgo(Double(index)), exerciseIDs: Fixtures.exercises.map(\.id), completedSetCount: 1,
                volumeKilograms: 0)
        }
        let names = catalog.mapValues(\.name)
        let time = ContinuousClock().measure {
            let found = HistorySearch.filter(workouts, exerciseNames: names, matching: "bench")
            #expect(HistoryListModel.months(found, exerciseNames: names, calendar: calendar("UTC")).flatMap(\.rows).count == 1_000)
        }
        #expect(time < .seconds(1))
    }
}

@Suite("Records")
struct HistoryRecordTests {
    private func bench(_ sets: SetEntry...) -> WorkoutExercise {
        WorkoutExercise(exerciseID: Fixtures.bench.id, sets: sets)
    }

    private func records(_ workout: Workout, _ others: Workout...) -> [UUID: [PersonalRecord.Kind]] {
        let sessions = (others + [workout]).flatMap { other in
            other.exercises.map { ExerciseSession(workoutID: other.id, startedAt: other.startedAt, performed: $0) }
        }
        return WorkoutHistory.records(
            in: workout, catalog: catalog, sessions: Dictionary(grouping: sessions, by: \.performed.exerciseID))
    }

    @Test("Later and simultaneous workouts don't count as earlier ones")
    func onlyEarlier() {
        let best = Fixtures.completedSet(90, x: 5)
        let workout = Fixtures.workout(daysAgo: 5, exercises: [bench(best)])
        let earlier = Fixtures.workout(daysAgo: 9, exercises: [bench(Fixtures.completedSet(80, x: 5))])
        let later = Fixtures.workout(daysAgo: 1, exercises: [bench(Fixtures.completedSet(100, x: 5))])

        #expect(records(workout, earlier, later)[best.id] == [.heaviestWeight, .estimatedOneRepMax])
        #expect(records(workout, later).isEmpty)
        #expect(records(workout, Fixtures.workout(daysAgo: 5, exercises: [bench(Fixtures.completedSet(1, x: 1))])).isEmpty)
    }

    @Test("An exercise done twice in a workout shows each record once, on the best set")
    func repeatedExercise() {
        let first = Fixtures.completedSet(85, x: 5)
        let second = Fixtures.completedSet(90, x: 5)
        let workout = Fixtures.workout(daysAgo: 1, exercises: [bench(first), bench(second)])
        let earlier = Fixtures.workout(daysAgo: 9, exercises: [bench(Fixtures.completedSet(80, x: 5))])
        #expect(records(workout, earlier) == [second.id: [.heaviestWeight, .estimatedOneRepMax]])
    }

    @Test("The first time an exercise is done sets no records")
    func baseline() {
        #expect(records(Fixtures.workout(daysAgo: 1, exercises: [bench(Fixtures.completedSet(80, x: 5))])).isEmpty)
    }
}

@Suite("Save as routine")
struct SaveAsRoutineTests {
    private func workout() -> Workout {
        Fixtures.workout(
            daysAgo: 1,
            exercises: [
                WorkoutExercise(
                    exerciseID: Fixtures.bench.id, supersetGroup: 1, restSeconds: 90, notes: "Felt good",
                    sets: [
                        Fixtures.completedSet(40, x: 10, kind: .warmup),
                        SetEntry(
                            target: SetTarget(reps: RepRange(5), weight: Weight(100, .kg), isAMRAP: true),
                            weight: Weight(82.5, .kg), reps: 7, rpe: 9, completedAt: Fixtures.now),
                        SetEntry(weight: Weight(200, .kg), reps: 1),
                    ]),
                WorkoutExercise(
                    exerciseID: Fixtures.plank.id, supersetGroup: 1, restSeconds: 30,
                    sets: [SetEntry(duration: 75, completedAt: Fixtures.now)]),
                WorkoutExercise(exerciseID: Fixtures.squat.id, supersetGroup: 2, sets: [SetEntry(reps: 5)]),
                WorkoutExercise(
                    exerciseID: Fixtures.row.id, supersetGroup: 2, sets: [Fixtures.completedSet(60, x: 8)]),
            ])
    }

    @Test("Targets are what was performed, for checked sets only")
    func targets() {
        let routine = WorkoutHistory.routine(from: workout(), name: "Mine", sortIndex: 4, now: Fixtures.now)
        #expect(routine.name == "Mine")
        #expect(routine.sortIndex == 4)
        #expect(routine.updatedAt == Fixtures.now)
        #expect(routine.exercises.map(\.exerciseID) == [Fixtures.bench.id, Fixtures.plank.id, Fixtures.row.id])
        #expect(routine.exercises.map(\.restSeconds) == [90, 30, 120])
        #expect(routine.exercises[0].sets.map(\.kind) == [.warmup, .working])
        #expect(
            routine.exercises[0].sets.map(\.target) == [
                SetTarget(reps: RepRange(10), weight: Weight(40, .kg)),
                SetTarget(reps: RepRange(7), weight: Weight(82.5, .kg)),
            ])
        #expect(routine.exercises[1].sets.map(\.target) == [SetTarget(duration: 75)])
        // The other half of superset 2 had no checked sets, so what is left is not a superset.
        #expect(routine.exercises.map(\.supersetGroup) == [1, 1, nil])
    }

    @Test("Every ID is new, even when saved twice")
    func newIDs() {
        func ids(_ routine: Routine) -> [UUID] {
            [routine.id] + routine.exercises.map(\.id) + routine.exercises.flatMap(\.sets).map(\.id)
        }
        let source = workout()
        let old = [source.id] + source.exercises.map(\.id) + source.exercises.flatMap(\.sets).map(\.id)
        let first = ids(WorkoutHistory.routine(from: source, name: "A", sortIndex: 0, now: Fixtures.now))
        let second = ids(WorkoutHistory.routine(from: source, name: "A", sortIndex: 0, now: Fixtures.now))
        let all = old + first + second
        #expect(Set(all).count == all.count)
    }
}

@Suite("Workout detail")
@MainActor
struct WorkoutDetailTests {
    private let workout = Fixtures.workout(
        daysAgo: 1, exercises: [WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [Fixtures.completedSet(80, x: 5)])])
    private let earlier = Fixtures.workout(
        daysAgo: 8, exercises: [WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [Fixtures.completedSet(70, x: 5)])])

    private func model(
        _ store: InMemoryStore, workouts: (any WorkoutRepository)? = nil, routines: (any RoutineRepository)? = nil
    ) -> WorkoutDetailModel {
        WorkoutDetailModel(
            workoutID: workout.id, workouts: workouts ?? store.workouts, exercises: store.exercises,
            routines: routines ?? store.routines, settings: store.settings, now: { Fixtures.now })
    }

    @Test("Records follow changes to other workouts")
    func recordsStayCurrent() async throws {
        let store = store(workout, earlier)
        let model = model(store)
        let task = Task { await model.follow() }
        defer { task.cancel() }
        #expect(await eventually { !model.records.isEmpty })
        #expect(model.volumeKilograms == 400)

        try await store.workouts.delete(id: earlier.id)
        #expect(await eventually { model.records.isEmpty })
    }

    @Test("A failed load can be retried")
    func retry() async {
        let store = store(workout)
        let flaky = FlakyWorkouts(store, failing: [.load])
        let model = model(store, workouts: flaky)
        await model.load()
        #expect(model.phase == .failed("The disk is full."))
        flaky.setFailing([])
        await model.load()
        #expect(model.workout == workout)
    }

    @Test("If past sessions can't be read, the workout shows without records")
    func historyFails() async {
        let store = store(workout, earlier)
        let model = model(store, workouts: FlakyWorkouts(store, failing: [.history]))
        await model.load()
        #expect(model.workout == workout)
        #expect(model.records.isEmpty)
        #expect(model.recordsError == "The disk is full.")
    }

    @Test("A failed delete keeps the workout and says so")
    func deleteFails() async {
        let store = store(workout)
        let model = model(store, workouts: FlakyWorkouts(store, failing: [.delete]))
        await model.load()
        #expect(await model.delete() == false)
        #expect(model.problem?.message == "The disk is full.")
        #expect(store.snapshot.workouts == [workout])
        await model.load()
        #expect(model.workout == workout)
    }

    @Test("Deleting removes only this workout")
    func deletes() async {
        let store = store(workout, earlier)
        let model = model(store)
        await model.load()
        #expect(await model.delete())
        #expect(store.snapshot.workouts == [earlier])
    }

    @Test("A workout deleted elsewhere is reported as missing")
    func missing() async {
        let model = model(store())
        await model.load()
        #expect(model.phase == .missing)
    }

    @Test("A saved routine goes last, and a blank name becomes the workout's")
    func routine() async {
        let store = store(workout) { contents in
            var routine = Fixtures.pushRoutine
            routine.sortIndex = 3
            contents.routines = [routine]
        }
        let model = model(store)
        await model.load()
        await model.saveAsRoutine(named: "  ")
        #expect(store.snapshot.routines.map(\.sortIndex) == [3, 4])
        #expect(store.snapshot.routines.last?.name == "Push Day")
        #expect(model.savedRoutineName == "Push Day")
        #expect(store.snapshot.workouts == [workout])
    }

    @Test("A routine that couldn't be saved is not announced as saved")
    func routineFails() async {
        let store = store(workout)
        let model = model(store, routines: FailingRoutines())
        await model.load()
        await model.saveAsRoutine(named: "Mine")
        #expect(model.savedRoutineName == nil)
        #expect(model.problem?.message == "The disk is full.")
    }
}

@Suite("Text")
struct HistoryTextTests {
    @Test("Sets read naturally for each kind of exercise")
    func performance() {
        func text(_ set: SetEntry, _ kind: LoadKind) -> String { HistoryText.performance(set, loadKind: kind, unit: .kg) }
        #expect(text(SetEntry(weight: Weight(80, .kg), reps: 5), .external) == "80 kg × 5")
        #expect(text(SetEntry(reps: 1), .external) == "1 rep")
        #expect(text(SetEntry(weight: Weight(0, .kg), reps: 8), .bodyweight) == "8 reps")
        #expect(text(SetEntry(weight: Weight(10, .kg), reps: 8), .bodyweight) == "+10 kg × 8")
        #expect(text(SetEntry(weight: Weight(20, .kg), reps: 8), .assisted) == "8 reps, 20 kg assistance")
        #expect(text(SetEntry(duration: 90), .bodyweight) == "1:30")
        #expect(text(SetEntry(), .external) == "–")
    }

    @Test("Warm-ups don't use up set numbers")
    func labels() {
        let sets = [SetEntry(kind: .warmup), SetEntry(), SetEntry(kind: .drop), SetEntry()]
        let labels = SetLabel.labels(for: sets)
        #expect(sets.map { labels[$0.id]?.short } == ["W", "1", "D", "3"])
    }

    @Test("Supersets are lettered in the order they appear")
    func supersets() {
        let exercises = [7, nil, 7, 2].map { WorkoutExercise(exerciseID: Fixtures.bench.id, supersetGroup: $0) }
        #expect(supersetNames(in: exercises) == [7: "Superset A", 2: "Superset B"])
    }
}
