import Backup
import DesignSystem
import Domain
import SwiftUI
import UniformTypeIdentifiers

/// First version: units, defaults and a manual export. Step 4 adds import, automatic backups and plates.
public struct SettingsScreen: View {
    private let settings: any SettingsStore
    private let backup: any BackupStore

    @Environment(\.dismiss) private var dismiss
    @State private var current: AppSettings?
    @State private var export: BackupDocument?
    @State private var isExporting = false
    @State private var errorMessage: String?

    public init(settings: any SettingsStore, backup: any BackupStore) {
        self.settings = settings
        self.backup = backup
    }

    public var body: some View {
        NavigationStack {
            Form {
                if let current {
                    Section("Weights and rest") {
                        Picker("Unit", selection: unit(current)) {
                            Text("Kilograms").tag(WeightUnit.kg)
                            Text("Pounds").tag(WeightUnit.lb)
                        }
                        Picker("Weight step", selection: field(\.weightIncrement, current)) {
                            ForEach(steps(for: current), id: \.self) {
                                Text("\($0.formatted()) \(current.unit.rawValue)").tag($0)
                            }
                        }
                        Stepper(value: field(\.defaultRestSeconds, current), in: 0...600, step: 15) {
                            LabeledContent(
                                "Default rest", value: Duration.seconds(current.defaultRestSeconds)
                                    .formatted(.time(pattern: .minuteSecond)))
                        }
                    }
                    .listRowBackground(Theme.surface)
                }
                Section {
                    Button("Export backup") { Task { await prepareExport() } }.actionColor()
                } header: {
                    Text("Backup")
                } footer: {
                    Text("Deleting the app deletes your workouts. Save a backup to iCloud Drive or another safe place.")
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .screenContent()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .fileExporter(
                isPresented: $isExporting, document: export, contentType: .json,
                defaultFilename: "IronLog Export \(Date.now.formatted(.iso8601.year().month().day()))"
            ) { result in
                if case .failure(let error) = result { errorMessage = error.localizedDescription }
            }
            .alert("Something went wrong", isPresented: .constant(errorMessage != nil)) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .task { for await value in settings.observe() { current = value } }
    }

    private func steps(for settings: AppSettings) -> [Double] {
        let usual = settings.unit == .kg ? [0.5, 1, 1.25, 2.5, 5] : [1, 2.5, 5, 10]
        return usual.contains(settings.weightIncrement) ? usual : (usual + [settings.weightIncrement]).sorted()
    }

    /// Step, bar and plates only make sense in their own unit, so changing the unit resets them.
    private func unit(_ current: AppSettings) -> Binding<WeightUnit> {
        Binding { current.unit } set: { unit in
            guard unit != current.unit else { return }
            var changed = AppSettings.defaults(for: unit)
            changed.defaultRestSeconds = current.defaultRestSeconds
            save(changed)
        }
    }

    private func field<Value>(_ path: WritableKeyPath<AppSettings, Value>, _ current: AppSettings) -> Binding<Value> {
        Binding { current[keyPath: path] } set: { value in
            var changed = current
            changed[keyPath: path] = value
            save(changed)
        }
    }

    private func save(_ changed: AppSettings) {
        current = changed
        Task {
            do { try await settings.update(changed) } catch { errorMessage = error.localizedDescription }
        }
    }

    private func prepareExport() async {
        do {
            export = BackupDocument(data: try BackupCodec.encode(await backup.exportSnapshot()))
            isExporting = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct BackupDocument: FileDocument {
    static let readableContentTypes = [UTType.json]
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
