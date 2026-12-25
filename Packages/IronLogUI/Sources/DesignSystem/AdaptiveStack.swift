import SwiftUI

/// A row that becomes a column at accessibility text sizes, where side-by-side text would break mid-word.
/// Use it for groups of buttons or `StatTile`s.
public struct AdaptiveStack<Content: View>: View {
    private let spacing: CGFloat
    private let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(spacing: CGFloat = 8, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing)) : AnyLayout(HStackLayout(spacing: spacing))
        layout { content }
    }
}

#Preview {
    AdaptiveStack {
        Button("+15 s") {}.buttonStyle(.secondary)
        Button("Skip") {}.buttonStyle(.secondary)
    }
    .screenContent()
    .themed()
}
