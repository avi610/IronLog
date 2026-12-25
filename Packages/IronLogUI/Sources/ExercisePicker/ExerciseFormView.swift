import DesignSystem
import Domain
import SwiftUI

/// Present as a sheet. Dismisses itself after `onSave`, or when cancelled.
package struct ExerciseFormView: View {
    @State private var model: ExerciseFormModel
    @State private var isConfirmingDiscard = false
    @FocusState private var isNameFocused: Bool
    @Environment(\.dismiss) private var dismiss
    private let onSave: (Exercise) -> Void

    package init(model: ExerciseFormModel, onSave: @escaping (Exercise) -> Void = { _ in }) {
        _model = State(initialValue: model)
        self.onSave = onSave
    }

    package var body: some View {
        NavigationStack {
            Form {
                if let message = model.errorMessage {
                    ErrorBanner("Couldn't save the exercise", message: message) { model.errorMessage = nil }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                Group {
                    if !model.editsNotesOnly {
                        nameSection
                        muscleSection
                        loadSection
                        metricSection
                    }
                    notesSection
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .screenContent()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if model.hasChanges { isConfirmingDiscard = true } else { dismiss() } }
                        .confirmationDialog(
                            "Discard your changes?", isPresented: $isConfirmingDiscard, titleVisibility: .visible
                        ) {
                            Button("Discard changes", role: .destructive) { dismiss() }
                            Button("Keep editing", role: .cancel) {}
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(!model.canSave)
                }
            }
        }
        .interactiveDismissDisabled(model.hasChanges || model.isSaving)
        .onAppear { if model.original == nil, model.name.isEmpty { isNameFocused = true } }
    }

    private var title: String {
        if model.original == nil { return "New exercise" }
        return model.editsNotesOnly ? "Edit notes" : "Edit exercise"
    }

    private func save() {
        Task {
            guard let exercise = await model.save() else { return }
            onSave(exercise)
            dismiss()
        }
    }

    private var nameSection: some View {
        Section {
            TextField("Name", text: $model.name)
                .focused($isNameFocused)
                .textInputAutocapitalization(.words)
                .submitLabel(.done)
        } header: {
            Text("Name")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let duplicateWarning {
                    Label(duplicateWarning, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.text)
                }
                if let missing = model.missing { Text(missing) }
            }
            .foregroundStyle(Theme.textSecondary)
        }
    }

    private var duplicateWarning: String? {
        switch model.duplicate {
        case .active(let name): "You already have “\(name)”. You can still save this one."
        case .archived(let name):
            "“\(name)” is archived. You can restore it from the Exercises tab, or still save this one."
        case nil: nil
        }
    }

    private var muscleSection: some View {
        Section("Muscles and equipment") {
            choice("Main muscle", selection: $model.primaryMuscle, name: \.displayName)
            NavigationLink {
                SecondaryMusclesView(model: model)
            } label: {
                LabeledContent("Other muscles") {
                    Text(
                        model.secondaryMuscles.isEmpty
                            ? "None" : model.secondaryMuscles.map(\.displayName).joined(separator: ", "))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            choice("Equipment", selection: $model.equipment, name: \.displayName)
        }
    }

    private func choice<Value: Hashable & CaseIterable>(
        _ title: String, selection: Binding<Value?>, name: @escaping (Value) -> String
    ) -> some View {
        Picker(title, selection: selection) {
            if selection.wrappedValue == nil { Text("Choose").tag(Value?.none) }
            ForEach(Array(Value.allCases), id: \.self) { Text(name($0)).tag(Value?.some($0)) }
        }
    }

    private var loadSection: some View {
        Section {
            ForEach(LoadKind.allCases, id: \.self) { kind in
                Button { model.choose(kind) } label: {
                    CheckRow(title: kind.displayName, detail: kind.explanation, isOn: model.loadKind == kind)
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("How weight counts")
        } footer: {
            if model.changesPastWorkouts { pastWorkoutsNote }
        }
    }

    private var metricSection: some View {
        Section("Sets are measured in") {
            ForEach(SetMetric.allCases, id: \.self) { metric in
                Button { model.metric = metric } label: {
                    CheckRow(title: metric.displayName, detail: nil, isOn: model.metric == metric)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var pastWorkoutsNote: some View {
        Label("This also changes how your past workouts are counted.", systemImage: "exclamationmark.triangle")
            .foregroundStyle(Theme.text)
    }

    private var notesSection: some View {
        Section("Notes") {
            TextField("Seat height, grip, cues", text: $model.notes, axis: .vertical)
                .lineLimit(3...)
                .accessibilityLabel("Notes")
        }
    }
}

private struct SecondaryMusclesView: View {
    let model: ExerciseFormModel

    var body: some View {
        List(Muscle.allCases.filter { $0 != model.primaryMuscle }, id: \.self) { muscle in
            Button { model.toggleSecondary(muscle) } label: {
                CheckRow(title: muscle.displayName, detail: nil, isOn: model.secondaryMuscles.contains(muscle))
            }
            .buttonStyle(.plain)
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .screenContent()
        .navigationTitle("Other muscles")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CheckRow: View {
    let title: String
    let detail: String?
    let isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Theme.text)
                if let detail { Text(detail).font(.footnote).foregroundStyle(Theme.textSecondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Theme.accent).opacity(isOn ? 1 : 0)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, detail].compactMap(\.self).joined(separator: ". "))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}
