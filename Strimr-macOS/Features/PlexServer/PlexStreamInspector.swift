import SwiftUI

/// A stream from top to bottom: what the file holds, what the server does to it and what arrives.
struct PlexStreamInspector: View {
    let model: PlexDashboardViewModel
    let stream: PlexDashboardPlay
    let onOpen: (String) -> Void
    let onStop: (PlexDashboardPlay) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PlexInspectorHeader(
                    media: stream,
                    subtitle: stream.subtitle,
                    repository: model.repository,
                    onOpen: stream.canOpenDetail ? { onOpen(stream.ratingKey) } : nil,
                )
                part(.video, mode: .videoMode, output: .videoOutput, note: hardware)
                part(.audio, mode: .audioMode, output: .audioOutput)
                part(.subtitles, mode: .subtitleMode, output: nil)
                PlexInspectorSection(title: String(localized: "plex.dashboard.player")) {
                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
                        fact(
                            String(localized: "plex.dashboard.user"),
                            stream.userName ?? model.userName(stream.accountID),
                        )
                        fact(String(localized: "plex.dashboard.stop.device"), stream.player)
                        ForEach(
                            [PlexDashboardStreamField.app, .connection, .security, .address, .bandwidth],
                            id: \.self,
                        ) {
                            fact($0.title, stream.detail($0))
                        }
                    }
                }
            }
            .padding(16)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if stream.sessionID?.isEmpty == false {
                Button(role: .destructive) { onStop(stream) } label: {
                    Label("plex.dashboard.stop.title", systemImage: "stop.circle")
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .padding(16)
                .background(.bar)
            }
        }
    }

    @ViewBuilder private func part(
        _ source: PlexDashboardStreamField,
        mode: PlexDashboardStreamField,
        output: PlexDashboardStreamField?,
        note: String? = nil,
    ) -> some View {
        if let value = stream.detail(source) {
            PlexInspectorSection(title: source.title) {
                PlexStreamSteps(
                    source: value,
                    mode: stream.detail(mode),
                    note: note,
                    output: output.flatMap { stream.detail($0) },
                )
            }
        }
    }

    private var hardware: String? {
        let parts = [PlexDashboardStreamField.hardwareDecode, .hardwareEncode].compactMap { field in
            stream.detail(field).map { "\(field.title): \($0)" }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    @ViewBuilder private func fact(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            GridRow {
                Text(label).foregroundStyle(Color.plexQuiet)
                Text(value).textSelection(.enabled)
            }
        }
    }
}

extension PlexDashboardPlay {
    func detail(_ field: PlexDashboardStreamField) -> String? {
        streamDetails.first { $0.field == field }?.value
    }
}

private struct PlexStreamSteps: View {
    let source: String
    let mode: String?
    let note: String?
    /// Only a converted stream has its own output.
    let output: String?

    private var isConverted: Bool {
        output != nil || ["transcode", "burn"].contains { PlexDashboardFormatting.decision($0) == mode }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            step(source, isLast: mode == nil && output == nil) {
                Circle().strokeBorder(.secondary, lineWidth: 1.5).frame(width: 9, height: 9)
            }
            if let mode {
                step(mode, note: note, isLast: output == nil) {
                    Image(systemName: isConverted ? "arrow.triangle.2.circlepath" : "arrow.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isConverted ? Color.plexServer : .secondary)
                }
            }
            if let output {
                step(output, isLast: true) {
                    Circle().fill(.secondary).frame(width: 9, height: 9)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func step(
        _ text: String,
        note: String? = nil,
        isLast: Bool,
        @ViewBuilder marker: () -> some View,
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 2) {
                marker().frame(width: 16, height: 16)
                if !isLast {
                    Rectangle().fill(.quaternary).frame(width: 1.5).frame(maxHeight: .infinity)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(text)
                if let note {
                    Text(note).font(.subheadline).foregroundStyle(Color.plexQuiet)
                }
            }
            .padding(.bottom, isLast ? 0 : 10)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
