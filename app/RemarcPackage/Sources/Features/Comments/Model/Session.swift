import Foundation

/// Historical provenance retained for lossless document compatibility.
public enum SessionOrigin: String, Codable, Sendable {
    case manual
    case claudeCode
    case codex
    case omp
}

public struct Session: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public let createdAt: Date
    public var isDeleted: Bool
    public var deletedAt: Date?
    public var isAutoDismissed: Bool
    public var autoDismissedAt: Date?
    /// A user-kept project entry, independent of its retained comment count.
    public var isPinned: Bool
    /// Optional manual ordering index within the session's group (pinned or ordinary).
    public var sortIndex: Double?
    /// Time this Mac first observed a continuously empty, active session.
    public var emptySince: Date?
    public var origin: SessionOrigin
    /// Session keys this build does not model (newer builds, or the retired
    /// `claudeCodeSessionId` pairing), carried through untouched.
    public var unknownFields: [String: JSONValue]
    /// The `origin` string exactly as it was read, kept when this build does
    /// not recognise it. Without this, an older app reading a session created
    /// by a harness it has never heard of would decode `manual` and then write
    /// `manual` back, quietly relabelling someone else's session.
    private var rawOrigin: String?

    public var isInbox: Bool {
        name == CommentConstants.inboxSessionName
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, createdAt, isDeleted, deletedAt
        case isAutoDismissed, autoDismissedAt, emptySince, isPinned, sortIndex
        case origin
    }

    public init(
        id: UUID = UUID(),
        name: String,
        createdAt: Date = Date(),
        isDeleted: Bool = false,
        deletedAt: Date? = nil,
        isAutoDismissed: Bool = false,
        autoDismissedAt: Date? = nil,
        origin: SessionOrigin = .manual,
        unknownFields: [String: JSONValue] = [:],
        emptySince: Date? = nil,
        isPinned: Bool = false,
        sortIndex: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.isDeleted = isDeleted
        self.deletedAt = deletedAt
        self.isAutoDismissed = isAutoDismissed
        self.autoDismissedAt = autoDismissedAt
        self.emptySince = emptySince
        self.isPinned = isPinned
        self.sortIndex = sortIndex
        self.origin = origin
        self.unknownFields = unknownFields
        self.rawOrigin = origin.rawValue
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        isDeleted = try container.decode(Bool.self, forKey: .isDeleted)
        deletedAt = try container.decodeIfPresent(Date.self, forKey: .deletedAt)
        isAutoDismissed = try container.decode(Bool.self, forKey: .isAutoDismissed)
        autoDismissedAt = try container.decodeIfPresent(Date.self, forKey: .autoDismissedAt)
        emptySince = try container.decodeIfPresent(Date.self, forKey: .emptySince)
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        sortIndex = try container.decodeIfPresent(Double.self, forKey: .sortIndex)
        // Decoded through the raw string, never as the enum directly.
        // `decodeIfPresent` returns nil only for an absent key - a *present*
        // value the enum does not know throws, which would fail the whole
        // session and take the file's decode down with it. Harnesses are added
        // on the plugin's release schedule, not the app's, so an older app is
        // routinely the one reading a newer harness's sessions.
        rawOrigin = try container.decodeIfPresent(String.self, forKey: .origin)
        origin = rawOrigin.flatMap(SessionOrigin.init(rawValue:)) ?? .manual

        let dynamic = try decoder.container(keyedBy: DynamicCodingKey.self)
        unknownFields = dynamic.unknownFields(besides: Self.modelledKeys)
    }

    private static let modelledKeys: Set<String> = [
        "id", "name", "createdAt", "isDeleted", "deletedAt",
        "isAutoDismissed", "autoDismissedAt", "emptySince", "isPinned", "sortIndex", "origin",
    ]

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(isDeleted, forKey: .isDeleted)
        try container.encodeIfPresent(deletedAt, forKey: .deletedAt)
        try container.encode(isAutoDismissed, forKey: .isAutoDismissed)
        try container.encodeIfPresent(autoDismissedAt, forKey: .autoDismissedAt)
        try container.encodeIfPresent(emptySince, forKey: .emptySince)
        // Omit the default for compatibility with older snapshots and writers.
        if isPinned { try container.encode(true, forKey: .isPinned) }
        try container.encodeIfPresent(sortIndex, forKey: .sortIndex)
        // An unrecognised origin round-trips as its original string.
        if let rawOrigin, SessionOrigin(rawValue: rawOrigin) == nil {
            try container.encode(rawOrigin, forKey: .origin)
        } else {
            try container.encode(origin, forKey: .origin)
        }

        var dynamic = encoder.container(keyedBy: DynamicCodingKey.self)
        try dynamic.encodeUnknownFields(unknownFields, skipping: Self.modelledKeys)
    }
}
