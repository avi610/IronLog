import Testing
import Domain

@Test("Raw values are stable, because they are written to saved files")
func rawValuesAreStable() {
    #expect(WeightUnit.kg.rawValue == "kg")
    #expect(WeightUnit.lb.rawValue == "lb")
}
