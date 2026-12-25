import Foundation

public struct PlateLoad: Sendable, Hashable {
    /// Plates for one side of the bar, heaviest first.
    public var perSide: [Weight]
    /// Weight missing from the whole bar (both sides) because no plates can make it up. Zero when exact.
    public var remainder: Weight
    /// The total is lighter than the bar alone. There are then no plates and no remainder.
    public var isBelowBar: Bool

    public var isExact: Bool { !isBelowBar && remainder.kilograms == 0 }

    public init(perSide: [Weight], remainder: Weight = Weight(kilograms: 0), isBelowBar: Bool = false) {
        self.perSide = perSide
        self.remainder = remainder
        self.isBelowBar = isBelowBar
    }
}

public enum PlateCalculator {
    /// More than any bar holds. Keeps a mistyped weight from producing thousands of plates.
    private static let maximumPerSide = 500.0

    /// Loads as much of `total` as possible without going over, using any number of each available plate.
    /// Among equally close loads, it picks the one with the heaviest plates first, as people load a bar.
    public static func plates(for total: Weight, bar: Weight, available: [Weight]) -> PlateLoad {
        let plateWeight = total.kilograms - bar.kilograms
        guard plateWeight.isFinite, plateWeight > -Weight.tolerance else {
            return PlateLoad(perSide: [], isBelowBar: true)
        }

        let side = plateWeight / 2
        let sizes = Set(available)
            .filter { $0.kilograms.isFinite && $0.kilograms > Weight.tolerance }
            .sorted(by: >)
        var search = PlateSearch(sizes: sizes, goal: min(side, maximumPerSide))
        search.run()

        let missing = side - search.bestPlates.reduce(0) { $0 + $1.kilograms }
        return PlateLoad(
            perSide: search.bestPlates,
            remainder: Weight(kilograms: missing < Weight.tolerance ? 0 : missing * 2))
    }
}

/// Taking the heaviest plate that fits can miss an exact load: 30 from 20s and 15s is 15 + 15.
/// So this tries heaviest first, then backs up, visiting each amount left once per plate size.
private struct PlateSearch {
    private struct Visit: Hashable {
        var index: Int
        var grams: Int
    }

    let sizes: [Weight]
    let goal: Double
    private(set) var bestPlates: [Weight] = []
    private var bestLeft: Double
    private var chosen: [Weight] = []
    private var visited: Set<Visit> = []

    init(sizes: [Weight], goal: Double) {
        self.sizes = sizes
        self.goal = goal
        bestLeft = goal
    }

    mutating func run() {
        _ = visit(index: 0, left: goal)
    }

    /// Returns true once an exact load is found.
    private mutating func visit(index: Int, left: Double) -> Bool {
        if left < bestLeft - Weight.tolerance {
            bestLeft = left
            bestPlates = chosen
        }
        if left < Weight.tolerance { return true }
        guard index < sizes.count,
              visited.insert(Visit(index: index, grams: Int((left * 1_000).rounded()))).inserted
        else { return false }

        let plate = sizes[index]
        // The tolerance keeps pound plates, which are not exact in kilograms, from just missing.
        let most = Int((left + Weight.tolerance) / plate.kilograms)
        chosen.append(contentsOf: repeatElement(plate, count: most))
        for count in stride(from: most, through: 0, by: -1) {
            if visit(index: index + 1, left: left - Double(count) * plate.kilograms) { return true }
            if count > 0 { chosen.removeLast() }
        }
        return false
    }
}
