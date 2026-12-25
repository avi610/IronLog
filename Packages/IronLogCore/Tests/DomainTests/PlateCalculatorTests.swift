import Domain
import Testing

@Suite("Plate calculator")
struct PlateCalculatorTests {
    private let kg = AppSettings.defaults(for: .kg)
    private let lb = AppSettings.defaults(for: .lb)

    private func load(_ total: Double, _ settings: AppSettings) -> PlateLoad {
        PlateCalculator.plates(for: Weight(total, settings.unit), bar: settings.barWeight, available: settings.plates)
    }

    @Test("Kilogram loads", arguments: [
        (20.0, []), (60, [20]), (100, [25, 15]), (142.5, [25, 25, 10, 1.25]), (220, [25, 25, 25, 25]),
    ] as [(Double, [Double])])
    func kilograms(total: Double, plates: [Double]) {
        let result = load(total, kg)
        #expect(result.perSide == plates.map { Weight($0, .kg) })
        #expect(result.isExact)
    }

    @Test("Pound loads are exact despite conversion", arguments: [
        (45.0, []), (135, [45]), (185, [45, 25]), (227.5, [45, 45]), (230, [45, 45, 2.5]),
        (405, [45, 45, 45, 45]), (585, [45, 45, 45, 45, 45, 45]),
    ] as [(Double, [Double])])
    func pounds(total: Double, plates: [Double]) {
        let result = load(total, lb)
        #expect(result.perSide == plates.map { Weight($0, .lb) })
        #expect(result.isExact == (total != 227.5))
    }

    @Test("Every 5 lb step up to 1,000 lb loads exactly")
    func everyPoundStep() {
        for total in stride(from: 45.0, through: 1_000, by: 5) {
            let result = load(total, lb)
            #expect(result.isExact)
            let loaded = result.perSide.reduce(0) { $0 + $1.value(in: .lb) } * 2 + 45
            #expect(abs(loaded - total) < 0.000_1)
        }
    }

    @Test("The remainder covers both sides")
    func remainder() {
        let result = load(61, kg)
        #expect(result.perSide == [Weight(20, .kg)])
        #expect(result.remainder.isApproximatelyEqual(to: Weight(1, .kg)))
        #expect(!result.isExact)
        #expect(!result.isBelowBar)
    }

    @Test("Below the bar: no plates, and says so")
    func belowBar() {
        let result = load(15, kg)
        #expect(result.isBelowBar)
        #expect(result.perSide.isEmpty)
        #expect(!result.isExact)
        #expect(!load(20, kg).isBelowBar)
    }

    @Test("Finds a load that taking the heaviest plate first would miss")
    func backtracks() {
        let plates = [15.0, 20].map { Weight($0, .kg) }
        let exact = PlateCalculator.plates(for: Weight(80, .kg), bar: Weight(20, .kg), available: plates)
        #expect(exact.perSide == [Weight(15, .kg), Weight(15, .kg)])
        #expect(exact.isExact)
        // 32 a side: 15 + 15 leaves 2, closer than 20 leaving 12.
        let close = PlateCalculator.plates(for: Weight(84, .kg), bar: Weight(20, .kg), available: plates)
        #expect(close.perSide == [Weight(15, .kg), Weight(15, .kg)])
        #expect(close.remainder.isApproximatelyEqual(to: Weight(4, .kg)))
    }

    @Test("Odd input is safe")
    func oddInput() {
        let bar = Weight(20, .kg)
        #expect(PlateCalculator.plates(for: Weight(60, .kg), bar: bar, available: []).remainder == Weight(40, .kg))
        let zeroPlate = PlateCalculator.plates(for: Weight(60, .kg), bar: bar, available: [Weight(0, .kg), Weight(-5, .kg)])
        #expect(zeroPlate.perSide.isEmpty)
        #expect(PlateCalculator.plates(for: Weight(kilograms: .nan), bar: bar, available: kg.plates).perSide.isEmpty)
        let huge = load(1_000_000, kg)
        #expect(huge.perSide.count == 20)
        #expect(huge.remainder.isApproximatelyEqual(to: Weight(998_980, .kg)))
    }
}
