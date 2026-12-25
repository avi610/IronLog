import SwiftUI

/// A value in a set row. Tapping it should open `NumberPad`; it does not use the system keyboard.
/// Fills the width it is given and is at least 44 points tall. Long values shrink to fit.
public struct NumberField: View {
    private let label: String
    private let text: String?
    private let placeholder: String
    private let isFocused: Bool
    private let isCompleted: Bool
    private let spokenValue: String?
    private let onTap: () -> Void

    /// - Parameters:
    ///   - label: Read by VoiceOver, such as "Set 2 weight".
    ///   - text: `nil` when empty, which shows `placeholder`. While focused, pass `NumberEntry.text`.
    ///   - spokenValue: What VoiceOver reads instead of `text`, such as `NumberEntry.spokenText`.
    public init(
        _ label: String, text: String?, placeholder: String = "–", isFocused: Bool = false,
        isCompleted: Bool = false, spokenValue: String? = nil, onTap: @escaping () -> Void
    ) {
        self.label = label
        self.text = text
        self.placeholder = placeholder
        self.isFocused = isFocused
        self.isCompleted = isCompleted
        self.spokenValue = spokenValue
        self.onTap = onTap
    }

    public var body: some View {
        Button(action: onTap) {
            Text(text ?? placeholder)
                .font(.number(.title3))
                .foregroundStyle(text == nil ? Theme.textSecondary : Theme.text)
                .shrinkingToFit()
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isCompleted && !isFocused ? .clear : Theme.field, in: .rect(cornerRadius: Theme.fieldRadius))
                .overlay {
                    if isFocused {
                        RoundedRectangle(cornerRadius: Theme.fieldRadius).strokeBorder(Theme.accent, lineWidth: 2)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(text == nil ? "Empty" : spokenValue ?? text ?? "")
        .accessibilityHint("Opens the number pad")
        .accessibilityAddTraits(isFocused ? .isSelected : [])
    }
}

extension View {
    /// Shrinks one line of text to the available width but keeps its full-size height,
    /// so neighbours in a row stay the same height.
    func shrinkingToFit() -> some View {
        ZStack {
            Text(verbatim: "0").hidden()
            lineLimit(1).minimumScaleFactor(0.2)
        }
    }
}

#Preview {
    HStack {
        NumberField("Normal", text: "82.5") {}
        NumberField("Focused", text: "85", isFocused: true) {}
        NumberField("Empty", text: nil) {}
        NumberField("Completed", text: "102.25", isCompleted: true) {}
    }
    .padding()
    .screenContent()
    .themed()
}
