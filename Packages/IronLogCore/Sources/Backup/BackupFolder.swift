import Domain
import Foundation

public enum BackupFolderError: Error, Equatable, LocalizedError {
    /// The folder was deleted, moved to the bin, or is on a drive that is not available.
    case folderMissing
    /// The saved bookmark no longer works and could not be renewed. Ask the user to choose the folder again.
    case bookmarkStale
    case accessDenied
    case fileMissing(name: String)
    case failed(detail: String)

    public var errorDescription: String? {
        switch self {
        case .folderMissing: "The backup folder can't be found. Choose a backup folder again."
        case .bookmarkStale: "Access to the backup folder has expired. Choose the folder again."
        case .accessDenied: "IronLog isn't allowed to use the backup folder. Choose the folder again."
        case .fileMissing(let name): "The backup “\(name)” can't be found."
        case .failed(let detail): "The backup folder can't be used. \(detail)"
        }
    }
}

public struct BackupFile: Sendable, Hashable, Identifiable {
    public var id: URL { url }
    public let url: URL
    /// To the second, from the file name.
    public let createdAt: Date
    public let byteCount: Int
    /// Orders backups made within the same second.
    let sequence: Int
}

/// The folder the user chose for backups, which may be in iCloud Drive.
/// Every call takes and releases its own security-scoped access.
public actor BackupFolder {
    public struct Resolved: Sendable {
        public let folder: BackupFolder
        /// Set when the folder has moved. Save this in place of the old bookmark.
        public let renewedBookmark: Data?
    }

    public struct WriteResult: Sendable {
        public let file: BackupFile
        /// Old backups that should have been removed but couldn't be. The new backup is safe regardless.
        public let notRemoved: [BackupFile]
    }

    public static let backupsKept = 10

    public nonisolated let url: URL
    private let now: @Sendable () -> Date

    public init(url: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.url = url
        self.now = now
    }

    // MARK: Bookmarks

    /// Call right after the user picks a folder, and store the result.
    public static func bookmark(for url: URL) throws(BackupFolderError) -> Data {
        try mapping { try withAccess(to: url) { try makeBookmark(for: url) } }
    }

    public static func resolve(
        bookmark: Data, now: @escaping @Sendable () -> Date = { Date() }
    ) throws(BackupFolderError) -> Resolved {
        var isStale = false
        let url: URL
        do {
            url = try URL(resolvingBookmarkData: bookmark, options: resolutionOptions, bookmarkDataIsStale: &isStale)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            throw .folderMissing
        } catch {
            throw .bookmarkStale
        }
        let needsRenewal = isStale
        let renewed: Data? = try mapping {
            try withAccess(to: url) {
                try requireFolder(url)
                guard needsRenewal else { return nil }
                do { return try makeBookmark(for: url) } catch { throw BackupFolderError.bookmarkStale }
            }
        }
        return Resolved(folder: BackupFolder(url: url, now: now), renewedBookmark: renewed)
    }

    #if os(macOS)
    private static let creationOptions: URL.BookmarkCreationOptions = .withSecurityScope
    private static let resolutionOptions: URL.BookmarkResolutionOptions = [.withSecurityScope, .withoutUI]
    #else
    // iOS bookmarks from the file picker carry their security scope without asking for it.
    private static let creationOptions: URL.BookmarkCreationOptions = []
    private static let resolutionOptions: URL.BookmarkResolutionOptions = .withoutUI
    #endif

    private static func makeBookmark(for url: URL) throws -> Data {
        try requireFolder(url)
        return try url.bookmarkData(options: creationOptions, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    // MARK: Files

    /// Writes a new backup, then removes this app's oldest ones beyond `backupsKept`.
    public func write(_ snapshot: BackupSnapshot) async throws -> WriteResult {
        let data = try BackupCodec.encode(snapshot)
        let date = now()
        return try Self.mapping {
            try Self.withAccess(to: url) {
                try Self.requireFolder(url)
                let file = try create(data, at: date)
                return WriteResult(file: file, notRemoved: removeOld(keeping: file))
            }
        }
    }

    /// This app's backups, newest first. Other files are ignored.
    public func list() async throws(BackupFolderError) -> [BackupFile] {
        try Self.mapping { try Self.withAccess(to: url) { try backups() } }
    }

    /// Reads any backup the user picked, in this folder or elsewhere. Validate the result before importing it.
    public static func read(_ url: URL) async throws -> BackupSnapshot {
        let data = try mapping {
            try withAccess(to: url) {
                do {
                    return try coordinate(reading: url) { try Data(contentsOf: $0) }
                } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                    throw BackupFolderError.fileMissing(name: url.lastPathComponent)
                }
            }
        }
        return try BackupCodec.decode(data)
    }

    private func create(_ data: Data, at date: Date) throws -> BackupFile {
        for sequence in 1...100 {
            let name = BackupFileName(date: date, sequence: sequence)
            let target = url.appending(path: name.text, directoryHint: .notDirectory)
            let isWritten = try Self.coordinate(writing: target, options: .forReplacing) { target in
                // Never replace a file, whoever made it. Coordination keeps this check and the write together.
                guard !FileManager.default.fileExists(atPath: target.path) else { return false }
                try data.write(to: target, options: .atomic)
                return true
            }
            if isWritten {
                return BackupFile(url: target, createdAt: name.date, byteCount: data.count, sequence: sequence)
            }
        }
        throw BackupFolderError.failed(detail: "Too many backups were made at the same time.")
    }

    private func backups() throws -> [BackupFile] {
        try Self.requireFolder(url)
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        let contents = try Self.coordinate(reading: url) {
            try FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: Array(keys))
        }
        return contents.compactMap { item -> BackupFile? in
            guard let name = BackupFileName(item.lastPathComponent),
                let values = try? item.resourceValues(forKeys: keys), values.isRegularFile == true
            else { return nil }
            return BackupFile(
                url: item, createdAt: name.date, byteCount: values.fileSize ?? 0, sequence: name.sequence)
        }
        .sorted { ($0.createdAt, $0.sequence) > ($1.createdAt, $1.sequence) }
    }

    /// The new file always stays, even if the clock was wrong and it sorts as the oldest.
    private func removeOld(keeping newest: BackupFile) -> [BackupFile] {
        guard let all = try? backups() else { return [] }
        let others = all.filter { $0.url.lastPathComponent != newest.url.lastPathComponent }
        return others.dropFirst(Self.backupsKept - 1).filter { file in
            do {
                try Self.coordinate(writing: file.url, options: .forDeleting) { try FileManager.default.removeItem(at: $0) }
                return false
            } catch {
                return true
            }
        }
    }

    // MARK: Helpers

    private static func requireFolder(_ url: URL) throws {
        // A bookmark follows a deleted folder into the bin, where backups would soon be lost.
        guard !url.pathComponents.contains(where: { $0 == ".Trash" || $0 == ".Trashes" }) else {
            throw BackupFolderError.folderMissing
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw BackupFolderError.folderMissing
        }
    }

    private static func withAccess<Result>(to url: URL, _ body: () throws -> Result) throws -> Result {
        // False just means the URL needs no special access, such as a folder inside the app.
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        return try body()
    }

    private static func coordinate<Value>(reading url: URL, _ body: (URL) throws -> Value) throws -> Value {
        var coordinationError: NSError?
        var result: Result<Value, any Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
            result = Result { try body(url) }
        }
        return try outcome(result, coordinationError)
    }

    private static func coordinate<Value>(
        writing url: URL, options: NSFileCoordinator.WritingOptions, _ body: (URL) throws -> Value
    ) throws -> Value {
        var coordinationError: NSError?
        var result: Result<Value, any Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &coordinationError) { url in
            result = Result { try body(url) }
        }
        return try outcome(result, coordinationError)
    }

    private static func outcome<Value>(_ result: Result<Value, any Error>?, _ error: NSError?) throws -> Value {
        if let error { throw error }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }

    private static func mapping<Value>(_ body: () throws -> Value) throws(BackupFolderError) -> Value {
        do {
            return try body()
        } catch let error as BackupFolderError {
            throw error
        } catch let error as CocoaError {
            switch error.code {
            case .fileReadNoPermission, .fileWriteNoPermission: throw .accessDenied
            case .fileNoSuchFile, .fileReadNoSuchFile: throw .folderMissing
            default: throw .failed(detail: error.localizedDescription)
            }
        } catch {
            throw .failed(detail: error.localizedDescription)
        }
    }
}

/// "IronLog Backup 2026-01-15 18-00-00Z.json", with "-2" added for a second one in the same second.
/// UTC, so names sort in the order the files were made. Not " (2)", which other
/// software adds to copies. Rotation deletes only files with exactly this form.
struct BackupFileName: Equatable {
    private static let prefix = "IronLog Backup "
    private static let style = Date.VerbatimFormatStyle(
        format: "\(year: .padded(4))-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))-\(minute: .twoDigits)-\(second: .twoDigits)",
        timeZone: .gmt, calendar: Calendar(identifier: .gregorian))

    let date: Date
    let sequence: Int

    init(date: Date, sequence: Int = 1) {
        self.date = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
        self.sequence = sequence
    }

    init?(_ text: String) {
        guard let match = text.wholeMatch(
            of: /IronLog Backup (\d{4}-\d{2}-\d{2}) (\d{2})-(\d{2})-(\d{2})Z(?:-(\d{1,3}))?\.json/),
            let date = try? Date("\(match.1)T\(match.2):\(match.3):\(match.4)Z", strategy: .iso8601)
        else { return nil }
        self.init(date: date, sequence: match.5.flatMap { Int($0) } ?? 1)
        // Rejects forms the app never writes, such as "-1" or 31 February.
        guard self.text == text else { return nil }
    }

    var text: String {
        "\(Self.prefix)\(date.formatted(Self.style))Z\(sequence > 1 ? "-\(sequence)" : "").json"
    }
}
