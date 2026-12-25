import Domain
import Foundation
import Testing
import TestSupport

@testable import Backup

@Suite struct CSVExporterTests {
    private func snapshot(_ workouts: [Workout]) -> BackupSnapshot {
        var snapshot = Sample.full()
        snapshot.workouts = workouts
        return snapshot
    }

    private func rows(_ csv: String) -> [String] { csv.components(separatedBy: "\r\n") }

    @Test("Header and row contents")
    func contents() {
        let start = Fixtures.now
        let workout = Workout(
            name: "Push, heavy", startedAt: start, endedAt: start.addingTimeInterval(3_600), notes: "Good",
            exercises: [
                WorkoutExercise(exerciseID: Fixtures.bench.id, notes: "Said \"easy\"", sets: [
                    SetEntry(kind: .warmup, weight: Weight(45, .lb), reps: 8),
                    SetEntry(weight: Weight(225, .lb), reps: 5, rpe: 8.5, completedAt: start.addingTimeInterval(60)),
                ]),
                WorkoutExercise(exerciseID: Fixtures.plank.id, sets: [SetEntry(duration: 90, completedAt: start.addingTimeInterval(120))]),
            ])
        #expect(rows(CSVExporter.export(snapshot([workout]), unit: .lb, timeZone: .gmt)) == [
            "Workout Start,Workout,Exercise,Load Type,Set,Set Type,Weight (lb),Reps,Duration (s),RPE,Completed At,Exercise Notes,Workout Notes",
            #"2026-01-15 18:00:00,"Push, heavy",Bench Press,external,2,working,225,5,,8.5,2026-01-15 18:01:00,"Said ""easy""",Good"#,
            #"2026-01-15 18:00:00,"Push, heavy",Plank,bodyweight,1,working,,,90,,2026-01-15 18:02:00,,Good"#,
            "",
        ])
    }

    @Test("Weights use the chosen unit")
    func units() {
        let workout = Fixtures.workout(daysAgo: 1, exercises: [
            WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [Fixtures.completedSet(1000, x: 1)])
        ])
        #expect(CSVExporter.export(snapshot([workout]), unit: .kg).contains("Weight (kg)"))
        #expect(CSVExporter.export(snapshot([workout]), unit: .kg).contains(",1000,1,"))
        #expect(CSVExporter.export(snapshot([workout]), unit: .lb).contains(",2204.62,1,"))
    }

    @Test("Oldest first, supersets in the order performed, unfinished workouts left out")
    func order() {
        let sets = { (offsets: [Double]) in offsets.map { Fixtures.completedSet($0, x: 1, at: Fixtures.now.addingTimeInterval($0)) } }
        let superset = Fixtures.workout("New", daysAgo: 0, exercises: [
            WorkoutExercise(exerciseID: Fixtures.bench.id, sets: sets([1, 3])),
            WorkoutExercise(exerciseID: Fixtures.row.id, sets: sets([2, 4])),
        ])
        let old = Fixtures.workout("Old", daysAgo: 9, exercises: [
            WorkoutExercise(exerciseID: Fixtures.bench.id, sets: [Fixtures.completedSet(9, x: 1)])
        ])
        var unfinished = old
        unfinished.endedAt = nil
        let csv = CSVExporter.export(snapshot([superset, unfinished, old]), unit: .kg)
        let weights = rows(csv).dropFirst().dropLast().map { $0.split(separator: ",", omittingEmptySubsequences: false)[6] }
        #expect(weights == ["9", "1", "2", "3", "4"])
    }

    @Test("Quoting follows RFC 4180", arguments: [
        ("plain", "plain"), ("", ""), ("a,b", "\"a,b\""), ("say \"hi\"", "\"say \"\"hi\"\"\""),
        ("two\nlines", "\"two\nlines\""), ("two\r\nlines", "\"two\r\nlines\""), ("a;b", "\"a;b\""), (" padded", "\" padded\""),
    ])
    func quoting(text: String, expected: String) {
        #expect(CSVExporter.field(text) == expected)
    }

    @Test("Formulas become text", arguments: [
        ("=1+1", "'=1+1"), ("+1", "'+1"), ("-1", "'-1"), ("@SUM(A1)", "'@SUM(A1)"),
        ("=HYPERLINK(\"http://x\",\"y\")", "\"'=HYPERLINK(\"\"http://x\"\",\"\"y\"\")\""),
        ("  =1", "'  =1"), ("\t=1", "\"'\t=1\""), ("\r\n=1", "\"'\r\n=1\""), ("＝1", "'＝1"), ("=\u{301}1", "'=\u{301}1"),
        ("a=1", "a=1"), ("5-5", "5-5"),
    ])
    func formulas(text: String, expected: String) {
        #expect(CSVExporter.field(text) == expected)
    }

    @Test("Formulas in names and notes are neutralised in the file")
    func formulasInExport() {
        var workout = Fixtures.workout("=cmd()", daysAgo: 1, exercises: [
            WorkoutExercise(exerciseID: Fixtures.bench.id, notes: "@note", sets: [Fixtures.completedSet(1, x: 1)])
        ])
        workout.notes = "-note"
        let row = rows(CSVExporter.export(snapshot([workout]), unit: .kg))[1]
        #expect(row.contains(",'=cmd(),"))
        #expect(row.hasSuffix(",'@note,'-note"))
    }
}
