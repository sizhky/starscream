import Testing
@testable import CodexHaloCore

@Test func onePulseContainsOneSmoothPeak() {
    let values = HaloPulse.opacityValues()
    #expect(values.count == 61)
    #expect(abs(values.first! - 0.18) < 0.000_001)
    #expect(abs(values[30] - 1) < 0.000_001)
    #expect(abs(values.last! - 0.18) < 0.000_001)
    #expect(zip(values.prefix(30), values.dropFirst()).allSatisfy(<))
    #expect(zip(values.dropFirst(30).dropLast(), values.dropFirst(31)).allSatisfy(>))
}
