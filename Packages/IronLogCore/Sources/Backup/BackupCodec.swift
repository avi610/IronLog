import Domain
import Foundation

public enum BackupCodecError: Error, Equatable, LocalizedError {
    /// Not JSON, or JSON without a format version.
    case notABackup
    /// Made by a newer version of the app.
    case newerVersion(found: Int, supported: Int)
    /// A version number that no release has used.
    case unknownVersion(Int)
    /// A backup whose contents are damaged. `detail` says where.
    case damaged(detail: String)

    public var errorDescription: String? {
        switch self {
        case .notABackup:
            "This file is not an IronLog backup."
        case .newerVersion(let found, let supported):
            "This backup was made by a newer version of IronLog (format \(found); this version reads up to \(supported)). Update the app, then try again."
        case .unknownVersion(let version):
            "This backup has an unknown format version (\(version))."
        case .damaged(let detail):
            "This backup is damaged: \(detail)"
        }
    }
}

/// Reads and writes backup files: readable JSON with sorted keys and dates to the millisecond.
public enum BackupCodec {
    private struct Header: Decodable { var formatVersion: Int }

    public static func encode(_ snapshot: BackupSnapshot) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            guard let text = BackupDate.text(for: date) else {
                throw EncodingError.invalidValue(
                    date, .init(codingPath: encoder.codingPath, debugDescription: "The date is outside years 1 to 9999."))
            }
            var container = encoder.singleValueContainer()
            try container.encode(text)
        }
        return try encoder.encode(snapshot)
    }

    /// Checks the version first, so a newer file gives a clear error rather than a decoding failure.
    /// Run `BackupValidator` on the result before importing it.
    public static func decode(_ data: Data) throws(BackupCodecError) -> BackupSnapshot {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = BackupDate.date(from: text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "“\(text)” is not a date.")
            }
            return date
        }

        guard let header = try? decoder.decode(Header.self, from: data) else { throw .notABackup }
        let supported = BackupSnapshot.currentFormatVersion
        guard header.formatVersion <= supported else {
            throw .newerVersion(found: header.formatVersion, supported: supported)
        }
        guard header.formatVersion >= 1 else { throw .unknownVersion(header.formatVersion) }

        do {
            return try decoder.decode(BackupSnapshot.self, from: data)
        } catch let error as DecodingError {
            throw .damaged(detail: describe(error))
        } catch {
            throw .damaged(detail: error.localizedDescription)
        }
    }

    private static func describe(_ error: DecodingError) -> String {
        switch error {
        case .keyNotFound(let key, let context): "\(path(context.codingPath + [key])) is missing."
        case .valueNotFound(_, let context): "\(path(context.codingPath)) is empty."
        case .typeMismatch(_, let context): "\(path(context.codingPath)) has the wrong type."
        case .dataCorrupted(let context): "\(path(context.codingPath)) could not be read. \(context.debugDescription)"
        @unknown default: "The contents could not be read."
        }
    }

    /// "workouts[3].name"
    private static func path(_ keys: [any CodingKey]) -> String {
        let path = keys.reduce(into: "") { path, key in
            if let index = key.intValue {
                path += "[\(index)]"
            } else {
                path += path.isEmpty ? key.stringValue : ".\(key.stringValue)"
            }
        }
        return path.isEmpty ? "The file" : path
    }
}

/// ISO 8601 text in UTC with exactly three fraction digits.
/// Foundation's own style truncates the fraction, which can lose a millisecond, so it is rounded here.
enum BackupDate {
    private static let wholeSeconds = Date.ISO8601FormatStyle()
    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let years1To9999 = -62_135_596_800.0..<253_402_300_800.0

    static func text(for date: Date) -> String? {
        let milliseconds = (date.timeIntervalSince1970 * 1000).rounded()
        guard milliseconds.isFinite, years1To9999.contains(milliseconds / 1000) else { return nil }
        let seconds = (milliseconds / 1000).rounded(.down)
        let fraction = String(Int(milliseconds - seconds * 1000))
        let padding = String(repeating: "0", count: 3 - fraction.count)
        let whole = Date(timeIntervalSince1970: seconds).formatted(wholeSeconds)
        return "\(whole.dropLast()).\(padding)\(fraction)Z"
    }

    static func date(from text: String) -> Date? {
        guard let date = (try? fractional.parse(text)) ?? (try? wholeSeconds.parse(text)) else { return nil }
        return Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000).rounded() / 1000)
    }
}
