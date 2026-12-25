import Domain
import Foundation
import Synchronization
import Testing
import TestSupport

@testable import Backup

/// A real folder, removed when the test ends.
private final class TemporaryFolder: Sendable {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "BackupFolderTests-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }

    var names: Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []) }
    func add(_ name: String, _ text: String = "mine") throws {
        try Data(text.utf8).write(to: url.appending(path: name))
    }
}

private final class TestClock: Sendable {
    private let date: Mutex<Date>
    init(_ date: Date = Fixtures.now) { self.date = Mutex(date) }
    func advance(_ seconds: TimeInterval) { date.withLock { $0 += seconds } }
    var now: @Sendable () -> Date { { self.date.withLock { $0 } } }
}

@Suite struct BackupFolderTests {
    @Test("A written backup is named by time, listed and readable")
    func writeAndRead() async throws {
        let temporary = try TemporaryFolder()
        let folder = BackupFolder(url: temporary.url, now: TestClock(Fixtures.now.addingTimeInterval(0.7)).now)
        let snapshot = Sample.full()
        let result = try await folder.write(snapshot)
        #expect(temporary.names == ["IronLog Backup 2026-01-15 18-00-00Z.json"])
        #expect(result.notRemoved.isEmpty)
        let listed = try await folder.list()
        #expect(listed.map(\.createdAt) == [Fixtures.now])
        #expect(listed.map(\.byteCount) == [try BackupCodec.encode(snapshot).count])
        #expect(listed.map(\.url.lastPathComponent) == [result.file.url.lastPathComponent])
        #expect(try await BackupFolder.read(listed[0].url) == snapshot)
    }

    @Test("Backups in the same second do not replace each other")
    func sameSecond() async throws {
        let temporary = try TemporaryFolder()
        let folder = BackupFolder(url: temporary.url, now: TestClock().now)
        for _ in 0..<3 { _ = try await folder.write(Sample.full()) }
        #expect(try await folder.list().map(\.url.lastPathComponent) == [
            "IronLog Backup 2026-01-15 18-00-00Z-3.json", "IronLog Backup 2026-01-15 18-00-00Z-2.json",
            "IronLog Backup 2026-01-15 18-00-00Z.json",
        ])
    }

    @Test("Only the newest 10 are kept, and other files are never touched")
    func rotation() async throws {
        let temporary = try TemporaryFolder()
        let others: Set = [
            "notes.txt", "IronLog Backup.json", "IronLog Backup 2020-01-01 10-00-00Z copy.json",
            "IronLog Backup 2020-01-01 10-00-00Z 2.json", "IronLog Backup 2020-01-01 10-00-00Z (2).json",
            "IronLog Backup 2020-01-01 10-00-00Z-1.json", "IronLog Backup 2020-02-31 10-00-00Z.json",
            "My IronLog Backup 2020-01-01 10-00-00Z.json", "IronLog Backup 2020-01-01 10-00-00Z.json.bak",
        ]
        for name in others { try temporary.add(name) }
        let directory = "IronLog Backup 2020-01-01 10-00-00Z.json"
        try FileManager.default.createDirectory(at: temporary.url.appending(path: directory), withIntermediateDirectories: true)

        let clock = TestClock()
        let folder = BackupFolder(url: temporary.url, now: clock.now)
        for _ in 0..<13 {
            _ = try await folder.write(Sample.full())
            clock.advance(60)
        }
        let kept = try await folder.list()
        #expect(kept.map(\.createdAt) == (3..<13).reversed().map { Fixtures.now.addingTimeInterval(Double($0) * 60) })
        #expect(temporary.names == others.union([directory]).union(kept.map(\.url.lastPathComponent)))
    }

    @Test("A new backup survives even when the clock went backwards")
    func clockWentBack() async throws {
        let temporary = try TemporaryFolder()
        let clock = TestClock()
        let folder = BackupFolder(url: temporary.url, now: clock.now)
        for _ in 0..<10 {
            _ = try await folder.write(Sample.full())
            clock.advance(60)
        }
        clock.advance(-86_400)
        let newest = try await folder.write(Sample.full()).file
        let kept = try await folder.list()
        #expect(kept.count == 10)
        #expect(kept.last?.createdAt == newest.createdAt)
    }

    @Test("A missing folder is an error and is not created")
    func missingFolder() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "missing-\(UUID())", directoryHint: .isDirectory)
        let folder = BackupFolder(url: url, now: TestClock().now)
        await #expect(throws: BackupFolderError.folderMissing) { try await folder.write(Sample.full()) }
        await #expect(throws: BackupFolderError.folderMissing) { try await folder.list() }
        #expect(throws: BackupFolderError.folderMissing) { try BackupFolder.bookmark(for: url) }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("A read-only folder reports denied access")
    func readOnlyFolder() async throws {
        let temporary = try TemporaryFolder()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: temporary.url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: temporary.url.path) }
        let folder = BackupFolder(url: temporary.url, now: TestClock().now)
        await #expect(throws: BackupFolderError.accessDenied) { try await folder.write(Sample.full()) }
    }

    @Test("A missing file and a damaged file give different errors")
    func badFiles() async throws {
        let temporary = try TemporaryFolder()
        await #expect(throws: BackupFolderError.fileMissing(name: "gone.json")) {
            try await BackupFolder.read(temporary.url.appending(path: "gone.json"))
        }
        try temporary.add("bad.json", "not json")
        await #expect(throws: BackupCodecError.notABackup) {
            try await BackupFolder.read(temporary.url.appending(path: "bad.json"))
        }
    }

    @Test("A bookmark leads back to the folder")
    func bookmark() async throws {
        let temporary = try TemporaryFolder()
        let bookmark = try BackupFolder.bookmark(for: temporary.url)
        let resolved = try BackupFolder.resolve(bookmark: bookmark, now: TestClock().now)
        #expect(resolved.renewedBookmark == nil)
        _ = try await resolved.folder.write(Sample.full())
        #expect(temporary.names.count == 1)
    }

    @Test("A bookmark follows a moved folder and is renewed")
    func movedFolder() async throws {
        let temporary = try TemporaryFolder()
        let old = temporary.url.appending(path: "old", directoryHint: .isDirectory)
        let new = temporary.url.appending(path: "new", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        let bookmark = try BackupFolder.bookmark(for: old)
        try FileManager.default.moveItem(at: old, to: new)
        let resolved = try BackupFolder.resolve(bookmark: bookmark)
        #expect(resolved.folder.url.lastPathComponent == "new")
        let renewed = try #require(resolved.renewedBookmark)
        #expect(try BackupFolder.resolve(bookmark: renewed).renewedBookmark == nil)
    }

    @Test("Bookmarks to deleted or binned folders, and damaged bookmarks, are typed errors")
    func badBookmarks() throws {
        let temporary = try TemporaryFolder()
        let bin = temporary.url.appending(path: ".Trash", directoryHint: .isDirectory)
        let binned = temporary.url.appending(path: "binned", directoryHint: .isDirectory)
        let deleted = temporary.url.appending(path: "deleted", directoryHint: .isDirectory)
        for url in [bin, binned, deleted] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        let binnedBookmark = try BackupFolder.bookmark(for: binned)
        let deletedBookmark = try BackupFolder.bookmark(for: deleted)
        try FileManager.default.moveItem(at: binned, to: bin.appending(path: "binned"))
        try FileManager.default.removeItem(at: deleted)
        #expect(throws: BackupFolderError.folderMissing) { try BackupFolder.resolve(bookmark: binnedBookmark) }
        #expect(throws: BackupFolderError.folderMissing) { try BackupFolder.resolve(bookmark: deletedBookmark) }
        #expect(throws: BackupFolderError.bookmarkStale) { try BackupFolder.resolve(bookmark: Data("junk".utf8)) }
    }
}
