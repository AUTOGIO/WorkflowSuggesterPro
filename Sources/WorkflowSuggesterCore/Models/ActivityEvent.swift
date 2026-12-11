import Foundation

/// One closed interval of local activity. Window events carry `app` and `title`.
/// AFK events carry `status` of `afk` or `not-afk`.
public struct ActivityEvent: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case window
        case afk
    }

    public let timestamp: Date
    public let duration: TimeInterval
    public let kind: Kind
    public let app: String?
    public let title: String?
    public let status: String?

    public init(
        timestamp: Date,
        duration: TimeInterval,
        kind: Kind,
        app: String? = nil,
        title: String? = nil,
        status: String? = nil
    ) {
        self.timestamp = timestamp
        self.duration = duration
        self.kind = kind
        self.app = app
        self.title = title
        self.status = status
    }
}
