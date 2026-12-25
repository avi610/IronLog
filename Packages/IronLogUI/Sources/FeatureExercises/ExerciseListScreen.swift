import DesignSystem
import Domain
import ExercisePicker
import SwiftUI
import TestSupport

/// Browse, create, edit and archive exercises.
public struct ExerciseListScreen: View {
    @State private var browser: ExerciseBrowser
    @State private var path: [UUID] = []
    @State private var isCreating = false

    public init(exercises: any ExerciseRepository) {
        _browser = State(initialValue: ExerciseBrowser(repository: exercises, grouping: .muscle))
    }

    public var body: some View {
        NavigationStack(path: $path) {
            results
                .safeAreaBar(edge: .top, spacing: 0) { ExerciseFilterBar(browser: browser) }
                .screenContent()
                .navigationTitle("Exercises")
                .searchable(
                    text: $browser.query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Name, muscle or equipment")
                .autocorrectionDisabled()
                .toolbar {
                    ToolbarItem(placement: .secondaryAction) { displayOptions }
                    ToolbarItem(placement: .primaryAction) {
                        Button("New exercise", systemImage: "plus") { isCreating = true }
                    }
                }
                .navigationDestination(for: UUID.self) { ExerciseDetailView(id: $0, browser: browser) }
        }
        .task { await browser.observe() }
        .sheet(isPresented: $isCreating) {
            ExerciseFormView(
                model: ExerciseFormModel(
                    repository: browser.repository, catalog: browser.all, name: browser.suggestedName,
                    muscle: browser.muscle, equipment: browser.equipment)
            ) { browser.insert($0) }
            .themed()
        }
    }

    @ViewBuilder private var displayOptions: some View {
        Picker("Group by", selection: $browser.grouping) {
            Text("By muscle").tag(ExerciseBrowser.Grouping.muscle)
            Text("A to Z").tag(ExerciseBrowser.Grouping.alphabetical)
        }
        .pickerStyle(.inline)
        Toggle("Show archived", isOn: $browser.showsArchived)
    }

    @ViewBuilder private var results: some View {
        switch browser.content {
        case .loading:
            Color.clear
        case .empty where browser.hiddenArchivedCount > 0:
            EmptyState(
                "Everything is archived", message: "Show archived exercises to restore some.", systemImage: "archivebox",
                actionTitle: "Show archived") { browser.showsArchived = true }
        case .empty:
            EmptyState(
                "No exercises", message: "Create one to get started.", systemImage: "dumbbell",
                actionTitle: "Create exercise") { isCreating = true }
        case .noMatches where browser.hiddenArchivedCount > 0:
            EmptyState(
                "Only archived exercises match", message: "They are hidden from this list.", systemImage: "archivebox",
                actionTitle: "Show archived") { browser.showsArchived = true }
        case .noMatches where browser.filtersHideMatches || !browser.isSearching:
            EmptyState(
                "No results", message: "Nothing matches with these filters.", systemImage: "magnifyingglass",
                actionTitle: "Clear filters") { browser.clearFilters() }
        case .noMatches:
            EmptyState(
                "No results", message: "Check the spelling, or create it as a new exercise.",
                systemImage: "magnifyingglass", actionTitle: "Create “\(browser.suggestedName)”") { isCreating = true }
        case .sections(let sections):
            List {
                ExerciseSections(sections) { exercise in
                    NavigationLink(value: exercise.id) { ExerciseRow(exercise) }
                }
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
    }
}

#Preview {
    ExerciseListScreen(exercises: InMemoryStore(Fixtures.sampleContents).exercises).themed()
}
