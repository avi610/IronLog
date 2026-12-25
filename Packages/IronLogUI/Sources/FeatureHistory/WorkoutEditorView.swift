import DesignSystem
import Domain
import ExercisePicker
import SwiftUI
import TestSupport

/// Present as a sheet. Closing it without saving changes nothing.
struct WorkoutEditorView: View {
    @State private var editor: WorkoutEditor
    private let exercises: any ExerciseRepository

    @State private var isConfirmingDiscard = false
    @State private var isPickingExercises = false
    @FocusState private var isTyping: Bool
    @Environment(\.dismiss) private var dismiss

    init(editor: WorkoutEditor, exercises: any ExerciseRepository) {
        _editor = State(initialValue: editor)
        self.exercises = exercises
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroller in
                ScrollView {
                    form.padding(Theme.spacing).disabled(editor.isSaving)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: editor.pad?.field) { _, field in
                    guard let field else { return }
                    isTyping = false
                    withAnimation { scroller.scrollTo(field.setID, anchor: .center) }
                }
                .screenContent()
                .safeAreaInset(edge: .bottom, spacing: 0) { numberPad }
                .navigationTitle("Edit workout")
                .navigationBarTitleDisplayMode(.inline)
                // Outside `screenContent`, whose text colour would hide which buttons are disabled.
                .toolbar { toolbar(scroller) }
            }
        }
        .onChange(of: isTyping) { _, isTyping in if isTyping { editor.closePad() } }
        .interactiveDismissDisabled(editor.draft.hasChanges || editor.isSaving)
        .sheet(isPresented: $isPickingExercises) {
            ExercisePickerView(exercises: exercises, selection: .multiple) { editor.addExercises($0) }.themed()
        }
        .task { await editor.follow() }
    }

    @ToolbarContentBuilder private func toolbar(_ scroller: ScrollViewProxy) -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") {
                if editor.draft.hasChanges { isConfirmingDiscard = true } else { dismiss() }
            }
            .disabled(editor.isSaving)
            .confirmationDialog("Discard your changes?", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            } message: {
                Text("The workout stays as it was.")
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Save") { save(scroller) }.disabled(!editor.draft.hasChanges || editor.isSaving)
        }
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("Done") { isTyping = false }
        }
    }

    private func save(_ scroller: ScrollViewProxy) {
        isTyping = false
        Task {
            if await editor.save() {
                dismiss()
            } else {
                withAnimation { scroller.scrollTo(Self.messagesID, anchor: .top) }
                let message = editor.saveError ?? editor.visibleProblems.map(\.message).joined(separator: " ")
                AccessibilityNotification.Announcement("Not saved. \(message)").post()
            }
        }
    }

    @ViewBuilder private var numberPad: some View {
        if let pad = editor.pad {
            NumberPad(
                entry: Binding { editor.pad?.entry ?? pad.entry } set: { editor.type($0) },
                onNext: editor.nextField.map { next in { editor.open(next) } }, onDone: editor.closePad)
        }
    }

    // MARK: Form

    private static let messagesID = "messages"

    private var form: some View {
        let supersets = supersetNames(in: editor.draft.workout.exercises)
        let missing = editor.visibleProblems.reduce(into: Set<UUID>()) { result, problem in
            if case .missingValues(let ids) = problem { result.formUnion(ids) }
        }
        return VStack(alignment: .leading, spacing: Theme.spacing) {
            messages.id(Self.messagesID)
            if editor.isFromProgram {
                Label(
                    "This workout came from a program. Editing it doesn't change the program's weights.",
                    systemImage: "info.circle")
                    .font(.subheadline)
                    .card()
            }
            details
            ForEach(editor.draft.workout.exercises) { performed in
                EditedExerciseCard(
                    editor: editor, performed: performed, superset: performed.supersetGroup.flatMap { supersets[$0] },
                    missing: missing, isTyping: $isTyping)
            }
            Button("Add exercise", systemImage: "plus") {
                editor.closePad()
                isPickingExercises = true
            }
            .buttonStyle(.secondary(.fullWidth))
        }
    }

    /// Always present, so that there is somewhere to scroll to.
    private var messages: some View {
        VStack(spacing: Theme.spacing) {
            if let error = editor.saveError {
                ErrorBanner("Couldn't save the workout", message: error, onDismiss: editor.dismissError)
            }
            if !editor.visibleProblems.isEmpty {
                ErrorBanner("Fix this before saving", message: editor.visibleProblems.map(\.message).joined(separator: "\n"))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledField("Name") {
                TextField("Name", text: $editor.draft.name).focused($isTyping).fieldBox()
            }
            DateRow("Start", selection: Binding { editor.draft.workout.startedAt } set: { editor.moveStart(to: $0) })
            DateRow("End", selection: $editor.draft.end)
            LabeledField("Notes") {
                TextField("Notes", text: $editor.draft.notes, axis: .vertical).focused($isTyping).fieldBox()
            }
        }
        .card()
    }
}

// MARK: - Exercise

private struct EditedExerciseCard: View {
    let editor: WorkoutEditor
    let performed: WorkoutExercise
    let superset: String?
    let missing: Set<UUID>
    let isTyping: FocusState<Bool>.Binding

    @State private var isConfirmingRemoval = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var name: String { editor.catalog[performed.exerciseID]?.name ?? HistoryText.unknownExercise }
    private var loadKind: LoadKind? { editor.catalog[performed.exerciseID]?.loadKind }
    private var isTimed: Bool { editor.metric(of: performed) == .duration }

    var body: some View {
        let labels = SetLabel.labels(for: performed.sets)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    if let superset { SupersetTag(name: superset) }
                    Text(name).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { isConfirmingRemoval = true } label: {
                    Image(systemName: "trash").foregroundStyle(Theme.destructive)
                        .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(name)")
                .confirmationDialog(
                    "Remove \(name) and its sets?", isPresented: $isConfirmingRemoval, titleVisibility: .visible
                ) {
                    Button("Remove exercise", role: .destructive) { editor.removeExercise(id: performed.id) }
                }
            }
            if performed.sets.isEmpty {
                Text("No sets. This exercise is removed when you save.")
                    .font(.subheadline).foregroundStyle(Theme.textSecondary)
            } else if !typeSize.isAccessibilitySize {
                header
            }
            ForEach(performed.sets) { set in
                row(set, label: labels[set.id] ?? SetLabel(short: "–", spoken: "Set")).id(set.id)
            }
            Button("Add set", systemImage: "plus") { editor.draft.addSet(to: performed.id) }
                .buttonStyle(.secondary)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Add set to \(name)")
            TextField(
                "Exercise notes",
                text: Binding { performed.notes } set: { editor.draft.setNotes($0, forExercise: performed.id) },
                axis: .vertical)
                .focused(isTyping)
                .fieldBox()
                .accessibilityLabel("Notes for \(name)")
        }
        .card()
    }

    private var weightTitle: String {
        let unit = editor.settings.unit.rawValue
        return switch loadKind {
        case .bodyweight: "+\(unit)"
        case .assisted: "Assist \(unit)"
        case .external, nil: unit
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Set").frame(width: setWidth)
            Text(weightTitle).frame(maxWidth: .infinity)
            Text(isTimed ? "Time" : "Reps").frame(maxWidth: .infinity)
            Text("RPE").frame(maxWidth: .infinity)
        }
        .font(.caption).foregroundStyle(Theme.textSecondary)
        .accessibilityHidden(true)
    }

    private let setWidth: CGFloat = 56

    private func row(_ set: SetEntry, label: SetLabel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if typeSize.isAccessibilitySize {
                setMenu(set, label: label)
                LabeledField(weightTitle) { weightField(set, label: label) }
                LabeledField(isTimed ? "Time" : "Reps") { resultField(set, label: label) }
                LabeledField("RPE") { rpeMenu(set, label: label) }
            } else {
                HStack(spacing: 8) {
                    setMenu(set, label: label).frame(width: setWidth)
                    weightField(set, label: label)
                    resultField(set, label: label)
                    rpeMenu(set, label: label)
                }
            }
            if !set.isCompleted {
                Text("Not done, so it isn't counted.").font(.caption).foregroundStyle(Theme.textSecondary)
            }
            if missing.contains(set.id) {
                Label(isTimed ? "Enter a time" : "Enter the reps", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.destructive)
            }
        }
    }

    private func setMenu(_ set: SetEntry, label: SetLabel) -> some View {
        Menu {
            Picker("Kind", selection: Binding { set.kind } set: { kind in editor.draft.updateSet(id: set.id) { $0.kind = kind } }) {
                ForEach(SetKind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if !set.isCompleted {
                Button("Mark as done", systemImage: "checkmark") { editor.draft.markDone(setID: set.id) }
            }
            Button("Remove set", systemImage: "trash", role: .destructive) { editor.removeSet(id: set.id) }
        } label: {
            HStack(spacing: 4) {
                Text(typeSize.isAccessibilitySize ? longText(set, label) : shortText(set, label))
                    .font(.number(.body))
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    .minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : 0.5)
                    .multilineTextAlignment(.leading)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(Theme.textSecondary)
            }
            .foregroundStyle(Theme.text)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel("\(label.spoken) options")
        .accessibilityValue(set.kind.title)
    }

    /// "W", "2", or "2 D" and "2 F" for drop sets and sets to failure.
    private func shortText(_ set: SetEntry, _ label: SetLabel) -> String {
        switch set.kind {
        case .warmup, .working: label.short
        case .drop: "\(label.short) D"
        case .failure: "\(label.short) F"
        }
    }

    private func longText(_ set: SetEntry, _ label: SetLabel) -> String {
        switch set.kind {
        case .warmup, .working: label.spoken
        case .drop, .failure: "\(label.spoken), \(set.kind.title.lowercased())"
        }
    }

    private func weightField(_ set: SetEntry, label: SetLabel) -> some View {
        let name = switch loadKind {
        case .bodyweight: "added weight"
        case .assisted: "assistance"
        case .external, nil: "weight"
        }
        return field(
            "\(label.spoken) \(name)", WorkoutEditor.Field(setID: set.id, value: .weight),
            saved: .weight(set.weight, unit: editor.settings.unit, increment: editor.settings.weightIncrement))
    }

    private func resultField(_ set: SetEntry, label: SetLabel) -> some View {
        isTimed
            ? field("\(label.spoken) time", .init(setID: set.id, value: .duration), saved: .duration(set.duration))
            : field("\(label.spoken) reps", .init(setID: set.id, value: .reps), saved: .reps(set.reps))
    }

    private func field(_ label: String, _ field: WorkoutEditor.Field, saved: NumberEntry) -> some View {
        let isFocused = editor.pad?.field == field
        let entry = isFocused ? editor.pad?.entry ?? saved : saved
        return NumberField(label, text: entry.text, isFocused: isFocused, spokenValue: entry.spokenText) {
            editor.open(field)
        }
    }

    private func rpeMenu(_ set: SetEntry, label: SetLabel) -> some View {
        let usual = Array(stride(from: 6.0, through: 10, by: 0.5))
        // Keeps an unusual imported value selectable.
        let values = (usual + [set.rpe].compactMap(\.self).filter { !usual.contains($0) }).sorted()
        return Menu {
            Picker("RPE", selection: Binding { set.rpe } set: { rpe in editor.draft.updateSet(id: set.id) { $0.rpe = rpe } }) {
                Text("None").tag(Double?.none)
                ForEach(values, id: \.self) { Text(number($0)).tag(Double?.some($0)) }
            }
        } label: {
            Text(set.rpe.map(number) ?? "–")
                .font(.number(.title3))
                .foregroundStyle(set.rpe == nil ? Theme.textSecondary : Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Theme.field, in: .rect(cornerRadius: Theme.fieldRadius))
                .contentShape(.rect)
        }
        .accessibilityLabel("\(label.spoken) RPE")
        .accessibilityValue(set.rpe.map(number) ?? "None")
    }

    private func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }
}

// MARK: - Form pieces

private struct LabeledField<Content: View>: View {
    private let title: String
    private let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
            content
        }
    }
}

private struct DateRow: View {
    private let title: String
    @Binding private var selection: Date
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: String, selection: Binding<Date>) {
        self.title = title
        _selection = selection
    }

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.subheadline).foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
                DatePicker("\(title) date", selection: $selection, displayedComponents: .date).labelsHidden()
                DatePicker("\(title) time", selection: $selection, displayedComponents: .hourAndMinute).labelsHidden()
            }
        } else {
            DatePicker(title, selection: $selection).frame(minHeight: 44)
        }
    }
}

extension View {
    fileprivate func fieldBox() -> some View {
        padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(Theme.field, in: .rect(cornerRadius: Theme.fieldRadius))
    }
}

#Preview {
    let store = InMemoryStore(Fixtures.sampleContents)
    WorkoutEditorView(
        editor: WorkoutEditor(
            workout: store.snapshot.workouts[0], catalog: Dictionary(uniqueKeysWithValues: Fixtures.exercises.map { ($0.id, $0) }),
            appSettings: .defaults(for: .kg), workouts: store.workouts, exercises: store.exercises,
            settings: store.settings, now: { Fixtures.now }),
        exercises: store.exercises)
        .themed()
}
