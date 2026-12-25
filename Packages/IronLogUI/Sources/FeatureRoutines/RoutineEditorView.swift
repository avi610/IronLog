import DesignSystem
import Domain
import ExercisePicker
import SwiftUI
import TestSupport

/// Creates or changes a routine. Present as a sheet.
struct RoutineEditorView: View {
    private enum TextInput { case name, notes }

    @Bindable var model: RoutineEditorModel
    @State private var isPicking = false
    @State private var isReordering = false
    @State private var isConfirmingDiscard = false
    @State private var removing: UUID?
    @FocusState private var textInput: TextInput?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if model.saveError != nil || model.visibleProblem != nil { problems }
                        textFields
                        ForEach(model.draft.exercises) { card(for: $0) }
                        Button("Add exercise", systemImage: "plus") {
                            stopTyping()
                            isPicking = true
                        }
                        .buttonStyle(.secondary(.fullWidth))
                    }
                    .padding(Theme.spacing)
                    .disabled(model.isSaving)
                    .id("content")
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: model.focus) { _, field in
                    guard let field else { return }
                    textInput = nil
                    withAnimation { proxy.scrollTo(field, anchor: .center) }
                }
                .onChange(of: model.visibleProblem) { _, problem in
                    if problem != nil { withAnimation { proxy.scrollTo("content", anchor: .top) } }
                }
                .onChange(of: model.saveError) { _, error in
                    if error != nil { withAnimation { proxy.scrollTo("content", anchor: .top) } }
                }
            }
            .screenContent()
            .safeAreaInset(edge: .bottom, spacing: 0) { numberPad }
            .navigationTitle(model.isNew ? "New routine" : "Edit routine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .interactiveDismissDisabled(model.hasChanges || model.isSaving)
        .onChange(of: textInput) { _, input in if input != nil { model.setFocus(nil) } }
        .task { await model.observe() }
        .sheet(isPresented: $isPicking) {
            ExercisePickerView(exercises: model.exercises, selection: .multiple, onPick: model.add).themed()
        }
        .sheet(isPresented: $isReordering) { reorderSheet.themed() }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") {
                stopTyping()
                if model.hasChanges { isConfirmingDiscard = true } else { dismiss() }
            }
            .disabled(model.isSaving)
            .confirmationDialog(
                model.isNew ? "Discard this routine?" : "Discard your changes?", isPresented: $isConfirmingDiscard,
                titleVisibility: .visible
            ) {
                Button(model.isNew ? "Discard routine" : "Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Save", action: save).disabled(model.isSaving)
        }
    }

    private func save() {
        stopTyping()
        Task { if await model.save() { dismiss() } }
    }

    private func stopTyping() {
        textInput = nil
        model.setFocus(nil)
    }

    // MARK: Top

    private var problems: some View {
        VStack(spacing: 12) {
            if let error = model.saveError {
                ErrorBanner(
                    "Couldn't save the routine", message: error, actionTitle: "Try again", action: save,
                    onDismiss: model.dismissSaveError)
            }
            if let problem = model.visibleProblem { ErrorBanner(problem.message) }
        }
    }

    private var textFields: some View {
        VStack(spacing: 12) {
            TextField("Name", text: $model.draft.name, prompt: prompt("Name, such as Push day"), axis: .vertical)
                .accessibilityLabel("Name")
                .font(.title3.bold())
                .focused($textInput, equals: .name)
                .submitLabel(.done)
                .onChange(of: model.draft.name) { _, name in
                    // A vertical field takes Return as a new line, but a name is one line.
                    guard name.contains(where: \.isNewline) else { return }
                    model.draft.name = name.split(whereSeparator: \.isNewline).joined(separator: " ")
                    textInput = nil
                }
                .inputField()
            TextField("Notes", text: $model.draft.notes, prompt: prompt("Notes"), axis: .vertical)
                .accessibilityLabel("Notes")
                .focused($textInput, equals: .notes)
                .inputField()
        }
    }

    private func prompt(_ text: String) -> Text { Text(text).foregroundStyle(Theme.textSecondary) }

    // MARK: Exercises

    private func card(for exercise: RoutineDraft.Exercise) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.name(of: exercise.exerciseID)).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    if let superset = model.draft.supersetName(of: exercise) {
                        Label(superset, systemImage: "link").font(.subheadline).foregroundStyle(Theme.textSecondary)
                    }
                }
                .frame(minHeight: 44)
                Spacer()
                menu(for: exercise)
            }
            SetTable(model: model, exercise: exercise)
            Button("Add set", systemImage: "plus") { withAnimation(.snappy) { model.draft.addSet(to: exercise.id) } }
                .buttonStyle(.secondary(.fullWidth))
                .accessibilityLabel("Add set to \(model.spokenName(of: exercise))")
            RestRow(model: model, exercise: exercise)
        }
        .card()
    }

    private func menu(for exercise: RoutineDraft.Exercise) -> some View {
        let exercises = model.draft.exercises
        let index = model.draft.position(of: exercise.id) ?? 0
        let next = index + 1 < exercises.count ? exercises[index + 1] : nil
        return Menu {
            if let next, exercise.supersetGroup == nil || exercise.supersetGroup != next.supersetGroup {
                Button("Superset with \(model.name(of: next.exerciseID))", systemImage: "link") {
                    model.draft.supersetWithNext(exercise.id)
                }
            }
            if exercise.supersetGroup != nil {
                Button("Remove from superset", systemImage: "personalhotspot.slash") {
                    withAnimation(.snappy) { model.draft.leaveSuperset(exercise.id) }
                }
            }
            if exercises.count > 1 {
                Button("Reorder exercises", systemImage: "arrow.up.arrow.down") {
                    stopTyping()
                    isReordering = true
                }
            }
            Button("Remove exercise", systemImage: "trash", role: .destructive) { removing = exercise.id }
        } label: {
            OptionsLabel()
        }
        .accessibilityLabel("Options for \(model.spokenName(of: exercise))")
        .confirmationDialog(
            "Remove \(model.name(of: exercise.exerciseID)) and its sets?",
            isPresented: Binding { removing == exercise.id } set: { if !$0 { removing = nil } },
            titleVisibility: .visible
        ) {
            Button("Remove exercise", role: .destructive) {
                withAnimation(.snappy) { model.remove(exercise: exercise.id) }
            }
        }
    }

    private var reorderSheet: some View {
        NavigationStack {
            ReorderList(items: model.draft.exercises.map {
                ReorderItem(id: $0.id, title: model.name(of: $0.exerciseID), detail: model.draft.supersetName(of: $0))
            }) { model.draft.move(fromOffsets: $0, toOffset: $1) }
            .screenContent()
            .navigationTitle("Reorder exercises")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { isReordering = false } } }
        }
    }

    // MARK: Numbers

    @ViewBuilder private var numberPad: some View {
        if let entry = model.entry {
            let next = model.nextField
            NumberPad(
                entry: Binding { model.entry ?? entry } set: { model.update($0) },
                onNext: next.map { next in { model.setFocus(next) } },
                onDone: { model.setFocus(nil) })
        }
    }
}

extension View {
    fileprivate func inputField() -> some View {
        padding(12)
            .frame(minHeight: 44)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.fieldRadius))
    }
}

// MARK: - Sets

private struct SetTable: View {
    let model: RoutineEditorModel
    let exercise: RoutineDraft.Exercise
    @Environment(\.dynamicTypeSize) private var typeSize

    private var columns: [RoutineEditorModel.Column] { model.columns(for: exercise) }

    var body: some View {
        VStack(alignment: .leading, spacing: typeSize.isAccessibilitySize ? 20 : 8) {
            if !typeSize.isAccessibilitySize && !exercise.sets.isEmpty { header }
            ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { index, set in
                let label = exercise.sets.label(at: index)
                if typeSize.isAccessibilitySize {
                    // Large text gets a line for each number.
                    VStack(alignment: .leading, spacing: 8) {
                        kindMenu(for: set, label: label, position: index + 1)
                        ForEach(columns, id: \.self) { column in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(title(of: column)).font(.subheadline).foregroundStyle(Theme.textSecondary)
                                    .accessibilityHidden(true)
                                field(column, of: set, position: index + 1)
                            }
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        kindMenu(for: set, label: label, position: index + 1)
                        ForEach(columns, id: \.self) { column in
                            if column == .maxReps {
                                Text("to").font(.subheadline).foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
                            }
                            field(column, of: set, position: index + 1)
                        }
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Set").frame(width: 44)
            ForEach(columns, id: \.self) { column in
                if column == .maxReps { Text("to").font(.subheadline).hidden() }
                Text(title(of: column)).frame(maxWidth: .infinity)
            }
        }
        .font(.caption).foregroundStyle(Theme.textSecondary)
        .accessibilityHidden(true)
    }

    private func title(of column: RoutineEditorModel.Column) -> String {
        switch column {
        case .weight:
            switch model.catalog[exercise.exerciseID]?.loadKind {
            case .bodyweight: "Added \(model.settings.unit.rawValue)"
            case .assisted: "Assist \(model.settings.unit.rawValue)"
            case .external, nil:
                typeSize.isAccessibilitySize ? "Weight, \(model.settings.unit.rawValue)" : model.settings.unit.rawValue
            }
        case .minReps: "Reps"
        case .maxReps: "Max reps"
        case .duration: "Time"
        }
    }

    private func spokenTitle(of column: RoutineEditorModel.Column) -> String {
        switch column {
        case .weight:
            switch model.catalog[exercise.exerciseID]?.loadKind {
            case .bodyweight: "added weight"
            case .assisted: "assistance"
            case .external, nil: "weight"
            }
        case .minReps: "reps"
        case .maxReps: "maximum reps"
        case .duration: "time"
        }
    }

    private func field(_ column: RoutineEditorModel.Column, of set: RoutineDraft.Set, position: Int) -> some View {
        let field = RoutineEditorModel.Field.set(exercise: exercise.id, set: set.id, column: column)
        let shown = model.displayed(field)
        return NumberField(
            "\(model.spokenName(of: exercise)), set \(position) \(spokenTitle(of: column))", text: shown?.text,
            placeholder: column == .maxReps && set.isAMRAP ? "max" : "–",
            isFocused: model.focus == field, spokenValue: shown?.spokenText
        ) { model.setFocus(field) }
        .id(field)
    }

    private func kindMenu(for set: RoutineDraft.Set, label: String, position: Int) -> some View {
        Menu {
            Picker("Kind", selection: Binding { set.kind } set: { kind in
                model.draft.update(set: set.id, in: exercise.id) { $0.kind = kind }
            }) {
                ForEach([SetKind.warmup, .working, .drop, .failure], id: \.self) { Text($0.name).tag($0) }
            }
            Button("Remove set", systemImage: "trash", role: .destructive) {
                withAnimation(.snappy) { model.remove(set: set.id, from: exercise.id) }
            }
        } label: {
            Text(typeSize.isAccessibilitySize ? "Set \(position): \(set.kind.name.lowercased())" : label)
                .font(.number(.body))
                .foregroundStyle(Theme.accent)
                .multilineTextAlignment(.leading)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel("\(model.spokenName(of: exercise)), set \(position)")
        .accessibilityValue(set.kind.name)
        .accessibilityHint("Changes the kind or removes the set")
    }
}

private struct RestRow: View {
    let model: RoutineEditorModel
    let exercise: RoutineDraft.Exercise
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let field = RoutineEditorModel.Field.rest(exercise: exercise.id)
        let shown = model.displayed(field)
        AdaptiveStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Rest between sets")
                if exercise.supersetGroup != nil {
                    Text("Starts after the last exercise of each round.")
                        .font(.caption).foregroundStyle(Theme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            NumberField(
                "\(model.spokenName(of: exercise)), rest", text: shown?.text, placeholder: "None",
                isFocused: model.focus == field, spokenValue: shown?.spokenText
            ) { model.setFocus(field) }
            .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 104)
            .id(field)
        }
    }
}

#Preview {
    let store = InMemoryStore(Fixtures.sampleContents)
    RoutineEditorView(model: RoutineEditorModel(
        routine: Fixtures.pushRoutine, newSortIndex: 1, catalog: Fixtures.exercises.byID,
        settings: .defaults(for: .kg), routines: store.routines, exercises: store.exercises, now: { Fixtures.now }))
    .themed()
}
