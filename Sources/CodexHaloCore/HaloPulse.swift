import Foundation

public enum HaloPulse {
    public static func opacityValues(
        sampleCount: Int = 60,
        minimum: Double = 0.18
    ) -> [Double] {
        precondition(sampleCount >= 2)
        return (0...sampleCount).map { sample in
            let progress = Double(sample) / Double(sampleCount)
            let sine = (1 - cos(2 * Double.pi * progress)) / 2
            return minimum + ((1 - minimum) * sine)
        }
    }
}
