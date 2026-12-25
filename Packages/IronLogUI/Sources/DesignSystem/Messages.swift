import SwiftUI

/// Fills a screen or section that has nothing to show yet. Scrolls when the text is too large to fit.
public struct EmptyState: View {
    private let title: String
    private let message: String
    private let systemImage: String
    private let action: (title: String, perform: () -> Void)?

    public init(_ title: String, message: String, systemImage: String) {
        self.title = title
        self.message = message
        self.systemImage = systemImage
        action = nil
    }

    public init(
        _ title: String, message: String, systemImage: String, actionTitle: String, action: @escaping () -> Void
    ) {
        self.title = title
        self.message = message
        self.systemImage = systemImage
        self.action = (actionTitle, action)
    }

    public var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var content: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.largeTitle).foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(title).font(.title3.bold()).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Text(message).font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            if let action {
                Button(action.title, action: action.perform)
                    .buttonStyle(PrimaryButtonStyle(fillsWidth: false))
                    .padding(.top, 8)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}

/// A problem the user should know about, with an optional way to fix or hide it.
public struct ErrorBanner: View {
    private let title: String
    private let message: String?
    private let action: (title: String, perform: () -> Void)?
    private let onDismiss: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(_ title: String, message: String? = nil, onDismiss: (() -> Void)? = nil) {
        self.title = title
        self.message = message
        self.onDismiss = onDismiss
        action = nil
    }

    public init(
        _ title: String, message: String? = nil, actionTitle: String, action: @escaping () -> Void,
        onDismiss: (() -> Void)? = nil
    ) {
        self.title = title
        self.message = message
        self.onDismiss = onDismiss
        self.action = (actionTitle, action)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if typeSize.isAccessibilitySize {
                // Gives large text the full width.
                HStack { icon; Spacer(); dismissButton }
                words
            } else {
                HStack(alignment: .top, spacing: 12) { icon; words; dismissButton }
            }
            if let action { Button(action.title, action: action.perform).buttonStyle(.secondary) }
        }
        .padding(Theme.spacing)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.cardRadius))
        .overlay { RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.destructive) }
    }

    private var icon: some View {
        Image(systemName: "exclamationmark.triangle.fill")
            .foregroundStyle(Theme.destructive).accessibilityHidden(true)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline).foregroundStyle(Theme.text)
            if let message { Text(message).font(.subheadline).foregroundStyle(Theme.textSecondary) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(["Problem", title, message].compactMap(\.self).joined(separator: ". "))
    }

    @ViewBuilder private var dismissButton: some View {
        if let onDismiss {
            // The frame is part of the label so that all of it can be tapped.
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
            // Lines the icon up with the title while keeping the 44-point target.
            .padding(typeSize.isAccessibilitySize ? 0 : -12)
        }
    }
}

#Preview("Empty state") {
    EmptyState(
        "No workouts yet", message: "Finished workouts appear here.", systemImage: "clock",
        actionTitle: "Start workout") {}
        .screenContent()
        .themed()
}

#Preview("Error banner") {
    VStack {
        ErrorBanner(
            "Backups are off", message: "The backup folder can't be found.", actionTitle: "Choose folder", action: {},
            onDismiss: {})
        ErrorBanner("Couldn't save the workout")
    }
    .padding()
    .screenContent()
    .themed()
}
