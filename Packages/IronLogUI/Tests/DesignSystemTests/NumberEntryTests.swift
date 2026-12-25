import Domain
import Foundation
import Testing

@testable import DesignSystem  // DesignSystem in the app

@Suite struct NumberEntryTests {
    private let english = Locale(identifier: "en_US")

    private func weight(_ value: Double?, _ unit: WeightUnit = .kg, step: Double = 2.5, locale: Locale? = nil) -> NumberEntry {
        .weight(value.map { Weight($0, unit) }, unit: unit, increment: step, locale: locale ?? english)
    }

    private func type(_ keys: String, into start: NumberEntry) -> NumberEntry {
        var entry = start
        for key in keys {
            switch key {
            case ".": entry.insertDecimalSeparator()
            case "<": entry.deleteLast()
            case "c": entry.clear()
            case "+": entry.increase()
            case "-": entry.decrease()
            default: entry.insert(digit: Int(String(key))!)
            }
        }
        return entry
    }

    @Test("Weight typing", arguments: [
        ("8", "8"), ("85", "85"), ("82.5", "82.5"), (".5", "0.5"), ("05", "5"), ("00", "0"), ("0.05", "0.05"),
        ("1.2.5", "1.25"), ("1.255", "1.25"), ("12345", "1234"), ("1234.56", "1234.56"), ("8.", "8."),
        ("<", "82."), ("<<<", "8"), ("+", "85"), ("--", "77.5"), ("+7", "7"), ("+<", "8"),
    ])
    func weightTyping(keys: String, expected: String) {
        #expect(type(keys, into: weight(82.5)).text == expected)
    }

    @Test("Clearing and deleting everything leave nothing")
    func empty() {
        for keys in ["c", "<<<<", "5<", "c<"] {
            let entry = type(keys, into: weight(82.5))
            #expect(entry.text == nil && entry.weight == nil && entry.isEmpty && entry.spokenText == "Empty")
        }
    }

    @Test("Stepping an empty field, and stopping at the limits")
    func stepLimits() {
        #expect(type("+", into: weight(nil)).weight == Weight(2.5, .kg))
        #expect(type("-", into: weight(nil)).weight == nil)
        #expect(type("-", into: weight(1)).weight == Weight(0, .kg))
        #expect(type("+", into: weight(9999)).text == "9999.99")
        #expect(type("+", into: .reps(999)).reps == 999)
        #expect(type("-", into: .reps(0)).reps == 0)
    }

    @Test("Repeated steps do not collect rounding errors")
    func stepRounding() {
        var entry = weight(0, step: 0.1)
        for _ in 0..<100 { entry.increase() }
        #expect(entry.text == "10")
    }

    @Test("An untouched value is returned exactly")
    func untouched() {
        let exact = Weight(kilograms: 101.23456)
        let entry = NumberEntry.weight(exact, unit: .lb, increment: 5, locale: english)
        #expect(entry.text == "223.18")
        #expect(entry.weight == exact)
        #expect(NumberEntry.duration(61.4).duration == 61.4)
    }

    @Test("Pounds convert to kilograms")
    func pounds() {
        #expect(type("225", into: weight(nil, .lb)).weight == Weight(225, .lb))
    }

    @Test("The user's decimal separator is shown")
    func separator() {
        let german = Locale(identifier: "de_DE")
        #expect(weight(82.5, locale: german).text == "82,5")
        let entry = type("1.5", into: weight(nil, locale: german))
        #expect(entry.text == "1,5" && entry.weight == Weight(1.5, .kg))
    }

    @Test("Reps are whole numbers")
    func reps() {
        #expect(type("1.2", into: .reps(5)).reps == 12)
        #expect(type("1234", into: .reps(5)).reps == 123)
        #expect(!NumberEntry.reps(5).allowsDecimal)
        #expect(NumberEntry.reps(5).weight == nil && NumberEntry.reps(5).duration == nil)
        #expect(NumberEntry.reps(1).spokenText == "1 rep")
    }

    @Test("Durations fill from the right", arguments: [
        ("5", "0:05", 5.0), ("45", "0:45", 45), ("90", "0:90", 90), ("130", "1:30", 90), ("1000", "10:00", 600),
        ("0130", "1:30", 90), ("123456", "123:45", 7_425), ("+", "1:05", 65), ("-", "0:55", 55), ("130<", "0:13", 13),
    ])
    func duration(keys: String, text: String, seconds: TimeInterval) {
        let entry = type(keys, into: .duration(60))
        #expect(entry.text == text)
        #expect(entry.duration == seconds)
    }

    @Test("Existing durations")
    func existingDurations() {
        #expect(NumberEntry.duration(60).text == "1:00")
        #expect(NumberEntry.duration(3_725).text == "62:05")
        #expect(NumberEntry.duration(nil).text == nil)
        #expect(NumberEntry.duration(90).spokenText == "1 minute, 30 seconds")
    }
}
