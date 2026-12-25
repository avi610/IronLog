import Domain
import Foundation
import Testing
import TestSupport

@Test("Progression rules keep their saved JSON shape")
func progressionRuleFormat() throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let rule = ProgressionRule.doubleProgression(sets: 3, reps: RepRange(8, 12), incrementKg: 2.5)
    let json = String(decoding: try encoder.encode(rule), as: UTF8.self)
    #expect(json == #"{"doubleProgression":{"incrementKg":2.5,"reps":{"max":12,"min":8},"sets":3}}"#)
    #expect(try JSONDecoder().decode(ProgressionRule.self, from: Data(json.utf8)) == rule)
}

@Test("A full backup survives encoding")
func backupRoundTrip() async throws {
    var contents = Fixtures.sampleContents
    contents.active = ActiveWorkoutState(
        workout: Workout(name: "Now", startedAt: Fixtures.now),
        rest: RestTimer(setID: UUID(), startedAt: Fixtures.now, endsAt: Fixtures.now.addingTimeInterval(90)))
    let snapshot = try await InMemoryStore(contents).backup.exportSnapshot()
    let data = try JSONEncoder().encode(snapshot)
    #expect(try JSONDecoder().decode(BackupSnapshot.self, from: data) == snapshot)
}
