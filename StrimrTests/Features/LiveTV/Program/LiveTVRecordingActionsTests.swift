import Foundation
@testable import Strimr
import Testing

struct LiveTVRecordingActionsTests {
    private func program(recordingID: String? = nil, seriesRecordingID: String? = nil) -> LiveTVProgram {
        LiveTVProgram(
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
            recordingStatus: nil,
            providerGUID: nil,
        )
    }

    private func template(single: Bool = true, series: Bool = true) -> DVRRecordingTemplate {
        let mode = DVRRecordingModeTemplate(options: [], defaultLibraryID: nil)
        return DVRRecordingTemplate(
            programID: "p",
            single: single ? mode : nil,
            series: series ? mode : nil,
            preferredMode: nil,
            libraries: [],
        )
    }

    @Test func `nothing is offered without a DVR the user can manage or without a program`() {
        #expect(LiveTVRecordingActions.available(for: program(), canManage: false, template: template()).isEmpty)
        #expect(LiveTVRecordingActions.available(for: nil, canManage: true, template: template()).isEmpty)
    }

    @Test func `a free program can be recorded alone, as a series or with options`() {
        let actions = LiveTVRecordingActions.available(for: program(), canManage: true, template: template())

        #expect(actions == [.record, .recordSeries, .options])
    }

    @Test func `a program without series recording only offers the single recording and its options`() {
        let actions = LiveTVRecordingActions.available(
            for: program(),
            canManage: true,
            template: template(series: false),
        )

        #expect(actions == [.record, .options])
    }

    @Test func `a free program offers nothing until the server template is loaded`() {
        #expect(LiveTVRecordingActions.available(for: program(), canManage: true, template: nil).isEmpty)
    }

    @Test func `a scheduled program can only be stopped, even before the template is loaded`() {
        let single = LiveTVRecordingActions.available(
            for: program(recordingID: "r"),
            canManage: true,
            template: template(),
        )
        let series = LiveTVRecordingActions.available(
            for: program(seriesRecordingID: "s"),
            canManage: true,
            template: nil,
        )
        let both = LiveTVRecordingActions.available(
            for: program(recordingID: "r", seriesRecordingID: "s"),
            canManage: true,
            template: template(),
        )

        #expect(single == [.stopRecording("r")])
        #expect(series == [.stopSeries("s")])
        #expect(both == [.stopRecording("r"), .stopSeries("s")])
    }
}
