# C4: backup files and design components

**Own:** `Packages/IronLogCore/Sources/Backup/`, `Packages/IronLogCore/Tests/BackupTests/`, `Packages/IronLogUI/Sources/DesignSystem/`
**Read:** `docs/specs/system-surfaces.md` (backup), `docs/specs/product.md` (look), the existing screens in `Packages/IronLogUI/Sources/Feature*`

## Backup

- `BackupCodec`: encode and decode `BackupSnapshot` as readable JSON with sorted keys and ISO 8601 dates **with fractional seconds**, so a decoded date equals the original to the millisecond. Check `formatVersion` before decoding the rest; reject newer versions with a clear typed error.
- `BackupValidator`: before any import, reject duplicate IDs, references to missing exercises, non-finite or negative numbers, ends before starts, completed workouts without an end, and more than one active program. Return every problem found, with readable messages, and a summary of counts.
- `CSVExporter`: one row per completed set, oldest first, weights in the chosen unit, with a header. Quote correctly per RFC 4180 and neutralise cells that spreadsheets would run as formulas.
- `BackupFolder`: writes atomically to a given folder with file coordination, names files by date and time, and keeps the newest 10 **of its own files only**. It must never delete a file it did not create. List existing backups. Create and resolve the folder bookmark, reporting stale or missing folders as typed errors. Use the right bookmark options per platform.

## Design components

Kanagawa wave colours only, through `Theme`. Existing `Theme`, `Format` and view modifier names must keep working.

- `SecondaryButtonStyle` and `PrimaryButtonStyle`, with at least 4.5:1 text contrast in every state. The blue text on tinted bordered buttons ("+15 s", "Skip") currently falls short; this replaces it.
- `NumberPad`: a large custom pad for weight, reps and duration with step buttons (± increment), clear, next and done. Decimal key only for weight, using the user's decimal separator. Put the entry logic in a plain testable type.
- `NumberField`: the set-row field with normal, focused, empty and completed states.
- `RestRing`: circular countdown driven by dates, respecting Reduce Motion.
- `EmptyState`, `ErrorBanner`, `RecordBadge` (icon plus text, `Theme.record`), `StatTile`.
- Everything supports the largest Dynamic Type size without clipping, has VoiceOver labels and 44-point targets, and has a preview.

UI code cannot run under `swift test`. Build it with `xcodegen generate` and `xcodebuild build -project IronLog.xcodeproj -scheme IronLog -destination 'generic/platform=iOS Simulator' -derivedDataPath DerivedData -quiet -jobs 3`. Check it visually on a simulator that you create and name `IronLog-C4`, using a temporary gallery screen you do not commit. Delete that simulator when finished, and no other.

## Tests must cover

Round trip including fractional dates, newer and corrupt files, every validator rule, CSV quoting and formulas, rotation leaving other files alone, and a missing folder.
