import DesignSystem
import Domain
import ExercisePicker
import SwiftUI

enum WorkoutSheet: Hashable, Identifiable {
    case addExercises, name, workoutNote
    /// These carry the ID of the exercise in the workout, not the catalog.
    case replace(UUID), superset(UUID), exerciseNote(UUID)

    var id: Self { self }
}

struct WorkoutSheetView: View {
    let model: WorkoutModel
    let sheet: WorkoutSheet

    private var workout: Workout? { model.session.state?.workout }

    var body: some View {
        switch sheet {
        case .addExercises:
            ExercisePickerView(exercises: model.exercises, selection: .multiple) { ids in
                Task { await model.addExercises(ids) }
            }
        case .replace(let id):
            ExercisePickerView(exercises: model.exercises, selection: .single) { ids in
                guard let exerciseID = ids.first else { return }
                Task { await model.replace(id, with: exerciseID) }
            }
        case .superset(let id):
            SupersetEditor(model: model, exerciseID: id)
        case .name:
            TextEditorSheet(title: "Workout name", text: workout?.name ?? "", isMultiline: false) { model.rename($0) }
        case .workoutNote:
            TextEditorSheet(title: "Workout note", text: workout?.notes ?? "") { model.session.setNotes($0) }
        case .exerciseNote(let id):
            TextEditorSheet(
                title: "Exercise note", text: workout?.exercises.first { $0.id == id }?.notes ?? ""
            ) { model.session.setNotes($0, for: id) }
        }
    }
}

/// Stores every change as it is typed, so swiping the sheet away loses nothing.
private struct TextEditorSheet: View {
    let title: String
    let isMultiline: Bool
    let onChange: (String) -> Void
    @State private var text: String
    @FocusState private var isFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(title: String, text: String, isMultiline: Bool = true, onChange: @escaping (String) -> Void) {
        self.title = title
        self.isMultiline = isMultiline
        self.onChange = onChange
        _text = State(initialValue: text)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                TextField(title, text: $text, prompt: Text(title).foregroundStyle(Theme.textSecondary), axis: isMultiline ? .vertical : .horizontal)
                    .lineLimit(isMultiline ? 4...12 : 1...1)
                    .focused($isFocused)
                    .submitLabel(isMultiline ? .return : .done)
                    .onSubmit { if !isMultiline { dismiss() } }
                    .padding(12)
                    .background(Theme.field, in: .rect(cornerRadius: Theme.fieldRadius))
                    .padding(Theme.spacing)
            }
            .screenContent()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .onAppear { isFocused = true }
        .onChange(of: text) { _, text in onChange(text) }
    }
}

/// Chooses which other exercises are done in turns with this one.
private struct SupersetEditor: View {
    let model: WorkoutModel
    let exerciseID: UUID
    @State private var selected: Set<UUID>
    @Environment(\.dismiss) private var dismiss

    init(model: WorkoutModel, exerciseID: UUID) {
        self.model = model
        self.exerciseID = exerciseID
        let exercises = model.session.state?.workout.exercises ?? []
        let group = exercises.first { $0.id == exerciseID }?.supersetGroup
        _selected = State(initialValue: Set(
            exercises.filter { group != nil && $0.supersetGroup == group && $0.id != exerciseID }.map(\.id)))
    }

    var body: some View {
        let exercises = model.session.state?.workout.exercises ?? []
        let current = exercises.first { $0.id == exerciseID }.map { model.name(of: $0.exerciseID) } ?? ""
        NavigationStack {
            List {
                Section {
                    ForEach(exercises.filter { $0.id != exerciseID }) { row($0) }
                } header: {
                    Text("Do \(current) in turns with").foregroundStyle(Theme.textSecondary).textCase(nil)
                } footer: {
                    Text("Rest starts after the last exercise of each round.").foregroundStyle(Theme.textSecondary)
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .screenContent()
            .navigationTitle("Superset")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        withAnimation(.snappy) { model.makeSuperset(selected.union([exerciseID])) }
                        dismiss()
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
    }

    private func row(_ performed: WorkoutExercise) -> some View {
        let isSelected = selected.contains(performed.id)
        return Button {
            if isSelected { selected.remove(performed.id) } else { selected.insert(performed.id) }
        } label: {
            HStack {
                Text(model.name(of: performed.exerciseID)).foregroundStyle(Theme.text)
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Theme.accent : Theme.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
