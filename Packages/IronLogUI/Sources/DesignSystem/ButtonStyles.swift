import SwiftUI

// Every fill and text pair below has at least 4.5:1 contrast, including pressed and disabled.
// Check the ratio before changing one: blue text on `Theme.field`, for example, is only 4.3:1.

/// The main action on a screen: a solid fill. Red when the button's role is `.destructive`.
public struct PrimaryButtonStyle: ButtonStyle {
    private let fillsWidth: Bool

    public init(fillsWidth: Bool = true) { self.fillsWidth = fillsWidth }

    public func makeBody(configuration: Configuration) -> some View {
        PrimaryButtonBody(configuration: configuration, fillsWidth: fillsWidth)
    }
}

/// Every other action: coloured text on a dark, outlined fill. Works on `Theme.background` and `Theme.surface`.
public struct SecondaryButtonStyle: ButtonStyle {
    public enum Shape: Sendable {
        /// Sized to its label.
        case capsule
        /// As wide as its container.
        case fullWidth
        /// For a single icon. Give the button a text label and use `.labelStyle(.iconOnly)`.
        case circle
    }

    private let shape: Shape

    public init(_ shape: Shape = .capsule) { self.shape = shape }

    public func makeBody(configuration: Configuration) -> some View {
        SecondaryButtonBody(configuration: configuration, shape: shape)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    public static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    public static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
    public static func secondary(_ shape: SecondaryButtonStyle.Shape) -> SecondaryButtonStyle { SecondaryButtonStyle(shape) }
}

private struct PrimaryButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let fillsWidth: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? Theme.onFill : Theme.textSecondary)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 50)
            .background(fill, in: .rect(cornerRadius: 25))
            .contentShape(.rect(cornerRadius: 25))
    }

    private var fill: Color {
        guard isEnabled else { return Theme.field }
        if configuration.role == .destructive {
            return configuration.isPressed ? Theme.destructivePressed : Theme.destructive
        }
        return configuration.isPressed ? Theme.accentPressed : Theme.accent
    }
}

private struct SecondaryButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let shape: SecondaryButtonStyle.Shape
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        switch shape {
        case .capsule: label(minWidth: 44).decorated(fill, border, in: .rect(cornerRadius: 22))
        case .fullWidth: label(minWidth: 44, maxWidth: .infinity, minHeight: 50).decorated(fill, border, in: .rect(cornerRadius: 25))
        case .circle:
            configuration.label
                .font(.body.weight(.semibold))
                .foregroundStyle(textColor)
                .padding(10)
                .frame(minWidth: 44, minHeight: 44)
                .aspectRatio(1, contentMode: .fit)
                .decorated(fill, border, in: .circle)
        }
    }

    private func label(minWidth: CGFloat, maxWidth: CGFloat? = nil, minHeight: CGFloat = 44) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(textColor)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minWidth: minWidth, maxWidth: maxWidth, minHeight: minHeight)
    }

    private var textColor: Color {
        guard isEnabled else { return Theme.textSecondary }
        if configuration.isPressed { return Theme.text }
        return configuration.role == .destructive ? Theme.destructive : Theme.accent
    }

    private var fill: Color { isEnabled && configuration.isPressed ? Theme.field : Theme.background }

    private var border: Color {
        guard isEnabled else { return Theme.line }
        return configuration.role == .destructive ? Theme.destructive : Theme.accent
    }
}

extension View {
    fileprivate func decorated(_ fill: Color, _ border: Color, in shape: some InsettableShape) -> some View {
        background(fill, in: shape).overlay { shape.strokeBorder(border) }.contentShape(shape)
    }
}

#Preview {
    ScrollView {
        VStack(spacing: 16) {
            Button("Start workout") {}.buttonStyle(.primary)
            Button("Discard workout", role: .destructive) {}.buttonStyle(.primary)
            Button("Finish") {}.buttonStyle(.primary).disabled(true)
            AdaptiveStack {
                Button("+15 s") {}.buttonStyle(.secondary)
                Button("Skip") {}.buttonStyle(.secondary)
                Button("Skip") {}.buttonStyle(.secondary).disabled(true)
                Button("Start", systemImage: "play.fill") {}.labelStyle(.iconOnly).buttonStyle(.secondary(.circle))
            }
            Button("Add exercise", systemImage: "plus") {}.buttonStyle(.secondary(.fullWidth))
            Button("Delete", role: .destructive) {}.buttonStyle(.secondary)
        }
        .padding()
    }
    .screenContent()
    .themed()
}
