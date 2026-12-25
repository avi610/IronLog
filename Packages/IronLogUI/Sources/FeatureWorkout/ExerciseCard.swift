import DesignSystem
import Domain
import SwiftUI

/// One exercise, or a superset with its exercises in a single card.
struct ExerciseBlockCard: View {
    let model: WorkoutModel
    let block: ExerciseBlock
    @Binding var sheet: WorkoutSheet?
    @Binding var question: WorkoutQuestion?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let name = block.supersetName {
                Label("Superset \(name)", systemImage: "link")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(block.exercises) { performed in
                if performed.id != block.exercises.first?.id {
                    Theme.line.frame(height: 1).accessibilityHidden(true)
                }
                ExerciseSection(model: model, performed: performed, sheet: $sheet, question: $question)
                    .id(performed.id)
            }
        }
        .card()
        .accessibilityElement(children: .contain)
    }
}

private struct ExerciseSection: View {
    let model: WorkoutModel
    let performed: WorkoutExercise
    @Binding var sheet: WorkoutSheet?
    @Binding var question: WorkoutQuestion?

    @Environment(\.dynamicTypeSize) private var typeSize

    private var exercise: Exercise? { model.exercise(performed.exerciseID) }
    private var unit: WeightUnit { model.settings?.unit ?? .kg }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Text(model.name(of: performed.exerciseID))
                    .font(.title3.bold())
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                menu
            }
            if !performed.notes.isEmpty {
                Button { sheet = .exerciseNote(performed.id) } label: {
                    Text(performed.notes)
                        .font(.subheadline).foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Note: \(performed.notes)")
                .accessibilityHint("Edits the note")
            }
            if !typeSize.isAccessibilitySize, !performed.sets.isEmpty { columns }
            ForEach(Array(performed.sets.enumerated()), id: \.element.id) { index, set in
                SetRow(
                    model: model, exercise: exercise, set: set,
                    marker: SetText.marker(at: index, in: performed.sets),
                    spokenName: SetText.spokenName(at: index, in: performed.sets),
                    onDelete: { question = .deleteSet(set.id) }
                )
                .id(set.id)
            }
            Button { withAnimation(.snappy) { model.addSet(to: performed.id) } } label: {
                Label("Add set", systemImage: "plus")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .actionColor()
        }
    }

    private var columns: some View {
        HStack(spacing: SetRow.spacing) {
            Text("Set").frame(width: SetRow.markerWidth)
            Text("Previous").frame(maxWidth: .infinity, alignment: .leading)
            ForEach(WorkoutLayout.fields(for: exercise), id: \.self) { field in
                Text(SetText.column(field, for: exercise, unit: unit)).frame(width: SetRow.width(of: field))
            }
            Color.clear.frame(width: SetRow.checkWidth, height: 1)
        }
        .font(.caption)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(Theme.textSecondary)
        // Every field already says what it is.
        .accessibilityHidden(true)
    }

    // MARK: Menu

    private var menu: some View {
        Menu {
            Picker(selection: rest) {
                ForEach(restChoices, id: \.self) { Text(SetText.rest($0)).tag($0) }
            } label: {
                Label("Rest time", systemImage: "timer")
                Text(SetText.rest(performed.restSeconds))
            }
            .pickerStyle(.menu)
            Button(performed.notes.isEmpty ? "Add note" : "Edit note", systemImage: "note.text") {
                sheet = .exerciseNote(performed.id)
            }
            Button("Replace exercise", systemImage: "arrow.triangle.2.circlepath") { sheet = .replace(performed.id) }
            Section {
                if (model.session.state?.workout.exercises.count ?? 0) > 1 {
                    Button(performed.supersetGroup == nil ? "Superset with…" : "Edit superset", systemImage: "link") {
                        sheet = .superset(performed.id)
                    }
                }
                if performed.supersetGroup != nil {
                    Button("Leave superset", systemImage: "personalhotspot.slash") {
                        withAnimation(.snappy) { model.leaveSuperset(performed.id) }
                    }
                }
                Button("Move up", systemImage: "arrow.up") { withAnimation(.snappy) { model.move(performed.id, .up) } }
                    .disabled(!model.canMove(performed.id, .up))
                Button("Move down", systemImage: "arrow.down") { withAnimation(.snappy) { model.move(performed.id, .down) } }
                    .disabled(!model.canMove(performed.id, .down))
            }
            Button("Remove exercise", systemImage: "trash", role: .destructive) { question = .removeExercise(performed.id) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel("Options for \(model.name(of: performed.exerciseID))")
    }

    private var rest: Binding<Int> {
        Binding { performed.restSeconds } set: { model.session.setRest(seconds: $0, for: performed.id) }
    }

    /// Common times, plus whatever the routine or program asked for.
    private var restChoices: [Int] {
        Set([0, 30, 45, 60, 90, 120, 150, 180, 240, 300, performed.restSeconds]).sorted()
    }
}

struct SetRow: View {
    static let spacing: CGFloat = 6
    static let markerWidth: CGFloat = 44
    static let checkWidth: CGFloat = 44
    static func width(of field: SetField.Kind) -> CGFloat { field == .weight ? 72 : 60 }

    let model: WorkoutModel
    let exercise: Exercise?
    let set: SetEntry
    let marker: String
    let spokenName: String
    let onDelete: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var unit: WeightUnit { model.settings?.unit ?? .kg }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: Self.spacing) { menu; details; check }
                    HStack(alignment: .bottom, spacing: 12) {
                        ForEach(WorkoutLayout.fields(for: exercise), id: \.self) { field in
                            VStack(alignment: .leading, spacing: 0) {
                                Text(SetText.column(field, for: exercise, unit: unit))
                                    .font(.caption).foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1).minimumScaleFactor(0.5)
                                    .accessibilityHidden(true)
                                number(field)
                            }
                        }
                    }
                }
                .padding(.vertical, 8)
            } else {
                HStack(spacing: Self.spacing) {
                    menu
                    details
                    ForEach(WorkoutLayout.fields(for: exercise), id: \.self) { field in
                        number(field).frame(width: Self.width(of: field))
                    }
                    check
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: set.isCompleted) { _, isDone in isDone }
    }

    // MARK: Parts

    private var menu: some View {
        Menu {
            Picker("Kind", selection: kind) {
                ForEach(SetKind.allCases, id: \.self) { Text(SetText.name(of: $0)).tag($0) }
            }
            Picker(selection: rpe) {
                Text("None").tag(Double?.none)
                ForEach(Array(stride(from: 6.0, through: 10, by: 0.5)), id: \.self) { Text(SetText.rpe($0)).tag(Double?.some($0)) }
            } label: {
                Label("RPE", systemImage: "gauge.with.needle")
                Text(set.rpe.map(SetText.rpe) ?? "None")
            }
            .pickerStyle(.menu)
            Button("Delete set", systemImage: "trash", role: .destructive, action: onDelete)
        } label: {
            Text(marker)
                .font(.number(.body))
                .lineLimit(1)
                .foregroundStyle(Theme.textSecondary)
                .frame(minWidth: Self.markerWidth, minHeight: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel("\(spokenName) options")
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            let previous = SetText.previous(model.session.previous[set.id], exercise: exercise, unit: unit)
            Text(previous ?? "–")
                .font(.number(.subheadline, weight: .regular))
                .accessibilityLabel("Previous: \(previous ?? "none")")
            if let target = SetText.target(set.target) {
                Text(target).font(.caption).accessibilityLabel("Target: \(target)")
            }
            if let rpe = set.rpe { Text("RPE \(SetText.rpe(rpe))").font(.caption) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(Theme.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func number(_ kind: SetField.Kind) -> some View {
        let field = SetField(setID: set.id, kind: kind)
        let typing = model.pad?.field == field ? model.pad?.entry : nil
        let entry = typing ?? model.settings.map { SetText.entry(for: kind, in: set, settings: $0) }
        return NumberField(
            "\(spokenName) \(SetText.spokenColumn(kind, for: exercise))", text: entry?.text,
            isFocused: typing != nil, isCompleted: set.isCompleted, spokenValue: entry?.spokenText
        ) { model.focus(field) }
    }

    private var check: some View {
        Button { withAnimation(.snappy) { model.toggle(set.id) } } label: {
            Image(systemName: "checkmark")
                .font(.headline)
                .foregroundStyle(set.isCompleted ? Theme.onFill : Theme.textSecondary)
                .frame(minWidth: Self.checkWidth, minHeight: 44)
                .background(set.isCompleted ? Theme.done : Theme.field, in: .rect(cornerRadius: Theme.fieldRadius))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spokenName)
        .accessibilityValue(set.isCompleted ? "Done" : "Not done")
    }

    private var kind: Binding<SetKind> {
        Binding { set.kind } set: { new in model.session.updateSet(id: set.id) { $0.kind = new } }
    }

    private var rpe: Binding<Double?> {
        Binding { set.rpe } set: { new in model.session.updateSet(id: set.id) { $0.rpe = new } }
    }
}
