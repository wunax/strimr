#if os(iOS) || os(macOS)
    import Foundation
    @testable import Strimr
    import Testing

    @MainActor
    struct PlexDashboardRepositoryTests {
        private final class Recoveries {
            var calls = 0
        }

        private let baseURL = URL(string: "https://plex.example.com:32400")!

        // MARK: - Stopping playback

        @Test func `a refused stop reaches the sheet without a credential recovery`() async throws {
            let stub = HTTPStub { request in
                Self.isTerminate(request) ? .status(401) : .status(200)
            }
            let recoveries = Recoveries()
            let repository = try await repository(stub, recoveries: recoveries)

            await #expect {
                try await repository.stopPlayback(sessionID: "session", reason: "")
            } throws: { error in
                guard case PlexAPIError.requestFailed(401) = error else { return false }
                return true
            }
            #expect(recoveries.calls == 0)
            #expect(stub.requests.count(where: Self.isTerminate) == 1)
        }

        @Test func `other dashboard requests still recover from an expired credential`() async throws {
            let stub = HTTPStub { request in
                request.url?.path() == "/status/sessions" ? .status(401) : .status(200)
            }
            let recoveries = Recoveries()
            let repository = try await repository(stub, recoveries: recoveries) {
                stub.respond { _ in .json(#"{"MediaContainer":{"size":0}}"#) }
            }

            let sessions = try await repository.sessions()

            #expect(sessions.isEmpty)
            #expect(recoveries.calls == 1)
            #expect(stub.requests.count { $0.url?.path() == "/status/sessions" } == 2)
        }

        @Test func `a plus sign in the stop reason reaches Plex as written`() async throws {
            let stub = HTTPStub { _ in .status(200) }
            let repository = try await repository(stub, recoveries: Recoveries())

            try await repository.stopPlayback(sessionID: "session", reason: "Wi-Fi + VPN")

            let request = try #require(stub.requests.first(where: Self.isTerminate))
            let url = try #require(request.url)
            let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            #expect(request.httpMethod == "POST")
            #expect(components.percentEncodedQuery?.contains("reason=Wi-Fi%20%2B%20VPN") == true)
            #expect(components.queryItems?.first { $0.name == "reason" }?.value == "Wi-Fi + VPN")
        }

        // MARK: - Bandwidth

        private let now = Date(timeIntervalSince1970: 1000)

        @Test func `a sample still on its way does not read as idle`() {
            let points = bandwidth([sample(at: 995, megabits: 8, lan: false)])

            #expect(points.last { $0.series == "remote" }?.value == 8)
            #expect(points.map(\.date).max() == Date(timeIntervalSince1970: 995))
        }

        @Test func `the reading drops to zero once traffic stops`() {
            let points = bandwidth([sample(at: 950, megabits: 8, lan: false)])

            #expect(points.last { $0.series == "remote" }?.value == 0)
            #expect(points.last { $0.series == "local" }?.value == 0)
            #expect(points.map(\.date).max() == Date(timeIntervalSince1970: 990))
            #expect(points.count == 41 * 2)
        }

        @Test func `seconds without a sample between two samples are zero`() {
            let points = bandwidth([
                sample(at: 960, megabits: 4, lan: true),
                sample(at: 960, megabits: 2, lan: true),
                sample(at: 963, megabits: 8, lan: false),
            ])

            #expect(value(points, at: 960, series: "local") == 6)
            #expect(value(points, at: 960, series: "remote") == 0)
            #expect(value(points, at: 961, series: "local") == 0)
            #expect(value(points, at: 962, series: "remote") == 0)
            #expect(value(points, at: 963, series: "remote") == 8)
        }

        @Test func `an empty window has no points`() {
            #expect(bandwidth([]).isEmpty)
        }

        @Test func `the chart never covers more than one live window`() {
            let points = bandwidth([
                sample(at: 0, megabits: 1, lan: true),
                sample(at: 1000, megabits: 1, lan: true),
            ])

            #expect(Set(points.map(\.date)).count == 120)
            #expect(points.map(\.date).min() == Date(timeIntervalSince1970: 881))
            #expect(points.map(\.date).max() == Date(timeIntervalSince1970: 1000))
        }

        @Test func `samples without a usable time or size are ignored`() {
            let points = bandwidth([
                ["timespan": 6, "at": "NaN", "bytes": 1000, "lan": 1],
                ["timespan": 6, "at": 995, "bytes": Double.infinity, "lan": 1],
                sample(at: 995, megabits: 8, lan: false),
            ])

            #expect(points.count == 2)
            #expect(value(points, at: 995, series: "local") == 0)
            #expect(value(points, at: 995, series: "remote") == 8)
        }

        // MARK: - Watching time

        @Test func `media types stack in the same order every day`() async throws {
            let days = (0 ..< 10).map { 1_790_000_000 + $0 * 86400 }
            // Music, films, other media and episodes, as Plex numbers them.
            let rows = days.flatMap { day in
                [10, 1, 99, 4].map { type in
                    #"{"timespan":3,"at":\#(day),"accountID":1,"metadataType":\#(type),"duration":3600,"count":1}"#
                }
            }.joined(separator: ",")
            let stub = HTTPStub { _ in .json(#"{"MediaContainer":{"StatisticsMedia":[\#(rows)]}}"#) }
            let model = try await PlexDashboardViewModel(repository: repository(stub, recoveries: Recoveries()))
            model.period = .all

            await model.loadActivity()

            let order: [PlexDashboardMediaKind] = [.episode, .movie, .track, .other]
            #expect(model.activityPoints.map(\.series) == days.flatMap { _ in order.map(\.title) })
            #expect(model.activityPoints.map(\.date) == model.activityPoints.map(\.date).sorted())
        }

        // MARK: - Helpers

        private nonisolated static func isTerminate(_ request: URLRequest) -> Bool {
            request.url?.path() == "/status/sessions/terminate"
        }

        private func repository(
            _ stub: HTTPStub,
            recoveries: Recoveries,
            onRecovery: @escaping () -> Void = {},
        ) async throws -> PlexDashboardRepository {
            let context = PlexAPIContext(session: stub.session, secureStore: InMemorySecureStore())
            await context.waitForBootstrap()
            let resource = PlexCloudResource(
                name: "Server",
                clientIdentifier: "server",
                accessToken: "token",
                connections: [],
            )
            try await context.selectServer(resource, customURL: baseURL)
            context.configureServerAccessRecovery { _ in
                recoveries.calls += 1
                onRecovery()
            }
            return PlexDashboardRepository(context: context)
        }

        private func bandwidth(_ rows: [[String: Any]]) -> [PlexDashboardPoint] {
            PlexDashboardRepository.bandwidthPoints(rows, now: now, local: "local", remote: "remote")
        }

        private func sample(at second: Int, megabits: Double, lan: Bool) -> [String: Any] {
            ["timespan": 6, "at": second, "bytes": megabits * 1_000_000 / 8, "lan": lan ? 1 : 0]
        }

        private func value(_ points: [PlexDashboardPoint], at second: Int, series: String) -> Double? {
            points.first { $0.date == Date(timeIntervalSince1970: TimeInterval(second)) && $0.series == series }?.value
        }
    }
#endif
