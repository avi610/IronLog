import Domain
import Foundation

/// What `NumberPad` edits: the text typed so far and the value it stands for.
/// The first key after creation replaces the old value, as typing over selected text does.
public struct NumberEntry: Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        case weight(WeightUnit)
        case reps
        /// Typed as minutes and seconds: 1, 3, 0 gives 1:30.
        case duration
    }

    public let kind: Kind
    /// How far the − and + buttons move, in the shown unit or in seconds.
    public let step: Double
    public let decimalSeparator: String

    /// Digits with "." for weights; for durations, up to three minute digits then two for seconds.
    private var typed: String
    /// The exact starting value, kept until the user changes something, so that opening the pad never rounds it.
    private let original: Double?
    private var isUntouched = true
    private var replacesOnInput = true

    private init(kind: Kind, original: Double?, typed: String, step: Double, locale: Locale) {
        self.kind = kind
        self.original = original
        self.typed = typed
        self.step = step
        decimalSeparator = locale.decimalSeparator ?? "."
    }

    // MARK: Creating

    /// `increment` is `AppSettings.weightIncrement`.
    public static func weight(
        _ weight: Weight?, unit: WeightUnit, increment: Double, locale: Locale = .current
    ) -> NumberEntry {
        NumberEntry(
            kind: .weight(unit), original: weight?.kilograms, typed: decimalText(weight?.value(in: unit)),
            step: increment, locale: locale)
    }

    public static func reps(_ reps: Int?) -> NumberEntry {
        NumberEntry(kind: .reps, original: reps.map(Double.init), typed: reps.map(String.init) ?? "", step: 1, locale: .current)
    }

    public static func duration(_ seconds: TimeInterval?, step: TimeInterval = 5) -> NumberEntry {
        NumberEntry(kind: .duration, original: seconds, typed: durationDigits(seconds), step: step, locale: .current)
    }

    // MARK: Reading

    public var isEmpty: Bool { typed.isEmpty }
    public var allowsDecimal: Bool { if case .weight = kind { true } else { false } }

    /// What to show in the field, such as "82.5" or "1:30". `nil` when empty.
    public var text: String? {
        guard !typed.isEmpty else { return nil }
        switch kind {
        case .weight: return typed.replacing(".", with: decimalSeparator)
        case .reps: return typed
        case .duration:
            let digits = String(repeating: "0", count: max(0, 3 - typed.count)) + typed
            return "\(digits.dropLast(2)):\(digits.suffix(2))"
        }
    }

    /// `nil` when empty or when this is not a weight.
    public var weight: Weight? {
        guard case .weight(let unit) = kind else { return nil }
        if isUntouched { return original.map(Weight.init(kilograms:)) }
        return number.map { Weight($0, unit) }
    }

    /// `nil` when empty or when these are not reps.
    public var reps: Int? {
        guard kind == .reps else { return nil }
        return number.map { Int($0) }
    }

    /// Seconds. `nil` when empty or when this is not a duration.
    public var duration: TimeInterval? {
        guard kind == .duration else { return nil }
        return isUntouched ? original : number
    }

    /// For VoiceOver: "82.5 kilograms", "5 reps", "1 minute, 30 seconds" or "Empty".
    public var spokenText: String {
        guard let text, let number else { return "Empty" }
        switch kind {
        case .weight(let unit): return "\(text) \(unit == .kg ? "kilograms" : "pounds")"
        case .reps: return number == 1 ? "1 rep" : "\(text) reps"
        case .duration: return Duration.seconds(number).formatted(.units(allowed: [.minutes, .seconds], width: .wide))
        }
    }

    // MARK: Editing

    /// Adds a digit from 0 to 9. Ignored when the number is already as long as allowed.
    public mutating func insert(digit: Int) {
        guard (0...9).contains(digit) else { return }
        var next = replacesOnInput ? "" : typed
        next = next == "0" ? "\(digit)" : next + "\(digit)"
        guard isAllowed(next) else { return }
        change(to: next)
    }

    public mutating func insertDecimalSeparator() {
        guard allowsDecimal else { return }
        let next = replacesOnInput || typed.isEmpty ? "0" : typed
        guard !next.contains(".") else { return }
        change(to: next + ".")
    }

    /// Removes the last digit or the decimal separator.
    public mutating func deleteLast() {
        guard !typed.isEmpty else { return }
        change(to: String(typed.dropLast()))
    }

    public mutating func clear() { change(to: "") }

    public mutating func increase() { move(by: step) }
    /// Stops at zero.
    public mutating func decrease() { move(by: -step) }

    // MARK: Rules

    private var number: Double? {
        guard !typed.isEmpty else { return nil }
        guard kind == .duration else { return Double(typed) }
        return (Double(typed.dropLast(2)) ?? 0) * 60 + (Double(typed.suffix(2)) ?? 0)
    }

    private var maximum: Double {
        switch kind {
        case .weight: 9999.99
        case .reps: 999
        case .duration: 999 * 60 + 59
        }
    }

    private func isAllowed(_ text: String) -> Bool {
        switch kind {
        case .weight:
            let parts = text.split(separator: ".", omittingEmptySubsequences: false)
            return parts[0].count <= 4 && (parts.count < 2 || parts[1].count <= 2)
        case .reps: return text.count <= 3
        case .duration: return text.count <= 5
        }
    }

    private mutating func change(to text: String) {
        typed = text
        isUntouched = false
        replacesOnInput = false
    }

    private mutating func move(by amount: Double) {
        // Nothing to lower yet. Raising an empty field starts from zero.
        guard number != nil || amount > 0 else { return }
        let value = min(maximum, max(0, (number ?? 0) + amount))
        change(to: kind == .duration ? Self.durationDigits(value) : Self.decimalText(value))
        // A digit typed after stepping starts a new number.
        replacesOnInput = true
    }

    /// At most two decimals, always with ".".
    private static func decimalText(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "" }
        return value.formatted(
            .number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }

    private static func durationDigits(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds.isFinite else { return "" }
        let total = Int(min(999 * 60 + 59, max(0, seconds)).rounded())
        let (minutes, rest) = total.quotientAndRemainder(dividingBy: 60)
        return minutes == 0 ? "\(rest)" : "\(minutes)" + (rest < 10 ? "0" : "") + "\(rest)"
    }
}
