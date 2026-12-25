import Domain

/// Pure functions. The rules are in docs/specs/programs.md.
public enum ProgressionEngine {
    public static func plan(_ run: ProgramRun, settings: AppSettings) -> PlannedSession {
        fatalError("Implemented in step 2 (programs)")
    }

    /// Applying the same workout twice changes nothing.
    public static func advance(_ run: ProgramRun, with workout: Workout) -> (run: ProgramRun, changes: [ProgressionChange]) {
        fatalError("Implemented in step 2 (programs)")
    }

    public static func skip(_ run: ProgramRun) -> ProgramRun {
        fatalError("Implemented in step 2 (programs)")
    }
}
