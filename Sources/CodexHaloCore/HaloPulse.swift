import Foundation

public enum HaloPulse {
    /// Opacity samples for one pulse: rise, hold at full, fall.
    ///
    /// `holdFraction` is the share of the cycle spent at full opacity. The two
    /// ramps split the rest. Each ramp is a raised cosine, whose slope is zero
    /// at the peak, so the hold joins the ramps without a visible corner.
    public static func opacityValues(
        sampleCount: Int = 60,
        minimum: Double = 0.18,
        holdFraction: Double = 0.34
    ) -> [Double] {
        precondition(sampleCount >= 2)
        precondition(holdFraction >= 0 && holdFraction < 1)
        let rampSpan = (1 - holdFraction) / 2
        return (0...sampleCount).map { sample in
            let progress = Double(sample) / Double(sampleCount)
            let phase: Double
            if progress < rampSpan {
                phase = (progress / rampSpan) / 2
            } else if progress < rampSpan + holdFraction {
                phase = 0.5
            } else {
                phase = 0.5 + ((progress - rampSpan - holdFraction) / rampSpan) / 2
            }
            let sine = (1 - cos(2 * Double.pi * phase)) / 2
            return minimum + ((1 - minimum) * sine)
        }
    }

    /// Opacity samples for the slow build-up of an unanswered halo: smoothstep
    /// from `minimum` to full, so it starts and ends with zero slope.
    public static func rampValues(
        sampleCount: Int = 60,
        minimum: Double = 0.15
    ) -> [Double] {
        precondition(sampleCount >= 2)
        return (0...sampleCount).map { sample in
            let t = Double(sample) / Double(sampleCount)
            return minimum + ((1 - minimum) * t * t * (3 - 2 * t))
        }
    }
}
