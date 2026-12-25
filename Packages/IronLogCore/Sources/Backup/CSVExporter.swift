import Domain
import Foundation

/// One row per checked set of every finished workout, for spreadsheets.
public enum CSVExporter {
    /// Oldest workout first; within a workout, in the order the sets were checked.
    /// Numbers always use "." so the file reads the same everywhere. Times are in `timeZone`.
    public static func export(_ snapshot: BackupSnapshot, unit: WeightUnit, timeZone: TimeZone = .current) -> String {
        let exercises = Dictionary(snapshot.exercises.map { ($0.id, $0) }) { first, _ in first }
        let dateStyle = Date.VerbatimFormatStyle(
            format: "\(year: .padded(4))-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
            timeZone: timeZone, calendar: Calendar(identifier: .gregorian))

        var lines = [
            [
                "Workout Start", "Workout", "Exercise", "Load Type", "Set", "Set Type", "Weight (\(unit.rawValue))",
                "Reps", "Duration (s)", "RPE", "Completed At", "Exercise Notes", "Workout Notes",
            ].joined(separator: ",")
        ]
        let finished = snapshot.workouts.filter { $0.endedAt != nil }.sorted { $0.startedAt < $1.startedAt }
        for workout in finished {
            let rows = workout.exercises.flatMap { performed in
                performed.sets.enumerated().compactMap { index, set in
                    set.completedAt.map { (performed: performed, number: index + 1, set: set, completedAt: $0) }
                }
            }
            for row in rows.sorted(by: { $0.completedAt < $1.completedAt }) {
                let exercise = exercises[row.performed.exerciseID]
                lines.append([
                    workout.startedAt.formatted(dateStyle),
                    field(workout.name),
                    field(exercise?.name ?? "Unknown exercise"),
                    exercise?.loadKind.rawValue ?? "",
                    String(row.number),
                    row.set.kind.rawValue,
                    number(row.set.weight?.value(in: unit)),
                    row.set.reps.map(String.init) ?? "",
                    number(row.set.duration),
                    number(row.set.rpe),
                    row.completedAt.formatted(dateStyle),
                    field(row.performed.notes),
                    field(workout.notes),
                ].joined(separator: ","))
            }
        }
        return lines.map { $0 + "\r\n" }.joined()
    }

    /// Two decimals hide unit-conversion noise such as 225.00000000000003.
    private static func number(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "" }
        return value.formatted(
            .number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }

    /// Text typed by the user. A leading apostrophe stops spreadsheets running it as a formula,
    /// then RFC 4180 quoting is applied. Works on scalars because Swift reads "\r\n" as one character,
    /// and "=" followed by a combining mark as something other than "=".
    static func field(_ text: String) -> String {
        var text = text
        let firstVisible = text.unicodeScalars.first { !$0.properties.isWhitespace }
        let startsWithControl = text.unicodeScalars.first.map { "\t\r\n".unicodeScalars.contains($0) } ?? false
        if startsWithControl || firstVisible.map(formulaStarts.contains) == true {
            text = "'" + text
        }
        // Semicolons and tabs separate columns in some regions' spreadsheets.
        let needsQuotes = text.unicodeScalars.contains { ",;\t\"\r\n".unicodeScalars.contains($0) }
            || text.first == " " || text.last == " "
        return needsQuotes ? "\"" + text.replacing("\"", with: "\"\"") + "\"" : text
    }

    /// Includes the full-width forms, which some spreadsheets treat the same way.
    private static let formulaStarts = Set("=+-@＝＋－＠".unicodeScalars)
}
