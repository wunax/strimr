@testable import Strimr
import Testing

struct DownloadSpeedMeterTests {
    private let start = ContinuousClock.now

    private func speeds(_ samples: [(seconds: Double, bytes: Int64)]) -> [Int64?] {
        var meter = DownloadSpeedMeter()
        return samples.map { meter.record(totalBytes: $0.bytes, at: start + .seconds($0.seconds)) }
    }

    @Test func `the bytes already there when measuring starts are left out`() {
        #expect(speeds([(0, 5000), (1, 6000)]) == [nil, 1000])
    }

    @Test func `the speed updates at most once per second`() {
        #expect(speeds([(0, 0), (0.5, 500), (1, 1000), (1.5, 1500), (2, 2000)]) == [nil, nil, 1000, nil, 1000])
    }

    @Test func `the speed is averaged over the last seconds only`() {
        let result = speeds([(0, 0), (1, 10000), (2, 10000), (3, 10000), (4, 10000), (5, 10000), (6, 10000)])

        #expect(result[5] == 2000)
        #expect(result[6] == 0)
    }

    @Test func `a long gap starts the measure over`() {
        #expect(speeds([(0, 0), (1, 1000), (60, 900_000), (61, 902_000)]) == [nil, 1000, nil, 2000])
    }

    @Test func `a transfer starting over never gives a negative speed`() {
        #expect(speeds([(0, 0), (1, 1000), (2, 100), (3, 600)]) == [nil, 1000, nil, 500])
    }
}
