import Foundation

/// Schedules and stops the recordings of a program, for its page and for the Live TV player.
@MainActor
@Observable
final class LiveTVRecordingController {
    let store: LiveTVStore

    private(set) var isSubmitting = false
    var errorMessage: String?
    /// Kept per program, so the options of a program stay open after the next one comes on the air.
    private var templates: [LiveTVProgramIdentity: DVRRecordingTemplate] = [:]

    init(store: LiveTVStore) {
        self.store = store
    }

    var canManageRecordings: Bool {
        store.dvr?.canManageRecordings == true
    }

    func template(for program: LiveTVProgram) -> DVRRecordingTemplate? {
        templates[program.identity]
    }

    func actions(for program: LiveTVProgram?) -> [LiveTVRecordingAction] {
        LiveTVRecordingActions.available(
            for: program,
            canManage: canManageRecordings,
            template: program.flatMap(template(for:)),
        )
    }

    func loadTemplate(for program: LiveTVProgram) async {
        guard !program.isScheduledForRecording, template(for: program) == nil,
              let dvr = store.dvr, dvr.canManageRecordings else { return }
        do {
            let template = try await dvr.recordingTemplate(for: program)
            guard !Task.isCancelled else { return }
            templates[program.identity] = template
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return }
            LiveTVErrorReporting.capture(error)
        }
    }

    @discardableResult
    func record(_ program: LiveTVProgram, series: Bool) async -> Bool {
        await submit {
            try await self.store.record(program, series: series)
        } reportsError: { error in
            (error as? JellyfinAPIError) != .recordingConflict
        }
    }

    @discardableResult
    func stop(_ action: LiveTVRecordingAction) async -> Bool {
        await submit {
            switch action {
            case let .stopRecording(id): try await self.store.cancelRecording(id: id)
            case let .stopSeries(id): try await self.store.deleteRule(id: id)
            case .record, .recordSeries, .options: break
            }
        }
    }

    private func submit(
        _ operation: () async throws -> Void,
        reportsError: (Error) -> Bool = { _ in true },
    ) async -> Bool {
        // Taps start a Task each, so a quick second tap gets here before the buttons are disabled.
        guard !isSubmitting else { return false }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await operation()
            return true
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return false }
            if reportsError(error) {
                LiveTVErrorReporting.capture(error)
            }
            errorMessage = error.localizedDescription
            return false
        }
    }
}
