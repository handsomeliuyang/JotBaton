import Foundation

/// Selection state for assigning a comment to a card group in a composer or menu.
public enum CardGroupSelection: Equatable, Sendable {
    case none
    case existing(UUID)
    case new(name: String)
}

/// A named group of comments belonging to one session (project).
public struct CardGroup: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sessionID: UUID
    public var name: String
    public let createdAt: Date
    public var updatedAt: Date
    public var isDeleted: Bool
    public var deletedAt: Date?
    /// Keys written by newer builds, carried through untouched.
    public var unknownFields: [String: JSONValue]

    public static func normalizedName(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public init(
        id: UUID = UUID(),
        sessionID: UUID,
        name: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        isDeleted: Bool = false,
        deletedAt: Date? = nil,
        unknownFields: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.sessionID = sessionID
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isDeleted = isDeleted
        self.deletedAt = deletedAt
        self.unknownFields = unknownFields
    }

    // MARK: - Backward-Compatible Codable

    private enum CodingKeys: String, CodingKey {
        case id, sessionID, name, createdAt, updatedAt, isDeleted, deletedAt
    }

    private static let modelledKeys: Set<String> = [
        "id", "sessionID", "name", "createdAt", "updatedAt", "isDeleted", "deletedAt",
    ]

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        sessionID = try container.decode(UUID.self, forKey: .sessionID)
        name = try container.decode(String.self, forKey: .name)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        isDeleted = try container.decode(Bool.self, forKey: .isDeleted)
        deletedAt = try container.decodeIfPresent(Date.self, forKey: .deletedAt)

        let dynamic = try decoder.container(keyedBy: DynamicCodingKey.self)
        unknownFields = dynamic.unknownFields(besides: Self.modelledKeys)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(sessionID, forKey: .sessionID)
        try container.encode(name, forKey: .name)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encode(isDeleted, forKey: .isDeleted)
        try container.encodeIfPresent(deletedAt, forKey: .deletedAt)

        var dynamic = encoder.container(keyedBy: DynamicCodingKey.self)
        try dynamic.encodeUnknownFields(unknownFields, skipping: Self.modelledKeys)
    }
}
