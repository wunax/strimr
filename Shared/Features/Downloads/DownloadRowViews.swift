import SwiftUI

struct DownloadsStorageSummaryView: View {
    let summary: DownloadStorageSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("downloads.storage.title")
                .font(.cardTitle)
                .foregroundStyle(.textPrimary)

            usageBar

            VStack(alignment: .leading, spacing: 2) {
                Text("downloads.storage.downloads \(formattedBytes(summary.downloadsBytes))")
                Text(
                    "downloads.storage.device \(formattedBytes(summary.usedBytes)) \(formattedBytes(summary.totalBytes))",
                )
            }
            .font(.facts)
            .foregroundStyle(.textSecondary)
        }
        .padding(.vertical, 4)
    }

    /// Downloads drawn over the rest of the used space, both on the device capacity.
    private var usageBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Color.progressTrack
                Color.progressBuffered
                    .frame(width: proxy.size.width * fraction(of: summary.usedBytes))
                Color.progressFill
                    .frame(width: proxy.size.width * fraction(of: summary.downloadsBytes))
            }
            .clipShape(Capsule())
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }

    private func fraction(of bytes: Int64) -> CGFloat {
        guard summary.totalBytes > 0 else { return 0 }
        return min(max(CGFloat(bytes) / CGFloat(summary.totalBytes), 0), 1)
    }
}

struct DownloadsOfflineBanner: View {
    var body: some View {
        Label("offline.banner.offline", systemImage: "wifi.slash")
            .font(.facts.weight(.semibold))
            .foregroundStyle(.orange)
    }
}

struct DownloadRow: View {
    let item: DownloadItem
    let title: String
    let posterURL: URL?
    let isSpoilerProtected: Bool
    var isWaitingForWiFi = false
    var onUseCellular: (() -> Void)?
    var onRetry: (() -> Void)?
    var onResume: (() -> Void)?
    var onPause: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            poster
                .frame(width: posterWidth, height: posterWidth * 1.5)
                .mediaArtworkStyle(.compact)
                .overlay(alignment: .topLeading) {
                    if isSpoilerProtected {
                        SpoilerProtectionIndicator()
                            .padding(5)
                    }
                }

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.cardTitle)
                    .foregroundStyle(.textPrimary)
                    .lineLimit(2)

                if let subtitle = item.metadata.subtitle {
                    Text(subtitle)
                        .font(.cardMetadata)
                        .foregroundStyle(.textSecondary)
                        .lineLimit(1)
                }

                Text(verbatim: [item.metadata.versionLabel, item.metadata.effectiveQuality.title]
                    .compactMap(\.self)
                    .joined(separator: " · "))
                    .font(.cardMetadata)
                    .foregroundStyle(.textTertiary)

                status
                    .padding(.top, 2)
            }

            Spacer(minLength: 0)

            #if os(macOS)
                if item.isPlayable {
                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.textSecondary)
                }
            #endif
        }
        .padding(.vertical, 4)
    }

    private var posterWidth: CGFloat {
        #if os(macOS)
            72
        #else
            64
        #endif
    }

    @ViewBuilder
    private var poster: some View {
        if !isSpoilerProtected, let image = posterURL.flatMap(Self.localImage(at:)) {
            image
                .resizable()
                .scaledToFill()
        } else {
            MediaArtworkPlaceholder(mediaKind: item.metadata.type)
        }
    }

    private static func localImage(at url: URL) -> Image? {
        #if os(macOS)
            NSImage(contentsOf: url).map(Image.init(nsImage:))
        #else
            UIImage(contentsOfFile: url.path).map(Image.init(uiImage:))
        #endif
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 4) {
            statusDetails
            statusAction
        }
    }

    /// Pause and resume sit at the same place so the row keeps its height when it switches between the two.
    @ViewBuilder
    private var statusAction: some View {
        switch item.status {
        case .queued, .preparing, .downloading:
            if !isWaitingForWiFi, let onPause {
                rowActionButton("downloads.actions.pause", systemImage: "pause.fill", action: onPause)
            }
        case .paused:
            if let onResume {
                rowActionButton("downloads.actions.resume", systemImage: "play.fill", action: onResume)
            }
        case .failed:
            if let onRetry {
                rowActionButton("common.actions.retry", systemImage: "arrow.clockwise", action: onRetry)
            }
        case .completed:
            EmptyView()
        }
    }

    @ViewBuilder
    private var statusDetails: some View {
        switch item.status {
        case .queued:
            statusText("downloads.status.queued")
        case .preparing:
            progress(label: "downloads.status.preparing \(percent)")
        case .downloading:
            if isWaitingForWiFi {
                waitingForWiFi
            } else if item.totalBytes == 0 {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(.progressFill)
                    if item.bytesWritten > 0 {
                        DownloadTransferStatusText(item: item)
                    }
                }
                .accessibilityElement(children: .combine)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: item.progress)
                        .tint(.progressFill)
                    DownloadTransferStatusText(item: item)
                }
            }
        case .paused:
            if item.progress > 0 {
                progress(label: "downloads.status.pausedProgress \(percent)")
            } else {
                statusText("downloads.status.paused")
            }
        case .completed:
            statusText("downloads.status.completed \(formattedBytes(item.metadata.fileSize ?? item.totalBytes))")
        case .failed:
            Text(item.errorMessage ?? String(localized: "downloads.status.failed"))
                .font(.cardMetadata)
                .foregroundStyle(.red)
                .lineLimit(2)
        }
    }

    private func rowActionButton(
        _ title: LocalizedStringKey,
        systemImage: String,
        action: @escaping () -> Void,
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
        }
        .actionButtonStyle(.secondary)
        .controlSize(.mini)
        .padding(.top, 4)
    }

    private var percent: Int {
        item.progressPercent
    }

    private func statusText(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.cardMetadata)
            .foregroundStyle(.textSecondary)
    }

    private func progress(label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: item.progress)
                .tint(.progressFill)
            statusText(label)
        }
    }

    private var waitingForWiFi: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("downloads.status.waitingForWiFi", systemImage: "wifi")
                .font(.cardMetadata)
                .foregroundStyle(.textSecondary)

            Text("downloads.status.waitingForWiFi.description")
                .font(.cardMetadata)
                .foregroundStyle(.textTertiary)
                .fixedSize(horizontal: false, vertical: true)

            if let onUseCellular {
                rowActionButton("downloads.action.cellular", systemImage: "cellularbars", action: onUseCellular)
            }
        }
    }
}

/// Reads the speed on its own so that its updates do not redraw the rows, which load their poster from disk.
private struct DownloadTransferStatusText: View {
    @Environment(DownloadManager.self) private var downloadManager

    let item: DownloadItem

    var body: some View {
        Text(label)
            .font(.cardMetadata)
            .monospacedDigit()
            .foregroundStyle(.textSecondary)
    }

    private var label: LocalizedStringKey {
        let speed = downloadManager.speed(for: item).map(formattedBytes)
        if item.totalBytes == 0 {
            let bytes = formattedBytes(item.bytesWritten)
            return if let speed {
                "downloads.status.downloadingBytes \(bytes) \(speed)"
            } else {
                "downloads.status.downloadingBytes \(bytes)"
            }
        }
        return if let speed {
            "downloads.status.downloading \(item.progressPercent) \(speed)"
        } else {
            "downloads.status.downloading \(item.progressPercent)"
        }
    }
}

private extension DownloadItem {
    var progressPercent: Int {
        Int((progress * 100).rounded())
    }
}

private func formattedBytes(_ value: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
}
