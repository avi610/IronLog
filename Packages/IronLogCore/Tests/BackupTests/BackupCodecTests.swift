import Domain
import Foundation
import Testing
import TestSupport

@testable import Backup

@Suite struct BackupCodecTests {
    @Test("Everything survives a round trip")
    func roundTrip() throws {
        let snapshot = Sample.full()
        #expect(try BackupCodec.decode(BackupCodec.encode(snapshot)) == snapshot)
    }

    @Test("Dates keep their milliseconds", arguments: [
        0, 0.001, 0.123, 0.999, 1_768_500_000.001, 1_768_500_000.289, 1_768_500_000.57, 1_768_500_000.999, -0.001, -86_400.25,
    ])
    func fractionalDates(seconds: Double) throws {
        let date = Date(timeIntervalSince1970: seconds)
        let text = try #require(BackupDate.text(for: date))
        let decoded = try #require(BackupDate.date(from: text))
        #expect(abs(decoded.timeIntervalSince(date)) < 0.000_01)
        // A second trip changes nothing.
        #expect(BackupDate.text(for: decoded) == text)
    }

    @Test("Every millisecond of a second is exact")
    func everyMillisecond() {
        for millisecond in 0..<1000 {
            let date = Date(timeIntervalSince1970: 1_768_500_000 + Double(millisecond) / 1000)
            let text = BackupDate.text(for: date)
            #expect(text?.hasSuffix(".\(String(format: "%03d", millisecond))Z") == true)
            #expect(text.flatMap(BackupDate.date) == date)
        }
    }

    @Test("Sub-millisecond parts round to the nearest millisecond")
    func rounding() {
        #expect(BackupDate.text(for: Date(timeIntervalSince1970: 0.9996)) == "1970-01-01T00:00:01.000Z")
        #expect(BackupDate.text(for: Date(timeIntervalSince1970: 0.0004)) == "1970-01-01T00:00:00.000Z")
    }

    @Test("Dates without fractions or with offsets are accepted")
    func otherDateForms() {
        #expect(BackupDate.date(from: "1970-01-01T00:00:05Z") == Date(timeIntervalSince1970: 5))
        #expect(BackupDate.date(from: "1970-01-01T01:00:05+01:00") == Date(timeIntervalSince1970: 5))
        #expect(BackupDate.date(from: "yesterday") == nil)
    }

    @Test("Files are readable, sorted JSON with ISO dates")
    func format() throws {
        let text = String(decoding: try BackupCodec.encode(Sample.full()), as: UTF8.self)
        #expect(text.contains("\"exportedAt\" : \"2026-01-15T18:00:00.250Z\""))
        let keys = ["\"activeWorkout\"", "\"exercises\"", "\"exportedAt\"", "\"formatVersion\"", "\"settings\""]
        let positions = keys.compactMap { text.range(of: "\n  \($0)")?.lowerBound }
        #expect(positions.count == keys.count && positions == positions.sorted())
    }

    @Test("A newer version is rejected before the rest is read")
    func newerVersion() {
        let data = Data(#"{"formatVersion": 2, "workouts": "a different shape"}"#.utf8)
        #expect(throws: BackupCodecError.newerVersion(found: 2, supported: 1)) { try BackupCodec.decode(data) }
    }

    @Test("Impossible versions are rejected")
    func versionZero() {
        #expect(throws: BackupCodecError.unknownVersion(0)) { try BackupCodec.decode(Data(#"{"formatVersion": 0}"#.utf8)) }
    }

    @Test("Other files are not backups", arguments: ["", "hello", "[]", "{}", #"{"formatVersion": "1"}"#])
    func notABackup(text: String) {
        #expect(throws: BackupCodecError.notABackup) { try BackupCodec.decode(Data(text.utf8)) }
    }

    @Test("A cut-off file is rejected")
    func truncated() throws {
        let data = try BackupCodec.encode(Sample.full())
        #expect(throws: BackupCodecError.notABackup) { try BackupCodec.decode(data.prefix(data.count / 2)) }
    }

    @Test("Damage is reported with its place")
    func damaged() throws {
        var snapshot = Sample.full()
        snapshot.routines[0].name = "FIND ME"
        let text = String(decoding: try BackupCodec.encode(snapshot), as: UTF8.self)
        let broken = Data(text.replacing("\"FIND ME\"", with: "12").utf8)
        #expect(throws: BackupCodecError.damaged(detail: "routines[0].name has the wrong type.")) {
            try BackupCodec.decode(broken)
        }
        let missing = Data(#"{"formatVersion": 1}"#.utf8)
        #expect { try BackupCodec.decode(missing) } throws: { error in
            guard case .damaged(let detail) = error as? BackupCodecError else { return false }
            return detail.hasSuffix("is missing.")
        }
    }

    @Test("Values JSON cannot hold are refused, not written wrongly")
    func unencodable() {
        var snapshot = Sample.full()
        snapshot.settings.weightIncrement = .nan
        #expect(throws: EncodingError.self) { try BackupCodec.encode(snapshot) }
        snapshot = Sample.full()
        snapshot.exportedAt = Date(timeIntervalSince1970: .infinity)
        #expect(throws: EncodingError.self) { try BackupCodec.encode(snapshot) }
    }
}
