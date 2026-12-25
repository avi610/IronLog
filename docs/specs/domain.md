# Domain spec and contracts

### Types

```swift
enum LoadKind: String, Codable, Sendable { case external, bodyweight, assisted }
enum SetMetric: String, Codable, Sendable { case reps, duration }
enum SetKind: String, Codable, Sendable { case warmup, working, drop, failure }
enum WeightUnit: String, Codable, Sendable { case kg, lb }

struct Weight { var kilograms: Double }          // display conversion only at the edges

struct Exercise { id: UUID; name; primaryMuscle: Muscle; secondaryMuscles: [Muscle];
                  equipment: Equipment; loadKind; metric; isCustom; isArchived; notes }

struct RepRange { min: Int; max: Int }

struct SetTarget { reps: RepRange?; weight: Weight?; duration: TimeInterval?;
                   rpe: Double?; isAMRAP: Bool }
struct SetTemplate { id; kind; target: SetTarget }
struct RoutineExercise { id; exerciseID; supersetGroup: Int?; restSeconds: Int; sets: [SetTemplate] }
struct Routine { id; name; notes; exercises: [RoutineExercise]; sortIndex; updatedAt }

struct SetEntry { id; kind; target: SetTarget?; weight: Weight?; reps: Int?;
                  duration: TimeInterval?; rpe: Double?; completedAt: Date? }
struct WorkoutExercise { id; exerciseID; programSlotID: UUID?; supersetGroup: Int?;
                         restSeconds: Int; notes; sets: [SetEntry] }
struct Workout { id; name; startedAt; endedAt: Date?; routineID: UUID?;
                 programRunID: UUID?; notes; exercises: [WorkoutExercise] }

struct RestTimer { setID: UUID; startedAt: Date; endsAt: Date }
struct ActiveWorkoutState { workout: Workout; rest: RestTimer? }
```

All are `Codable, Sendable, Equatable`; entities are `Identifiable`. Array order is display order.

The code in `Packages/IronLogCore/Sources/Domain` is the source of truth for exact signatures. Assisted weight is stored as a positive amount of help. IDs for lifts used by built-in programs are fixed in `BuiltInExerciseID`.

### Calculation rules

- **Eligible sets:** checked and not warm-up. All statistics use only these.
- **e1RM:** 1 rep = weight; 2 to 12 reps = `weight × (1 + reps / 30)` (Epley); above 12 = none. External load only.
- **Volume:** weight × reps. Bodyweight exercises count added weight only; assisted and duration sets count as 0.
- **PRs:** external: heaviest weight, best e1RM, most reps at a given weight. Bodyweight: most reps at the same added weight. Assisted: least assistance, then most reps. Duration: longest time.
- PRs compare with workouts that *started earlier*, use a 0.01 kg tolerance, and are derived rather than stored, so editing history stays correct. The first-ever session sets a baseline and shows no PR badges.
- **Rounding:** suggested weights round to the nearest configured increment in the display unit.
- **Deleting an exercise:** archive it if it has been used; otherwise delete it. Built-ins can only be archived.

### Repository contracts

```swift
protocol ExerciseRepository: Sendable {
  func observeAll() -> AsyncStream<[Exercise]>
  func save(_ e: Exercise) async throws
  func removeOrArchive(id: UUID) async throws
}
protocol RoutineRepository: Sendable {
  func observeAll() -> AsyncStream<[Routine]>
  func save(_ r: Routine) async throws
  func delete(id: UUID) async throws
  func reorder(ids: [UUID]) async throws
}
protocol WorkoutRepository: Sendable {
  func observeCompleted() -> AsyncStream<[WorkoutSummary]>
  func workout(id: UUID) async throws -> Workout?
  func history(exerciseID: UUID, limit: Int?) async throws -> [ExerciseSession]
  func save(_ w: Workout) async throws
  func delete(id: UUID) async throws
  func loadActive() async throws -> ActiveWorkoutState?
  func saveActive(_ s: ActiveWorkoutState?) async throws
  /// One transaction: store workout, store advanced run, clear active state.
  func finish(_ w: Workout, updatedRun: ProgramRun?) async throws
}
protocol ProgramRepository: Sendable {
  func observeRuns() -> AsyncStream<[ProgramRun]>
  func save(_ r: ProgramRun) async throws
}
protocol SettingsStore: Sendable {
  func observe() -> AsyncStream<AppSettings>
  func update(_ s: AppSettings) async throws
}
protocol BackupStore: Sendable {                 // implemented by Persistence
  func exportSnapshot() async throws -> BackupSnapshot
  func replaceAll(with s: BackupSnapshot) async throws   // transactional
}
// Side effects the session triggers
protocol RestAlerting: Sendable { func schedule(_ r: RestTimer) async; func cancel() async }
protocol ActivityPresenting: Sendable { func update(_ s: ActiveWorkoutState?) async }
protocol WidgetPublishing: Sendable { func publish(_ s: WidgetSnapshot) async }
```

Streams emit the current value on subscription, then after each change.

### Active session API

`@MainActor @Observable final class ActiveWorkoutStore` is the only writer of active-workout state. The UI and Live Activity buttons both call it.

`start(_:)`, `restore()`, `updateSet`, `toggleSet(id:)`, `addSet`, `removeSet`, `addExercises`, `replaceExercise`, `moveExercise`, `setSuperset`, `adjustRest(by:)`, `skipRest()`, `finish() -> WorkoutSummaryResult`, `discard()`.

