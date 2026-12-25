import Domain
import Testing

@Test("Pounds survive storage in kilograms", arguments: [2.5, 45, 135, 227.5, 405])
func poundsRoundTrip(pounds: Double) {
    #expect(abs(Weight(pounds, .lb).value(in: .lb) - pounds) < 0.000_001)
}

@Test("Rounds to the plate increment in the user's unit")
func rounding() {
    #expect(Weight(81.3, .kg).rounded(toNearest: 2.5, in: .kg).isApproximatelyEqual(to: Weight(82.5, .kg)))
    #expect(Weight(100, .kg).rounded(toNearest: 5, in: .lb).isApproximatelyEqual(to: Weight(220, .lb)))
    #expect(Weight(81.3, .kg).rounded(toNearest: 0, in: .kg) == Weight(81.3, .kg))
}
