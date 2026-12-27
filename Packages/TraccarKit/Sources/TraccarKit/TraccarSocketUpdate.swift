import Foundation

/// One message from Traccar's WebSocket feed (`/api/socket`).
///
/// Verified against a live server: Traccar sends a `positions` array
/// whenever a device reports a new fix, a `devices` array when a device's
/// status changes (e.g. online/offline), and an empty object as a periodic
/// keep-alive, any field may be absent on a given message.
public struct TraccarSocketUpdate: Decodable, Sendable {
    public let devices: [TraccarDevice]?
    public let positions: [TraccarPosition]?
    /// Not a message from Traccar: ``TraccarClient/liveUpdates(reconnectDelay:)``
    /// yields one of these, with nothing else in it, every time the socket
    /// (re)connects. Traccar only sends what changes from then on, so
    /// whatever changed while it was disconnected (a device going offline
    /// while the phone was locked) has to be fetched again.
    public let isConnectionStart: Bool

    private enum CodingKeys: String, CodingKey {
        case devices
        case positions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        devices = try container.decodeIfPresent([TraccarDevice].self, forKey: .devices)
        positions = try container.decodeIfPresent([TraccarPosition].self, forKey: .positions)
        isConnectionStart = false
    }

    init(devices: [TraccarDevice]? = nil, positions: [TraccarPosition]? = nil, isConnectionStart: Bool) {
        self.devices = devices
        self.positions = positions
        self.isConnectionStart = isConnectionStart
    }
}
