import SwiftUI

/// "● REC" beside the live badge while the program on screen is being recorded.
struct LiveTVRecordingBadge: View {
    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(.recordingIndicator)
                .frame(width: 8, height: 8)
            Text("livetv.player.rec")
                .textCase(.uppercase)
        }
        .playerBadgeStyle()
        .accessibilityLabel(Text("livetv.recording.status.recording"))
    }
}

/// The program on screen and what the player can do about its recording.
struct LiveTVPlayerRecordingState {
    let program: LiveTVProgram
    let actions: [LiveTVRecordingAction]
    let isSubmitting: Bool

    /// A scheduled airing that is on the air is being recorded, even if the server still reports it as scheduled. A
    /// series rule alone is not enough: it can skip this airing, such as a rerun when it records new episodes only.
    var isRecording: Bool {
        switch program.recordingStatus {
        case .recording: true
        case .scheduled, nil: program.recordingID != nil
        case .completed, .cancelled, .error, .unknown: false
        }
    }
}

extension PlayerViewModel {
    var liveRecordingState: LiveTVPlayerRecordingState? {
        guard let program = liveRecordingProgram else { return nil }
        return LiveTVPlayerRecordingState(
            program: program,
            actions: liveRecording?.actions(for: program) ?? [],
            isSubmitting: liveRecording?.isSubmitting ?? false,
        )
    }
}

#if !os(tvOS)
    /// Records the program on screen with a tap; a long press offers the series and the options.
    struct LiveTVPlayerRecordButton: View {
        let state: LiveTVPlayerRecordingState
        let onAction: (LiveTVRecordingAction) -> Void

        private var actions: [LiveTVRecordingAction] {
            state.actions
        }

        var body: some View {
            let stopActions = actions.filter(\.isStop)
            Group {
                if !stopActions.isEmpty {
                    Menu {
                        menuItems(stopActions)
                    } label: {
                        Label("livetv.stopRecord", systemImage: "record.circle.fill")
                            .foregroundStyle(.recordingIndicator)
                    }
                } else if actions.contains(.record) {
                    Menu {
                        menuItems(actions.filter { $0 != .record })
                    } label: {
                        Label("livetv.record", systemImage: "record.circle")
                    } primaryAction: {
                        onAction(.record)
                    }
                } else if !actions.isEmpty {
                    Menu {
                        menuItems(actions)
                    } label: {
                        Label("livetv.record", systemImage: "record.circle")
                    }
                }
            }
            .menuIndicator(.hidden)
            .disabled(state.isSubmitting)
        }

        private func menuItems(_ actions: [LiveTVRecordingAction]) -> some View {
            ForEach(actions, id: \.self) { action in
                switch action {
                case .record:
                    Button("livetv.record", systemImage: "record.circle") { onAction(action) }
                case .recordSeries:
                    Button("livetv.recordSeries", systemImage: "square.stack") { onAction(action) }
                case .options:
                    Button("livetv.recording.options", systemImage: "slider.horizontal.3") { onAction(action) }
                case .stopRecording:
                    Button("livetv.stopRecord", systemImage: "stop.circle", role: .destructive) { onAction(action) }
                case .stopSeries:
                    Button("livetv.recording.stopSeries", systemImage: "stop.circle", role: .destructive) {
                        onAction(action)
                    }
                }
            }
        }
    }
#endif

extension PlayerMenus {
    static func record(
        actions: [LiveTVRecordingAction],
        isSubmitting: Bool,
        onAction: @escaping (LiveTVRecordingAction) -> Void,
    ) -> [PlayerMenuSection] {
        let options = actions.map { action -> PlayerMenuOption in
            let (title, systemImage): (String, String) = switch action {
            case .record: (String(localized: "livetv.record"), "record.circle")
            case .recordSeries: (String(localized: "livetv.recordSeries"), "square.stack")
            case .options: (String(localized: "livetv.recording.options"), "slider.horizontal.3")
            case .stopRecording: (String(localized: "livetv.stopRecord"), "stop.circle")
            case .stopSeries: (String(localized: "livetv.recording.stopSeries"), "stop.circle")
            }
            return PlayerMenuOption(
                id: "recording.\(action)",
                title: title,
                systemImage: systemImage,
                isDisabled: isSubmitting,
                kind: .action,
                perform: { onAction(action) },
            )
        }
        return [PlayerMenuSection(id: "recording", options: options)]
    }
}

extension View {
    /// Carries out what the player's record control asks for: scheduling with feedback, the options and the
    /// confirmation before a stop, which outlive the controls when they hide.
    func liveTVRecordingFlow(
        viewModel: PlayerViewModel,
        request: Binding<LiveTVRecordingAction?>,
        optionsProgram: Binding<LiveTVProgram?>,
        onFeedback: @escaping (_ message: String, _ systemImage: String) -> Void,
    ) -> some View {
        modifier(LiveTVRecordingFlowModifier(
            viewModel: viewModel,
            request: request,
            optionsProgram: optionsProgram,
            onFeedback: onFeedback,
        ))
    }
}

private struct LiveTVRecordingFlowModifier: ViewModifier {
    let viewModel: PlayerViewModel
    @Binding var request: LiveTVRecordingAction?
    @Binding var optionsProgram: LiveTVProgram?
    let onFeedback: (String, String) -> Void

    @State private var pendingStop: LiveTVRecordingAction?

    private struct TemplateKey: Hashable {
        let program: LiveTVProgramIdentity
        let isScheduled: Bool
    }

    func body(content: Content) -> some View {
        let program = viewModel.liveRecordingProgram
        content
            .task(id: program.map { TemplateKey(program: $0.identity, isScheduled: $0.isScheduledForRecording) }) {
                guard let program, let recording = viewModel.liveRecording else { return }
                await recording.loadTemplate(for: program)
            }
            .onChange(of: request) { _, action in
                guard let action else { return }
                request = nil
                handle(action)
            }
            .confirmationDialog(
                pendingStop.map(confirmationTitle) ?? "livetv.recording.cancel.confirm",
                isPresented: Binding(
                    get: { pendingStop != nil },
                    set: {
                        if !$0 {
                            pendingStop = nil
                        }
                    },
                ),
                titleVisibility: .visible,
            ) {
                if let pendingStop {
                    Button(stopTitle(pendingStop), role: .destructive) { stop(pendingStop) }
                }
            } message: {
                if let program {
                    Text(program.showTitle)
                }
            }
            .taskPresentation(item: $optionsProgram, style: .compactModal) { program in
                if let recording = viewModel.liveRecording, let template = recording.template(for: program) {
                    LiveTVRecordOptionsView(program: program, template: template, store: recording.store)
                }
            }
    }

    private func handle(_ action: LiveTVRecordingAction) {
        guard let program = viewModel.liveRecordingProgram else { return }
        switch action {
        case .record, .recordSeries:
            record(program, series: action == .recordSeries)
        case .options:
            optionsProgram = program
        case .stopRecording, .stopSeries:
            pendingStop = action
        }
    }

    private func record(_ program: LiveTVProgram, series: Bool) {
        guard let recording = viewModel.liveRecording else { return }
        Task {
            if await recording.record(program, series: series) {
                let message = program.startDate < Date()
                    ? String(localized: "livetv.player.recordingStartedFromNow \(program.showTitle)")
                    : String(localized: "livetv.player.recordingStarted \(program.showTitle)")
                onFeedback(message, "record.circle")
            } else if let error = recording.errorMessage {
                onFeedback(error, "exclamationmark.triangle")
            }
        }
    }

    private func stop(_ action: LiveTVRecordingAction) {
        pendingStop = nil
        guard let recording = viewModel.liveRecording else { return }
        Task {
            if await recording.stop(action) {
                onFeedback(String(localized: "livetv.player.recordingStopped"), "stop.circle")
            } else if let error = recording.errorMessage {
                onFeedback(error, "exclamationmark.triangle")
            }
        }
    }

    private func confirmationTitle(_ action: LiveTVRecordingAction) -> LocalizedStringKey {
        if case .stopSeries = action {
            return "livetv.recording.stopSeries.confirm"
        }
        return "livetv.recording.cancel.confirm"
    }

    private func stopTitle(_ action: LiveTVRecordingAction) -> LocalizedStringKey {
        if case .stopSeries = action {
            return "livetv.recording.stopSeries"
        }
        return "livetv.recording.cancel"
    }
}
