import Foundation

public struct Comment: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var type: CommentType
    public var commentText: String
    /// Legacy title retained for lossless storage and sync compatibility only.
    public var customTitle: String?
    public var source: String
    public var appBundleID: String?
    public let createdAt: Date
    public var updatedAt: Date
    public var sessionID: UUID
    public var isDeleted: Bool
    public var deletedAt: Date?
    public var status: CommentStatus
    public var resolutionSummary: String?
    public var resolvedBy: String?
    public var resolvedAt: Date?
    public var attachments: [String]
    public var webContext: WebContext?
    public var regionElements: [WebContext]?
    public var groupID: UUID?
    /// Keys written by newer builds, carried through untouched.
    public var unknownFields: [String: JSONValue]

    public init(
        id: UUID = UUID(),
        type: CommentType,
        commentText: String,
        source: String,
        appBundleID: String?,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        sessionID: UUID,
        isDeleted: Bool = false,
        deletedAt: Date? = nil,
        status: CommentStatus = .open,
        resolutionSummary: String? = nil,
        resolvedBy: String? = nil,
        resolvedAt: Date? = nil,
        attachments: [String] = [],
        webContext: WebContext? = nil,
        regionElements: [WebContext]? = nil,
        customTitle: String? = nil,
        groupID: UUID? = nil,
        unknownFields: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.type = type
        self.commentText = Self.normalizedCommentText(commentText)
        self.customTitle = CommentTitlePolicy.normalizedCustomTitle(customTitle)
        self.source = source
        self.appBundleID = appBundleID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.sessionID = sessionID
        self.isDeleted = isDeleted
        self.deletedAt = deletedAt
        self.status = status
        self.resolutionSummary = resolutionSummary
        self.resolvedBy = resolvedBy
        self.resolvedAt = resolvedAt
        self.attachments = attachments
        self.webContext = webContext
        self.regionElements = regionElements
        self.groupID = groupID
        self.unknownFields = unknownFields
    }

    // MARK: - Backward-Compatible Codable

    private enum CodingKeys: String, CodingKey {
        case id, type, commentText, customTitle, source, appBundleID
        case createdAt, updatedAt, sessionID, isDeleted, deletedAt
        case status, resolutionSummary, resolvedBy, resolvedAt
        case attachments, webContext, regionElements, groupID
    }

    private static let modelledKeys: Set<String> = [
        "id", "type", "commentText", "customTitle", "source", "appBundleID",
        "createdAt", "updatedAt", "sessionID", "isDeleted", "deletedAt",
        "status", "resolutionSummary", "resolvedBy", "resolvedAt",
        "attachments", "webContext", "regionElements", "groupID",
    ]

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        type = try container.decode(CommentType.self, forKey: .type)
        commentText = try container.decode(String.self, forKey: .commentText)
        customTitle = try container.decodeIfPresent(String.self, forKey: .customTitle)
        source = try container.decode(String.self, forKey: .source)
        appBundleID = try container.decodeIfPresent(String.self, forKey: .appBundleID)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        sessionID = try container.decode(UUID.self, forKey: .sessionID)
        isDeleted = try container.decode(Bool.self, forKey: .isDeleted)
        deletedAt = try container.decodeIfPresent(Date.self, forKey: .deletedAt)
        status = try container.decode(CommentStatus.self, forKey: .status)
        resolutionSummary = try container.decodeIfPresent(String.self, forKey: .resolutionSummary)
        resolvedBy = try container.decodeIfPresent(String.self, forKey: .resolvedBy)
        resolvedAt = try container.decodeIfPresent(Date.self, forKey: .resolvedAt)
        attachments = try container.decode([String].self, forKey: .attachments)
        webContext = try container.decodeIfPresent(WebContext.self, forKey: .webContext)
        regionElements = try container.decodeIfPresent([WebContext].self, forKey: .regionElements)
        groupID = try container.decodeIfPresent(UUID.self, forKey: .groupID)

        let dynamic = try decoder.container(keyedBy: DynamicCodingKey.self)
        unknownFields = dynamic.unknownFields(besides: Self.modelledKeys)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(type, forKey: .type)
        try container.encode(commentText, forKey: .commentText)
        try container.encodeIfPresent(customTitle, forKey: .customTitle)
        try container.encode(source, forKey: .source)
        try container.encodeIfPresent(appBundleID, forKey: .appBundleID)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encode(sessionID, forKey: .sessionID)
        try container.encode(isDeleted, forKey: .isDeleted)
        try container.encodeIfPresent(deletedAt, forKey: .deletedAt)
        try container.encode(status, forKey: .status)
        try container.encodeIfPresent(resolutionSummary, forKey: .resolutionSummary)
        try container.encodeIfPresent(resolvedBy, forKey: .resolvedBy)
        try container.encodeIfPresent(resolvedAt, forKey: .resolvedAt)
        try container.encode(attachments, forKey: .attachments)
        try container.encodeIfPresent(webContext, forKey: .webContext)
        try container.encodeIfPresent(regionElements, forKey: .regionElements)
        try container.encodeIfPresent(groupID, forKey: .groupID)

        var dynamic = encoder.container(keyedBy: DynamicCodingKey.self)
        try dynamic.encodeUnknownFields(unknownFields, skipping: Self.modelledKeys)
    }

    // MARK: - Short ID

    /// A short, human-readable identifier derived from the UUID (first 5 hex chars).
    /// Used for display and AI agent references. Example: "a3f2b"
    public var shortID: String {
        String(id.uuidString.prefix(5)).lowercased()
    }

    // MARK: - Comment Body Semantics

    /// Canonical storage representation for a comment body. Whitespace-only
    /// contextual comments are valid records, but they have no semantic body and
    /// are stored as an empty string rather than invisible whitespace.
    public static func normalizedCommentText(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : text
    }

    /// The body when it contains something meaningful to render or export.
    /// This also treats historical whitespace-only values as empty even if they
    /// predate canonicalization at the persistence boundary.
    public var meaningfulCommentText: String? {
        let normalized = Self.normalizedCommentText(commentText)
        return normalized.isEmpty ? nil : normalized
    }

    public var hasMeaningfulCommentText: Bool {
        meaningfulCommentText != nil
    }

    // MARK: - Compatibility Properties

    /// The selected text, if this comment references a text selection.
    /// Backward-compatible computed property.
    public var selectedText: String? {
        type.displayText
    }

    /// Whether this is a standalone note (no text selection)
    public var isStandaloneNote: Bool {
        type.isQuickNote
    }

    /// Truncated type label for display
    public var truncatedTypeLabel: String {
        switch type {
        case .screenshot:
            return "Screenshot"
        case .quickNote:
            return "Quick Note"
        case .critMode:
            return "Crit Mode"
        case .comment(let text):
            let cleaned = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
            if cleaned.count > CommentConstants.maxReferenceTextLength {
                return String(cleaned.prefix(CommentConstants.maxReferenceTextLength)) + "..."
            }
            return cleaned
        case .webElement(let name, let path):
            // Smart identification: prefer meaningful component name + path. Fall
            // back to elementName (text-content based, like "button [Play]") when
            // the React fiber name is missing or minified (back-compat with
            // comments captured before the extension filter landed).
            let smart = WebContext.smartLabel(componentName: name, elementName: webContext?.elementName)
            let parts = [smart, path].compactMap { $0 }
            return parts.isEmpty ? "Web Element" : parts.joined(separator: " · ")
        }
    }
}
