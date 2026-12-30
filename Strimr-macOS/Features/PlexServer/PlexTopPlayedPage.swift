import SwiftUI

/// The five most played titles as posters, the others as a ranked list.
struct PlexTopPlayedPage: View {
    @Bindable var model: PlexDashboardViewModel
    @Binding var selection: String?
    let onOpen: (String) -> Void
    private let leadCount = 5

    var body: some View {
        let isReady = model.errors[.rankings] == nil && !model.loading.contains(.rankings)
        let titles = isReady ? model.filteredTopTitles : []
        VStack(spacing: 0) {
            PlexDashboardHeader(note: model.rankingsIncomplete ? "plex.dashboard.rankingsLimited" : nil) {
                PlexDashboardPeriodHeading(period: $model.period, detail: titles.isEmpty ? "" : counts(titles))
            } filters: {
                Picker("plex.dashboard.mediaType", selection: $model.kind) {
                    Text("plex.dashboard.allMedia").tag(PlexDashboardMediaKind?.none)
                    ForEach(PlexDashboardMediaKind.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
            }
            if titles.isEmpty {
                status.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ranking(titles)
            }
        }
        .frame(maxWidth: 1180)
        .frame(maxWidth: .infinity)
    }

    private func ranking(_ titles: [PlexDashboardTopTitle]) -> some View {
        let current = titles.first { $0.id == selection } ?? titles[0]
        return ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 4) {
                        ForEach(0 ..< leadCount, id: \.self) { index in
                            if titles.indices.contains(index) {
                                let title = titles[index]
                                PlexLeadTitle(
                                    model: model,
                                    rank: index + 1,
                                    title: title,
                                    peak: model.topTitlePeaks[title.media.kind] ?? 1,
                                )
                                .plexDashboardEntry(
                                    isSelected: title.id == current.id,
                                    cornerRadius: 12,
                                    select: { selection = title.id },
                                    open: openAction(title),
                                )
                            } else {
                                // Keeps the posters the same size when there are fewer than five titles.
                                Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                            }
                        }
                    }
                    .id(titles[0].id)
                    if titles.count > leadCount {
                        PlexRankedColumns(
                            rank: Text(verbatim: ""),
                            title: Text("plex.dashboard.column.title"),
                            strip: Text(PlexDashboardBucket.Unit(days: model.period.rawValue).playsTitle),
                            users: Text("plex.dashboard.column.users"),
                            plays: Text("plex.dashboard.column.plays"),
                            last: Text("plex.dashboard.column.lastPlayed"),
                        )
                        .font(.subheadline)
                        .foregroundStyle(Color.plexQuiet)
                        .frame(height: 28)
                        .padding(.top, 14)
                        .accessibilityHidden(true)
                        Divider().padding(.horizontal, 8)
                    }
                    ForEach(Array(titles.enumerated().dropFirst(leadCount)), id: \.element.id) { index, title in
                        PlexRankedRow(
                            model: model,
                            rank: index + 1,
                            title: title,
                            peak: model.topTitlePeaks[title.media.kind] ?? 1,
                        )
                        .plexDashboardEntry(
                            isSelected: title.id == current.id,
                            select: { selection = title.id },
                            open: openAction(title),
                        )
                    }
                    Text("plex.dashboard.rankingsExplanation")
                        .font(.callout)
                        .foregroundStyle(Color.plexQuiet)
                        .padding(.horizontal, 8)
                        .padding(.top, 18)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .plexDashboardKeyboard(ids: { titles.map(\.id) }, current: current.id) { id in
                selection = id
                // The posters are one row, which scrolls as a whole.
                let isLead = titles.prefix(leadCount).contains { $0.id == id }
                reader.scrollTo(isLead ? titles[0].id : id)
            } open: {
                openAction(current)?()
            }
        }
    }

    private func openAction(_ title: PlexDashboardTopTitle) -> (() -> Void)? {
        title.openKey.map { key in { onOpen(key) } }
    }

    private func counts(_ titles: [PlexDashboardTopTitle]) -> String {
        [
            String(localized: "plex.dashboard.plays \(titles.reduce(0) { $0 + $1.plays })"),
            String(localized: "plex.dashboard.titles \(titles.count)"),
        ].joined(separator: " · ")
    }

    @ViewBuilder private var status: some View {
        if let error = model.errors[.rankings] {
            ContentUnavailableView {
                Label(error, systemImage: "exclamationmark.circle")
            } actions: {
                Button("common.actions.retry") { Task { await model.loadRankings(force: true) } }
            }
        } else if model.loading.contains(.rankings) {
            ProgressView("plex.dashboard.loadingRankings")
        } else {
            ContentUnavailableView("plex.dashboard.noHistory", systemImage: "chart.bar")
        }
    }
}

extension PlexDashboardBucket.Unit {
    var playsTitle: String {
        switch self {
        case .day: String(localized: "plex.dashboard.playsPerDay")
        case .week: String(localized: "plex.dashboard.playsPerWeek")
        case .month: String(localized: "plex.dashboard.playsPerMonth")
        }
    }
}

private struct PlexLeadTitle: View {
    @Environment(\.plexDashboardPageSize) private var pageSize
    let model: PlexDashboardViewModel
    let rank: Int
    let title: PlexDashboardTopTitle
    let peak: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PlexDashboardPoster(path: title.media.thumb, repository: model.repository, width: nil)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(rank, format: .number).foregroundStyle(Color.plexQuiet).monospacedDigit()
                Text(title.media.title).lineLimit(1)
            }
            .font(.headline)
            PlexDashboardStrip(bars: title.bars, peak: peak, color: title.media.kind.color).frame(height: 20)
            HStack(spacing: 4) {
                Text("plex.dashboard.plays \(title.plays)")
                    .font(.callout)
                    .foregroundStyle(Color.plexQuiet)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if pageSize == .regular {
                    PlexDashboardAvatarStack(model: model, accountIDs: title.accountIDs, size: 16)
                }
            }
            .frame(height: 20)
        }
        .padding(8)
        .help(title.media.title)
    }
}

/// The columns of the ranked list, shared by its header and its rows.
private struct PlexRankedColumns<Rank: View, Title: View, Strip: View, Users: View, Plays: View, Last: View>: View {
    @Environment(\.plexDashboardPageSize) private var pageSize
    let rank: Rank
    let title: Title
    let strip: Strip
    let users: Users
    let plays: Plays
    let last: Last

    var body: some View {
        HStack(spacing: 16) {
            HStack(spacing: 10) {
                rank.frame(width: 28, alignment: .trailing)
                title
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if pageSize == .regular {
                strip.frame(width: 240, alignment: .leading)
            }
            users.frame(width: 116, alignment: .leading)
            plays.frame(width: 52, alignment: .trailing)
            if pageSize != .narrow {
                last.frame(width: 92, alignment: .trailing)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
    }
}

private struct PlexRankedRow: View {
    let model: PlexDashboardViewModel
    let rank: Int
    let title: PlexDashboardTopTitle
    let peak: Int

    var body: some View {
        PlexRankedColumns(
            rank: Text(rank, format: .number).monospacedDigit().foregroundStyle(Color.plexQuiet),
            title: HStack(spacing: 10) {
                PlexDashboardPoster(path: title.media.thumb, repository: model.repository, width: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title.media.title)
                    Text(title.description).font(.subheadline).foregroundStyle(Color.plexQuiet)
                }
            },
            strip: PlexDashboardStrip(bars: title.bars, peak: peak, color: title.media.kind.color).frame(height: 18),
            users: PlexDashboardAvatarStack(model: model, accountIDs: title.accountIDs)
                .accessibilityLabel(model.userNames(title.accountIDs)),
            plays: Text(title.plays, format: .number)
                .fontWeight(.semibold)
                .monospacedDigit()
                .accessibilityLabel(Text("plex.dashboard.plays \(title.plays)")),
            last: Text(lastPlayed).foregroundStyle(Color.plexQuiet),
        )
        .frame(height: 48)
    }

    private var lastPlayed: String {
        guard let date = title.summary.lastPlayed else { return "" }
        return PlexDashboardDates.relative(date, otherwise: .dateTime.day().month(.abbreviated))
    }
}

extension PlexDashboardTopTitle {
    /// What the title is and how much of it was played, such as "TV Show · 8 episodes" or "Movie · 2021".
    var description: String {
        [media.kind.titleLabel, media.kind.itemCount(summary.items.count) ?? media.subtitle]
            .compactMap(\.self)
            .joined(separator: " · ")
    }
}
