import Foundation

/// Plex's community, a GraphQL endpoint that Plex does not document. The operations follow those of its web client.
final class PlexCommunityRepository {
    /// What Plex's web client asks for.
    private static let reviewPageSize = 24
    private static let timeout: TimeInterval = 20

    private let network: PlexCloudNetworkClient

    init(authToken: String, clientIdentifier: String, session: URLSession) {
        network = PlexCloudNetworkClient(
            authToken: authToken,
            clientIdentifier: clientIdentifier,
            customBaseURL: URL(string: "https://community.plex.tv")!,
            session: session,
        )
    }

    func getReviews(
        metadataID: String,
        after cursor: String?,
    ) async throws -> PlexCommunityConnection<PlexCommunityReviewNode> {
        struct Variables: Encodable {
            let metadataID: String
            let type = "RECENT"
            let first = PlexCommunityRepository.reviewPageSize
            let after: String?
        }

        let connection: PlexCommunityConnection<PlexCommunityReviewNode>? = try await run(
            "getReviews",
            document: """
            query getReviews($metadataID: ID!, $type: ReviewsListType!, $first: PaginationInt, $after: String) {
              metadataReviewsV2(metadata: {id: $metadataID}, type: $type, first: $first, after: $after) {
                nodes {
                  __typename
                  ... on ActivityReview {
                    ...activityFields
                    reviewRating: rating
                    hasSpoilers
                    message
                    status
                  }
                  ... on ActivityWatchReview {
                    ...activityFields
                    reviewRating: rating
                    hasSpoilers
                    message
                    status
                  }
                }
                pageInfo {
                  endCursor
                  hasNextPage
                }
              }
            }
            fragment activityFields on Activity {
              id
              date
              isMuted
              userV2 {
                id
                username
                displayName
                avatar
                isBlocked
                isMuted
                isHidden
              }
            }
            """,
            variables: Variables(metadataID: metadataID, after: cursor),
        )
        guard let connection else { throw PlexAPIError.invalidResponse }
        return connection
    }

    /// Nil when the server answered null without an error. An answer that comes with errors counts too.
    private func run<Value: Decodable>(
        _ operationName: String,
        document: String,
        variables: some Encodable,
    ) async throws -> Value? {
        let (data, statusCode) = try await network.response(
            path: "/api",
            method: "POST",
            headers: ["Content-Type": "application/json"],
            body: JSONEncoder().encode(PlexGraphQLRequest(
                query: document,
                operationName: operationName,
                variables: variables,
            )),
            timeout: Self.timeout,
        )
        let isSuccess = 200 ..< 300 ~= statusCode
        let response: PlexGraphQLResponse<Value>
        do {
            response = try JSONDecoder().decode(PlexGraphQLResponse<Value>.self, from: data)
        } catch {
            throw isSuccess ? PlexAPIError.decodingFailed(error) : PlexAPIError.requestFailed(statusCode: statusCode)
        }
        if isSuccess, !response.hasErrors || response.value != nil {
            return response.value
        }
        guard let message = response.errorMessage else {
            throw PlexAPIError.requestFailed(statusCode: statusCode)
        }
        throw MediaReviewError.refused(message: message)
    }
}

private nonisolated struct PlexGraphQLRequest<Variables: Encodable>: Encodable {
    let query: String
    let operationName: String
    let variables: Variables
}
