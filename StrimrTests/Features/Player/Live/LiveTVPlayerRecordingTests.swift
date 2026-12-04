import Foundation
@testable import Strimr
import Testing

struct LiveTVPlayerRecordingTests {
    private func state(
        recordingID: String? = nil,
        seriesRecordingID: String? = nil,
        status: DVRRecordingStatus? = nil,
    ) -> LiveTVPlayerRecordingState {
        let program = LiveTVProgram(
            id: "p",
            channelID: "1",
            channelIdentity: LiveTVChannelIdentity(providerID: "1", lineupID: nil, dvrID: nil),
            title: "Program",
            seriesTitle: nil,
            summary: nil,
            startDate: .distantPast,
            endDate: .distantFuture,
            thumbPath: nil,
            artPath: nil,
            seasonNumber: nil,
            episodeNumber: nil,
            isLive: false,
            isPremiere: false,
            recordingID: recordingID,
            seriesRecordingID: seriesRecordingID,
            recordingStatus: status,
            providerGUID: nil,
        )
        return LiveTVPlayerRecordingState(program: program, actions: [], isSubmitting: false)
    }

    @Test func `an airing with its own recording on the air is recording`() {
        #expect(state(status: .recording).isRecording)
        #expect(state(recordingID: "r", status: .scheduled).isRecording)
        #expect(state(recordingID: "r").isRecording)
    }

    @Test func `a series rule alone does not mean this airing is recorded`() {
        #expect(!state(seriesRecordingID: "rule").isRecording)
    }

    @Test func `a failed, cancelled or finished recording is not recording`() {
        #expect(!state(recordingID: "r", status: .error).isRecording)
        #expect(!state(recordingID: "r", status: .cancelled).isRecording)
        #expect(!state(recordingID: "r", status: .completed).isRecording)
        #expect(!state(recordingID: "r", status: .unknown).isRecording)
    }
}
