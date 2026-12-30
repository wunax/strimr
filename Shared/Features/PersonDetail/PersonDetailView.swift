import Observation
import SwiftUI

struct PersonDetailView: View {
    @State var viewModel: PersonDetailViewModel
    let onSelectMedia: (MediaDisplayItem) -> Void

    private var columnSpacing: CGFloat {
        #if os(tvOS)
            32
        #else
            12
        #endif
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: contentSpacing) {
                header
                Divider()
                MediaHubSection(title: String(localized: "person.detail.library")) {
                    mediaContent
                }
                #if os(tvOS)
                .focusSection()
                #endif
            }
            .animation(Motion.crossfade, value: viewModel.details)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
        }
        // The header already shows the name, and tvOS would draw the title on top of the posters.
        #if !os(tvOS)
        .navigationTitle(viewModel.person.name)
        #endif
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            await viewModel.load()
        }
    }

    private var header: some View {
        PersonDetailHeader(
            name: viewModel.person.name,
            details: viewModel.details,
            imageResource: viewModel.imageResource,
        )
    }

    @ViewBuilder
    private var mediaContent: some View {
        if viewModel.isLoading, viewModel.items.isEmpty {
            ProgressView("person.detail.loading")
                .frame(maxWidth: .infinity, minHeight: 180)
        } else if let errorMessage = viewModel.mediaErrorMessage, viewModel.items.isEmpty {
            ContentUnavailableView(
                errorMessage,
                systemImage: "exclamationmark.triangle.fill",
                description: Text("common.errors.tryAgainLater"),
            )
            .symbolRenderingMode(.multicolor)
            .frame(maxWidth: .infinity, minHeight: 240)
        } else if viewModel.items.isEmpty {
            ContentUnavailableView(
                "person.detail.empty",
                systemImage: "film.stack",
            )
            .frame(maxWidth: .infinity, minHeight: 240)
        } else {
            PosterGrid(spacing: columnSpacing, rowSpacing: gridSpacing) { cardWidth in
                ForEach(viewModel.items, id: \.id) { item in
                    PortraitMediaCard(
                        media: item,
                        width: cardWidth,
                        showsLabels: true,
                    ) {
                        onSelectMedia(item)
                    }
                }
            }
        }
    }

    private var contentSpacing: CGFloat {
        #if os(tvOS)
            48
        #else
            24
        #endif
    }

    private var gridSpacing: CGFloat {
        #if os(tvOS)
            32
        #else
            16
        #endif
    }

    private var horizontalPadding: CGFloat {
        #if os(tvOS)
            48
        #else
            LayoutMetrics.pageMargin
        #endif
    }

    private var verticalPadding: CGFloat {
        #if os(tvOS)
            48
        #else
            16
        #endif
    }
}
