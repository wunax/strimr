import Foundation

/// A change the server reports while the app runs, whichever client made it.
enum MediaServerEvent: Equatable, Sendable {
    case mediaChanged(itemIDs: Set<String>)
    case mediaDeleted(itemIDs: Set<String>)
    /// Progress or watched state moved on another device.
    case watchStateChanged
}

@MainActor
protocol MediaServerEventService: AnyObject {
    /// Events until the consumer stops iterating. The service reconnects on its own after a lost connection.
    func events() -> AsyncStream<MediaServerEvent>
}
