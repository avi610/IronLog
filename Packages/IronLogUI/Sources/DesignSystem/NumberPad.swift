import Domain
import SwiftUI

/// A large keypad for weight, reps or duration. Place it at the bottom of the screen in `safeAreaInset`.
///
/// Give it a new `NumberEntry` whenever another field gets focus, and read the value back in
/// `onChange(of: entry)`. Leave out `onNext` on the last field.
public struct NumberPad: View {
    @Binding private var entry: NumberEntry
    private let onNext: (() -> Void)?
    private let onDone: () -> Void

    @ScaledMetric(relativeTo: .title2) private var scaledKeyHeight: CGFloat = 48
    private var keyHeight: CGFloat { min(max(scaledKeyHeight, 46), 64) }
    private let spacing: CGFloat = 8

    public init(entry: Binding<NumberEntry>, onNext: (() -> Void)? = nil, onDone: @escaping () -> Void) {
        _entry = entry
        self.onNext = onNext
        self.onDone = onDone
    }

    public var body: some View {
        VStack(spacing: spacing) {
            HStack(spacing: spacing) {
                Button { press { $0.decrease() } } label: { short("−\(stepText)") }
                    .accessibilityLabel("Decrease by \(spokenStep)")
                    .buttonRepeatBehavior(.enabled)
                Button { press { $0.clear() } } label: { short("Clear") }
                    .disabled(entry.isEmpty)
                Button { press { $0.increase() } } label: { short("+\(stepText)") }
                    .accessibilityLabel("Increase by \(spokenStep)")
                    .buttonRepeatBehavior(.enabled)
            }
            .buttonStyle(.secondary(.fullWidth))

            ForEach([1, 4, 7], id: \.self) { first in
                HStack(spacing: spacing) {
                    ForEach(first..<first + 3, id: \.self) { digit($0) }
                }
            }
            HStack(spacing: spacing) {
                if entry.allowsDecimal {
                    Button { press { $0.insertDecimalSeparator() } } label: { Text(entry.decimalSeparator) }
                        .accessibilityLabel("Decimal point")
                } else {
                    Color.clear.frame(height: keyHeight).accessibilityHidden(true)
                }
                digit(0)
                Button { press { $0.deleteLast() } } label: { Image(systemName: "delete.left") }
                    .accessibilityLabel("Delete")
                    .buttonRepeatBehavior(.enabled)
            }

            HStack(spacing: spacing) {
                if let onNext {
                    Button(action: onNext) { short("Next") }.buttonStyle(.secondary(.fullWidth))
                }
                Button(action: onDone) { short("Done") }.buttonStyle(.primary)
            }
        }
        .buttonStyle(KeyStyle(height: keyHeight))
        .padding(12)
        .background(Theme.surface, ignoresSafeAreaEdges: [.bottom, .horizontal])
        .overlay(alignment: .top) { Theme.line.frame(height: 1) }
        .sensoryFeedback(.selection, trigger: entry)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Number pad")
    }

    private func digit(_ digit: Int) -> some View {
        Button { press { $0.insert(digit: digit) } } label: { Text("\(digit)") }
    }

    /// Shrinks rather than wraps, because these keys share a row.
    private func short(_ text: String) -> some View {
        Text(text).shrinkingToFit()
    }

    private func press(_ edit: (inout NumberEntry) -> Void) {
        edit(&entry)
        AccessibilityNotification.Announcement(entry.spokenText).post()
    }

    private var stepText: String {
        let number = entry.step.formatted(.number.precision(.fractionLength(0...2)))
        return entry.kind == .duration ? "\(number) s" : number
    }

    private var spokenStep: String {
        switch entry.kind {
        case .weight(let unit): "\(stepText) \(unit == .kg ? "kilograms" : "pounds")"
        case .reps: stepText
        case .duration: "\(entry.step.formatted()) seconds"
        }
    }
}

private struct KeyStyle: ButtonStyle {
    let height: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.number(.title2))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(configuration.isPressed ? Theme.line : Theme.field, in: .rect(cornerRadius: Theme.fieldRadius))
            .contentShape(.rect)
    }
}

#Preview("Weight") {
    @Previewable @State var entry = NumberEntry.weight(Weight(82.5, .kg), unit: .kg, increment: 2.5)
    VStack {
        Spacer()
        Text(entry.text ?? "–").font(.number(.largeTitle))
        NumberPad(entry: $entry, onNext: {}, onDone: {})
    }
    .screenContent()
    .themed()
}

#Preview("Duration") {
    @Previewable @State var entry = NumberEntry.duration(90)
    VStack {
        Spacer()
        Text(entry.text ?? "–").font(.number(.largeTitle))
        NumberPad(entry: $entry, onDone: {})
    }
    .screenContent()
    .themed()
}
