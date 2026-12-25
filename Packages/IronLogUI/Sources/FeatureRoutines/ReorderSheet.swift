import DesignSystem
import SwiftUI

struct ReorderItem: Identifiable {
    let id: UUID
    let title: String
    var detail: String?
}

/// A list with drag handles.
struct ReorderList: View {
    let items: [ReorderItem]
    let onMove: (IndexSet, Int) -> Void

    var body: some View {
        List {
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.headline)
                    if let detail = item.detail {
                        Text(detail).font(.subheadline).foregroundStyle(Theme.textSecondary)
                    }
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
                .listRowBackground(Theme.surface)
                .listRowSeparatorTint(Theme.line)
            }
            .onMove(perform: onMove)
        }
        .scrollContentBackground(.hidden)
        .environment(\.editMode, .constant(.active))
    }
}

/// Changes the order of routines. Stays open if saving fails.
struct RoutineReorderSheet: View {
    @State private var items: [ReorderItem]
    @State private var isSaving = false
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss
    private let onSave: ([UUID]) async throws -> Void

    init(items: [ReorderItem], onSave: @escaping ([UUID]) async throws -> Void) {
        _items = State(initialValue: items)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            ReorderList(items: items) { items.move(fromOffsets: $0, toOffset: $1) }
                .disabled(isSaving)
                .safeAreaInset(edge: .top) {
                    if let errorMessage {
                        ErrorBanner(
                            "Couldn't save the order", message: errorMessage, actionTitle: "Try again", action: save,
                            onDismiss: { self.errorMessage = nil })
                            .padding(.horizontal, Theme.spacing)
                    }
                }
                .screenContent()
                .navigationTitle("Reorder routines")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(isSaving) }
                }
        }
        .interactiveDismissDisabled(isSaving)
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        errorMessage = nil
        Task {
            do {
                try await onSave(items.map(\.id))
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}
