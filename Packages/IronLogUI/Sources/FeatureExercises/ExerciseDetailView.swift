import DesignSystem
import Domain
import ExercisePicker
import SwiftUI

struct ExerciseDetailView: View {
    private let id: UUID
    private let browser: ExerciseBrowser
    @State private var archiver: ExerciseArchiver
    @State private var isEditing = false
    @State private var isConfirmingRemoval = false
    @Environment(\.dismiss) private var dismiss

    init(id: UUID, browser: ExerciseBrowser) {
        self.id = id
        self.browser = browser
        _archiver = State(initialValue: ExerciseArchiver(repository: browser.repository))
    }

    var body: some View {
        let exercise = browser.exercise(id: id)
        Group {
            if let exercise { details(exercise) } else { Color.clear }
        }
        .screenContent()
        .navigationBarTitleDisplayMode(.inline)
        // Outside `screenContent`, whose text colour would replace the accent on their buttons.
        .toolbar {
            if let exercise {
                ToolbarItem(placement: .primaryAction) {
                    Button(exercise.isCustom ? "Edit" : "Edit notes") { isEditing = true }
                }
            }
        }
        .sheet(isPresented: $isEditing) {
            if let exercise {
                ExerciseFormView(
                    model: ExerciseFormModel(repository: browser.repository, catalog: browser.all, editing: exercise)
                ) { browser.insert($0) }
                .themed()
            }
        }
        // Removing an exercise that was never used deletes it.
        .onChange(of: exercise == nil) { _, isGone in if isGone { dismiss() } }
    }

    private func details(_ exercise: Exercise) -> some View {
        List {
            Group {
                VStack(alignment: .leading, spacing: 4) {
                    Text(exercise.name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(status(of: exercise)).font(.subheadline).foregroundStyle(Theme.textSecondary)
                }
                if let failure = archiver.failure {
                    ErrorBanner(failure.title, message: failure.message) { archiver.failure = nil }
                }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            Group {
                Section {
                    fact("Main muscle", exercise.primaryMuscle.displayName)
                    if !exercise.secondaryMuscles.isEmpty {
                        fact("Other muscles", exercise.secondaryMuscles.map(\.displayName).joined(separator: ", "))
                    }
                    fact("Equipment", exercise.equipment.displayName)
                    fact("Sets are measured in", exercise.metric.displayName)
                }
                Section("How weight counts") {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(exercise.loadKind.displayName)
                        Text(exercise.loadKind.explanation).font(.footnote).foregroundStyle(Theme.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                Section("Notes") {
                    if exercise.notes.isEmpty {
                        Text("No notes").foregroundStyle(Theme.textSecondary)
                    } else {
                        Text(exercise.notes)
                    }
                }
            }
            .listRowBackground(Theme.surface)

            archiveButton(exercise)
                .disabled(archiver.isWorking)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
    }

    private func status(of exercise: Exercise) -> String {
        let origin = exercise.isCustom ? "Custom exercise" : "Built-in exercise"
        return exercise.isArchived ? "\(origin) · Archived" : origin
    }

    private func fact(_ title: String, _ value: String) -> some View {
        LabeledContent { Text(value).foregroundStyle(Theme.textSecondary) } label: { Text(title) }
    }

    @ViewBuilder private func archiveButton(_ exercise: Exercise) -> some View {
        if exercise.isArchived {
            Button("Restore exercise") { Task { await archiver.restore(exercise) } }
                .buttonStyle(.secondary(.fullWidth))
        } else {
            Button(exercise.isCustom ? "Remove exercise" : "Archive exercise", role: .destructive) {
                isConfirmingRemoval = true
            }
            .buttonStyle(.secondary(.fullWidth))
            .confirmationDialog(
                exercise.isCustom ? "Remove “\(exercise.name)”?" : "Archive “\(exercise.name)”?",
                isPresented: $isConfirmingRemoval, titleVisibility: .visible
            ) {
                Button(exercise.isCustom ? "Remove" : "Archive", role: .destructive) {
                    Task { await archiver.remove(exercise) }
                }
            } message: {
                Text(
                    exercise.isCustom
                        ? "If a workout, routine or program uses it, it is archived: hidden from lists, with your history kept. You can restore it later. If nothing uses it, it is deleted for good."
                        : "It is hidden from lists. Your workouts and routines keep it, and you can restore it later.")
            }
        }
    }
}
