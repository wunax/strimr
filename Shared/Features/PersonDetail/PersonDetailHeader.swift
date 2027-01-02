import SwiftUI

/// Photo and name, then who the person is once that is known. A phone stacks the text under the photo, wider screens
/// set it beside.
struct PersonDetailHeader: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let name: String
    let details: PersonDetails?
    let imageResource: ArtworkResource?

    var body: some View {
        if horizontalSizeClass == .compact {
            VStack(alignment: .leading, spacing: 16) {
                // The largest text sizes leave no room for a name beside the photo.
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(spacing: 20))
                layout {
                    portrait(size: 112)
                    VStack(alignment: .leading, spacing: 4) {
                        nameText
                        if let details {
                            compactFacts(for: details)
                        }
                    }
                }
                if let details {
                    PersonBiographySection(name: name, details: details)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: details == nil ? .center : .top, spacing: 32) {
                portrait(size: regularPortraitSize)
                VStack(alignment: .leading, spacing: 12) {
                    nameText
                    if let details {
                        let line = PersonFactsFormatter.line(for: details)
                        if !line.isEmpty {
                            Text(line)
                                .font(.facts)
                                .foregroundStyle(.textSecondary)
                        }
                        PersonBiographySection(name: name, details: details)
                            .frame(maxWidth: readableWidth, alignment: .leading)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            #if os(tvOS)
                // As wide as the page, so moving up from any poster reaches the biography.
                .focusSection()
            #endif
        }
    }

    private var nameText: some View {
        Text(name)
            .font(.heroTitle)
            .foregroundStyle(.textPrimary)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func compactFacts(for details: PersonDetails) -> some View {
        let summary = PersonFactsFormatter.summary(for: details).joined(separator: " · ")
        if !summary.isEmpty {
            Text(summary)
                .font(.facts)
                .foregroundStyle(.textSecondary)
        }
        let life = [PersonFactsFormatter.birth(for: details), PersonFactsFormatter.death(for: details)]
            .compactMap(\.self)
        ForEach(life, id: \.self) { line in
            Text(line)
                .font(.cardMetadata)
                .foregroundStyle(.textTertiary)
        }
    }

    private func portrait(size: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(.surfaceSubtle)

            if imageResource != nil {
                ArtworkResourceView(resource: imageResource)
            } else {
                portraitPlaceholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private var portraitPlaceholder: some View {
        VStack(spacing: 8) {
            Image(systemName: "person.fill")
                .font(.title)
                .foregroundStyle(.textTertiary)
            Text("media.detail.cast.noPhoto")
                .font(.cardMetadata)
                .foregroundStyle(.textTertiary)
        }
    }

    private var regularPortraitSize: CGFloat {
        #if os(tvOS)
            220
        #else
            160
        #endif
    }

    private var readableWidth: CGFloat {
        #if os(tvOS)
            1200
        #else
            680
        #endif
    }
}

/// The biography and, where a browser can open them, the person's social profiles.
private struct PersonBiographySection: View {
    let name: String
    let details: PersonDetails

    #if os(tvOS)
        @State private var isShowingBiography = false

        var body: some View {
            if let biography = details.biography {
                ExpandableHeroSummary(summary: biography, lineLimit: 4) {
                    isShowingBiography = true
                }
                .taskPresentation(isPresented: $isShowingBiography, style: .fullScreen) {
                    PersonBiographyView(
                        name: name,
                        facts: PersonFactsFormatter.line(for: details),
                        biography: biography,
                    )
                }
            }
        }
    #else
        @Environment(SessionManager.self) private var sessionManager

        var body: some View {
            if let biography = details.biography {
                ExpandableText(text: biography, lineLimit: 5)
            }
            // A child profile gets no way out to the web.
            if !details.socialLinks.isEmpty, !sessionManager.isChildProfileActive {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: LayoutMetrics.chipSpacing) {
                        ForEach(details.socialLinks) { link in
                            Link(link.network.title, destination: link.url)
                                .buttonStyle(.chip(isSelected: false))
                        }
                    }
                }
                .scrollClipDisabled()
            }
        }
    #endif
}
