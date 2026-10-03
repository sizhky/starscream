import Testing
@testable import CodexHaloCore

@Test func onePulseRisesHoldsAndFalls() {
    let values = HaloPulse.opacityValues()
    #expect(values.count == 61)
    #expect(abs(values.first! - 0.18) < 0.000_001)
    #expect(abs(values[30] - 1) < 0.000_001)
    #expect(abs(values.last! - 0.18) < 0.000_001)

    let peak = values.enumerated().filter { abs($0.element - 1) < 0.000_001 }.map(\.offset)
    #expect(peak.count >= 19)
    #expect(peak == Array(peak.first!...peak.last!))

    let rise = values[0...peak.first!]
    let fall = values[peak.last!...]
    #expect(zip(rise, rise.dropFirst()).allSatisfy(<))
    #expect(zip(fall, fall.dropFirst()).allSatisfy(>))
}

@Test func zeroHoldKeepsASinglePeak() {
    let values = HaloPulse.opacityValues(holdFraction: 0)
    #expect(values.filter { abs($0 - 1) < 0.000_001 }.count == 1)
}

@Test func rampClimbsFromMinimumToFull() {
    let values = HaloPulse.rampValues()
    #expect(abs(values.first! - 0.15) < 0.000_001)
    #expect(abs(values.last! - 1) < 0.000_001)
    #expect(zip(values, values.dropFirst()).allSatisfy(<))
}
