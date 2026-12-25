import DesignSystem
import SwiftUI

/// The next program session.
struct SessionCard: View {
    let content: SessionCardContent
    let onStart: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(content.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(content.context).font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            VStack(alignment: .leading, spacing: typeSize.isAccessibilitySize ? 16 : 10) {
                ForEach(content.rows) { row in
                    exercise(row)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(row.spokenText)
                }
            }
            Button("Start workout", action: onStart).buttonStyle(.primary)
        }
        .card()
    }

    @ViewBuilder private func exercise(_ row: SessionCardContent.Row) -> some View {
        if let summary = row.summary {
            line(Text(row.name), detail: summary, weight: row.groups.first?.weight)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(row.name)
                ForEach(row.groups, id: \.label) { group in
                    line(
                        Text(group.label).foregroundStyle(Theme.textSecondary),
                        detail: group.reps.map { $0 == "1" ? "1 rep" : "\($0) reps" } ?? "", weight: group.weight)
                }
                .padding(.leading, 12)
            }
        }
    }

    @ViewBuilder private func line(_ title: Text, detail: String, weight: String?) -> some View {
        let numbers = Group {
            Text(detail).font(.number(.body, weight: .regular)).foregroundStyle(Theme.textSecondary)
            Text(weight ?? "").font(.number(.body))
        }
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                title
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { numbers }
                    VStack(alignment: .leading) { numbers }
                }
            }
        } else {
            HStack(alignment: .firstTextBaseline) {
                title
                Spacer()
                Text(detail).font(.number(.body, weight: .regular)).foregroundStyle(Theme.textSecondary).fixedSize()
                Text(weight ?? "").font(.number(.body)).fixedSize().frame(minWidth: 76, alignment: .trailing)
            }
        }
    }
}
