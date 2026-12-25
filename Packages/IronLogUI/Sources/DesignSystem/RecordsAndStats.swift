import Domain
import SwiftUI

/// Marks a personal record with an icon and words, so it does not rely on colour.
public struct RecordBadge: View {
    private let text: String

    public init(_ text: String = "New record") { self.text = text }

    public init(_ kind: PersonalRecord.Kind) { self.init(kind.title) }

    public var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "trophy.fill").accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(Theme.record)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Theme.field, in: .rect(cornerRadius: 13))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Personal record: \(text)")
    }
}

extension PersonalRecord.Kind {
    public var title: String {
        switch self {
        case .heaviestWeight: "Heaviest weight"
        case .estimatedOneRepMax: "Best one-rep max"
        case .mostRepsAtWeight: "Most reps"
        case .leastAssistance: "Least assistance"
        case .longestDuration: "Longest time"
        }
    }
}

/// One number with its name. Put several in an `AdaptiveStack`.
public struct StatTile: View {
    private let title: String
    private let value: String
    private let detail: String?

    public init(_ title: String, value: String, detail: String? = nil) {
        self.title = title
        self.value = value
        self.detail = detail
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(Theme.textSecondary)
            Text(value).font(.number(.title2, weight: .bold)).foregroundStyle(Theme.text)
                .lineLimit(1).minimumScaleFactor(0.4)
            if let detail { Text(detail).font(.caption).foregroundStyle(Theme.textSecondary) }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .card()
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    VStack(alignment: .leading) {
        RecordBadge()
        ForEach(PersonalRecord.Kind.allCases, id: \.self) { RecordBadge($0) }
        AdaptiveStack {
            StatTile("Volume", value: "12,430 kg", detail: "This week")
            StatTile("Sessions", value: "3")
        }
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding()
    .screenContent()
    .themed()
}
