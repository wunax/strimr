import Foundation

/// Speed of one transfer, averaged over the last few seconds so it stays readable.
struct DownloadSpeedMeter {
    static let window: Duration = .seconds(5)
    private static let sampleInterval: Duration = .seconds(1)

    private struct Sample {
        var instant: ContinuousClock.Instant
        var bytes: Int64
    }

    private var samples: [Sample] = []

    /// Returns the new speed in bytes per second, or nil when there is nothing new to show.
    mutating func record(totalBytes: Int64, at instant: ContinuousClock.Instant) -> Int64? {
        let sample = Sample(instant: instant, bytes: totalBytes)
        guard let last = samples.last else {
            samples = [sample]
            return nil
        }
        let elapsed = last.instant.duration(to: instant)
        // A long gap (stall, suspended app) or a transfer starting over would skew the average.
        guard elapsed <= Self.window, totalBytes >= last.bytes else {
            samples = [sample]
            return nil
        }
        guard elapsed >= Self.sampleInterval else { return nil }

        samples.append(sample)
        samples.removeAll { $0.instant.duration(to: instant) > Self.window }
        guard let first = samples.first, first.instant < instant else { return nil }
        return Int64(Double(totalBytes - first.bytes) / (first.instant.duration(to: instant) / .seconds(1)))
    }
}
