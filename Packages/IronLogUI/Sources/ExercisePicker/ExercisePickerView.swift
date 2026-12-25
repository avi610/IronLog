import DesignSystem
import Domain
import SwiftUI
import TestSupport

/// Searches the catalog and returns the chosen exercises in the order they were tapped.
/// Present it as a sheet. It dismisses itself after `onPick`, or when cancelled.
public struct ExercisePickerView: View {
    public enum Selection: Sendable { case single, multiple }

    @State private var model: ExercisePickerModel
    @State private var isCreating = false
    @State private var isReviewing = false
    @Environment(\.dismiss) private var dismiss

    public init(exercises: any ExerciseRepository, selection: Selection, onPick: @escaping ([UUID]) -> Void) {
        _model = State(initialValue: ExercisePickerModel(exercises: exercises, selection: selection, onPick: onPick))
    }

    private var browser: ExerciseBrowser { model.browser }

    public var body: some View {
        @Bindable var browser = model.browser
        NavigationStack {
            results
                .safeAreaBar(edge: .top, spacing: 0) { ExerciseFilterBar(browser: browser) }
                .safeAreaInset(edge: .bottom, spacing: 0) { if !model.chosen.isEmpty { selectionBar } }
                .screenContent()
                .navigationTitle(model.selection == .single ? "Choose exercise" : "Add exercises")
                .navigationBarTitleDisplayMode(.inline)
                .searchable(
                    text: $browser.query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Name, muscle or equipment")
                .autocorrectionDisabled()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .primaryAction) {
                        Button("New exercise", systemImage: "plus") { isCreating = true }
                    }
                }
        }
        // Swiping down by accident should not lose a selection.
        .interactiveDismissDisabled(!model.chosen.isEmpty)
        .task { await browser.observe() }
        .onChange(of: model.isFinished) { if model.isFinished { dismiss() } }
        .sheet(isPresented: $isCreating) {
            ExerciseFormView(
                model: ExerciseFormModel(
                    repository: browser.repository, catalog: browser.all, name: browser.suggestedName,
                    muscle: browser.muscle, equipment: browser.equipment)
            ) { model.created($0) }
            .themed()
        }
        .sheet(isPresented: $isReviewing) { ChosenExercisesView(model: model).themed() }
    }

    @ViewBuilder private var results: some View {
        switch browser.content {
        case .loading:
            Color.clear
        case .empty:
            EmptyState(
                "No exercises", message: "Create one to get started.", systemImage: "dumbbell",
                actionTitle: "Create exercise") { isCreating = true }
        case .noMatches where browser.filtersHideMatches || !browser.isSearching:
            EmptyState(
                "No results", message: "Nothing matches with these filters.", systemImage: "magnifyingglass",
                actionTitle: "Clear filters") { browser.clearFilters() }
        case .noMatches:
            EmptyState(
                "No results", message: noMatchesMessage, systemImage: "magnifyingglass", actionTitle: createTitle
            ) { isCreating = true }
        case .sections(let sections):
            List {
                ExerciseSections(sections) { row($0) }
                if browser.isSearching {
                    Button(createTitle, systemImage: "plus") { isCreating = true }
                        .actionColor()
                        .listRowBackground(Theme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private var createTitle: String {
        browser.isSearching ? "Create “\(browser.suggestedName)”" : "Create exercise"
    }

    private var noMatchesMessage: String {
        browser.hiddenArchivedCount > 0
            ? "An archived exercise matches. You can restore it from the Exercises tab."
            : "Check the spelling, or create it as a new exercise."
    }

    private func row(_ exercise: Exercise) -> some View {
        let isChosen = model.isChosen(exercise.id)
        return Button { model.tap(exercise.id) } label: {
            HStack(spacing: 12) {
                ExerciseRow(exercise)
                if model.selection == .multiple {
                    Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(isChosen ? Theme.accent : Theme.textSecondary)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var selectionBar: some View {
        let count = model.chosen.count
        return HStack(spacing: 8) {
            Button("Review") { isReviewing = true }
                .buttonStyle(.secondary(.fullWidth))
                .barTextSize()
                .accessibilityLabel("Review \(count) chosen")
            Button(count == 1 ? "Add 1 exercise" : "Add \(count) exercises") { model.confirm() }
                .buttonStyle(.primary)
                .barTextSize()
        }
        .padding(.horizontal, Theme.spacing)
        .padding(.vertical, 8)
        .background(Theme.background)
    }
}

/// What has been chosen so far, in the order it will be added.
private struct ChosenExercisesView: View {
    let model: ExercisePickerModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(model.chosen) { exercise in
                HStack(spacing: 12) {
                    ExerciseRow(exercise)
                    Button { model.remove(exercise.id) } label: {
                        Image(systemName: "minus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Theme.destructive)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(exercise.name)")
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .screenContent()
            .navigationTitle("\(model.chosen.count) chosen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onChange(of: model.chosen.isEmpty) { _, isEmpty in if isEmpty { dismiss() } }
    }
}

#Preview("Multiple") {
    ExercisePickerView(exercises: InMemoryStore(Fixtures.sampleContents).exercises, selection: .multiple) { _ in }
        .themed()
}

#Preview("Single") {
    ExercisePickerView(exercises: InMemoryStore(Fixtures.sampleContents).exercises, selection: .single) { _ in }
        .themed()
}
