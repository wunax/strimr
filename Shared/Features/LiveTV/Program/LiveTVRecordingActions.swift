import Foundation

enum LiveTVRecordingAction: Hashable {
    case record
    case recordSeries
    case options
    case stopRecording(String)
    case stopSeries(String)

    var isStop: Bool {
        switch self {
        case .stopRecording, .stopSeries: true
        case .record, .recordSeries, .options: false
        }
    }
}

enum LiveTVRecordingActions {
    /// A program already scheduled can only be stopped; scheduling waits for the server's template.
    static func available(
        for program: LiveTVProgram?,
        canManage: Bool,
        template: DVRRecordingTemplate?,
    ) -> [LiveTVRecordingAction] {
        guard canManage, let program else { return [] }
        var actions: [LiveTVRecordingAction] = []
        if let recordingID = program.recordingID {
            actions.append(.stopRecording(recordingID))
        }
        if let ruleID = program.seriesRecordingID {
            actions.append(.stopSeries(ruleID))
        }
        if !program.isScheduledForRecording, let template {
            if template.supportsSingle {
                actions.append(.record)
            }
            if template.supportsSeries {
                actions.append(.recordSeries)
            }
            actions.append(.options)
        }
        return actions
    }
}
