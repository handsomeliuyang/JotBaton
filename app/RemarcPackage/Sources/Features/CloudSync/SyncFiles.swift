import CoreLocalization
import CorePlatform
import CryptoKit
import Darwin
import FeatureComments
import Foundation

package enum SyncFormat {
    package static let currentVersion = 4
}

package enum SyncIO {
    /// Stable bytes for digests and files: keys are always sorted.
    package static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    package static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    package static func fileDigest(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while let bytes = try handle.read(upToCount: 1_048_576), !bytes.isEmpty { hash.update(data: bytes) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Cloud/FileProvider folders require file coordination; a coordinated read also materializes dataless files.
    package static func coordinate<T>(_ url: URL, writing: Bool, deleting: Bool = false, _ body: (URL) throws -> T) throws -> T {
        let coordinator = NSFileCoordinator()
        var error: NSError?
        var result: Result<T, Error>?
        if writing {
            coordinator.coordinate(writingItemAt: url, options: deleting ? .forDeleting : [], error: &error) { target in
                result = Result { try body(target) }
            }
        } else {
            coordinator.coordinate(readingItemAt: url, options: [], error: &error) { target in
                result = Result { try body(target) }
            }
        }
        if let error { throw error }
        guard let result else { throw CloudSyncError.message(L10n.tr("Could not access the sync folder.")) }
        return try result.get()
    }
}

/// Content-addressed descriptor for one active screenshot or attachment (`images/<UUID>.png`).
///
/// Plain images upload a single PNG blob (`marksVersion == nil`). Annotated
/// screenshots upload ONLY the editing base PNG (`<UUID>.base.png`) as one blob
/// and carry canonical inline vector marks (`marksVersion` + `marksItemsJSON`).
/// Receiving Macs render `<UUID>.png` locally and bind `<UUID>.marks.json` to
/// their own rendered PNG fingerprint, avoiding cross-Mac PNG byte drift.
package struct SyncAssetDescriptor: Codable, Equatable, Sendable {
    package var blobDigest: String
    package var marksVersion: Int?
    package var marksItemsJSON: String?

    package init(blobDigest: String, marksVersion: Int? = nil, marksItemsJSON: String? = nil) {
        self.blobDigest = blobDigest
        self.marksVersion = marksVersion
        self.marksItemsJSON = marksItemsJSON
    }

    package var isAnnotated: Bool {
        marksVersion != nil && marksItemsJSON != nil
    }
}

/// Compacted baseline published by one Mac at sequence `seq`.
/// Written on first sync and periodically during compaction; ordinary edits
/// append small immutable `SyncDeviceOp` files instead of rewriting this.
package struct SyncDeviceSnapshot: Codable, Equatable, Sendable {
    package static let currentFormat = SyncFormat.currentVersion
    package var formatVersion = SyncFormat.currentVersion
    package var deviceID: UUID
    package var deviceName: String
    package var seq: UInt64
    package var writtenAt: Date
    package var state: AppState
    /// Active primary image paths (`images/<UUID>.png`) → lean descriptor.
    package var assets: [String: SyncAssetDescriptor]

    package init(
        deviceID: UUID,
        deviceName: String,
        seq: UInt64 = 1,
        writtenAt: Date,
        state: AppState,
        assets: [String: SyncAssetDescriptor]
    ) {
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.seq = seq
        self.writtenAt = writtenAt
        self.state = state
        self.assets = assets
    }

    /// Order-independent identity of published content, independent of `writtenAt` and `seq`.
    package var contentDigest: String {
        var canonical = state
        canonical.comments.sort { $0.id.uuidString < $1.id.uuidString }
        canonical.sessions.sort { $0.id.uuidString < $1.id.uuidString }
        canonical.cardGroups.sort { $0.id.uuidString < $1.id.uuidString }
        var identity = (try? SyncIO.encode(canonical)) ?? Data()
        identity.append((try? SyncIO.encode(assets)) ?? Data())
        identity.append(Data(deviceName.utf8))
        return SyncIO.digest(identity)
    }

    /// Applies one incremental op deterministically to produce the state at `op.seq`.
    package func applying(_ op: SyncDeviceOp) -> SyncDeviceSnapshot {
        var next = self
        next.deviceName = op.deviceName
        next.seq = op.seq
        next.writtenAt = op.writtenAt

        if !op.prunedCommentIDs.isEmpty {
            let pruned = Set(op.prunedCommentIDs)
            next.state.comments.removeAll { pruned.contains($0.id) }
        }
        if !op.upsertedComments.isEmpty {
            var indexByID = Dictionary(uniqueKeysWithValues: next.state.comments.enumerated().map { ($0.element.id, $0.offset) })
            for comment in op.upsertedComments {
                if let idx = indexByID[comment.id] {
                    next.state.comments[idx] = comment
                } else {
                    indexByID[comment.id] = next.state.comments.count
                    next.state.comments.append(comment)
                }
            }
        }

        if !op.prunedSessionIDs.isEmpty {
            let pruned = Set(op.prunedSessionIDs)
            next.state.sessions.removeAll { pruned.contains($0.id) }
        }
        if !op.upsertedSessions.isEmpty {
            var indexByID = Dictionary(uniqueKeysWithValues: next.state.sessions.enumerated().map { ($0.element.id, $0.offset) })
            for session in op.upsertedSessions {
                if let idx = indexByID[session.id] {
                    next.state.sessions[idx] = session
                } else {
                    indexByID[session.id] = next.state.sessions.count
                    next.state.sessions.append(session)
                }
            }
        }

        if !op.prunedCardGroupIDs.isEmpty {
            let pruned = Set(op.prunedCardGroupIDs)
            next.state.cardGroups.removeAll { pruned.contains($0.id) }
        }
        if !op.upsertedCardGroups.isEmpty {
            var indexByID = Dictionary(uniqueKeysWithValues: next.state.cardGroups.enumerated().map { ($0.element.id, $0.offset) })
            for group in op.upsertedCardGroups {
                if let idx = indexByID[group.id] {
                    next.state.cardGroups[idx] = group
                } else {
                    indexByID[group.id] = next.state.cardGroups.count
                    next.state.cardGroups.append(group)
                }
            }
        }

        if let total = op.totalCommentsCreated {
            next.state.totalCommentsCreated = total
        }

        for path in op.removedAssetPaths {
            next.assets.removeValue(forKey: path)
        }
        for (path, descriptor) in op.upsertedAssets {
            next.assets[path] = descriptor
        }
        return next
    }
}

/// Immutable incremental change written by one Mac at sequence `seq`.
/// Carries ONLY entities and active asset descriptors changed since `seq - 1`.
package struct SyncDeviceOp: Codable, Equatable, Sendable {
    package var formatVersion = SyncFormat.currentVersion
    package var deviceID: UUID
    package var deviceName: String
    package var seq: UInt64
    package var writtenAt: Date
    package var upsertedComments: [Comment]
    package var prunedCommentIDs: [UUID]
    package var upsertedSessions: [Session]
    package var prunedSessionIDs: [UUID]
    package var upsertedCardGroups: [CardGroup]
    package var prunedCardGroupIDs: [UUID]
    package var totalCommentsCreated: Int?
    package var upsertedAssets: [String: SyncAssetDescriptor]
    package var removedAssetPaths: [String]

    private enum CodingKeys: String, CodingKey {
        case formatVersion, deviceID, deviceName, seq, writtenAt
        case upsertedComments, prunedCommentIDs
        case upsertedSessions, prunedSessionIDs
        case upsertedCardGroups, prunedCardGroupIDs
        case totalCommentsCreated, upsertedAssets, removedAssetPaths
    }

    package init(
        deviceID: UUID,
        deviceName: String,
        seq: UInt64,
        writtenAt: Date,
        upsertedComments: [Comment] = [],
        prunedCommentIDs: [UUID] = [],
        upsertedSessions: [Session] = [],
        prunedSessionIDs: [UUID] = [],
        upsertedCardGroups: [CardGroup] = [],
        prunedCardGroupIDs: [UUID] = [],
        totalCommentsCreated: Int? = nil,
        upsertedAssets: [String: SyncAssetDescriptor] = [:],
        removedAssetPaths: [String] = []
    ) {
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.seq = seq
        self.writtenAt = writtenAt
        self.upsertedComments = upsertedComments
        self.prunedCommentIDs = prunedCommentIDs
        self.upsertedSessions = upsertedSessions
        self.prunedSessionIDs = prunedSessionIDs
        self.upsertedCardGroups = upsertedCardGroups
        self.prunedCardGroupIDs = prunedCardGroupIDs
        self.totalCommentsCreated = totalCommentsCreated
        self.upsertedAssets = upsertedAssets
        self.removedAssetPaths = removedAssetPaths
    }

    package init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try container.decodeIfPresent(Int.self, forKey: .formatVersion) ?? SyncFormat.currentVersion
        deviceID = try container.decode(UUID.self, forKey: .deviceID)
        deviceName = try container.decode(String.self, forKey: .deviceName)
        seq = try container.decode(UInt64.self, forKey: .seq)
        writtenAt = try container.decode(Date.self, forKey: .writtenAt)
        upsertedComments = try container.decodeIfPresent([Comment].self, forKey: .upsertedComments) ?? []
        prunedCommentIDs = try container.decodeIfPresent([UUID].self, forKey: .prunedCommentIDs) ?? []
        upsertedSessions = try container.decodeIfPresent([Session].self, forKey: .upsertedSessions) ?? []
        prunedSessionIDs = try container.decodeIfPresent([UUID].self, forKey: .prunedSessionIDs) ?? []
        upsertedCardGroups = try container.decodeIfPresent([CardGroup].self, forKey: .upsertedCardGroups) ?? []
        prunedCardGroupIDs = try container.decodeIfPresent([UUID].self, forKey: .prunedCardGroupIDs) ?? []
        totalCommentsCreated = try container.decodeIfPresent(Int.self, forKey: .totalCommentsCreated)
        upsertedAssets = try container.decodeIfPresent([String: SyncAssetDescriptor].self, forKey: .upsertedAssets) ?? [:]
        removedAssetPaths = try container.decodeIfPresent([String].self, forKey: .removedAssetPaths) ?? []
    }

    package func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(formatVersion, forKey: .formatVersion)
        try container.encode(deviceID, forKey: .deviceID)
        try container.encode(deviceName, forKey: .deviceName)
        try container.encode(seq, forKey: .seq)
        try container.encode(writtenAt, forKey: .writtenAt)
        try container.encode(upsertedComments, forKey: .upsertedComments)
        try container.encode(prunedCommentIDs, forKey: .prunedCommentIDs)
        try container.encode(upsertedSessions, forKey: .upsertedSessions)
        try container.encode(prunedSessionIDs, forKey: .prunedSessionIDs)
        if !upsertedCardGroups.isEmpty {
            try container.encode(upsertedCardGroups, forKey: .upsertedCardGroups)
        }
        if !prunedCardGroupIDs.isEmpty {
            try container.encode(prunedCardGroupIDs, forKey: .prunedCardGroupIDs)
        }
        try container.encodeIfPresent(totalCommentsCreated, forKey: .totalCommentsCreated)
        try container.encode(upsertedAssets, forKey: .upsertedAssets)
        try container.encode(removedAssetPaths, forKey: .removedAssetPaths)
    }

    /// Computes the minimal delta from `previous` to `next`, or `nil` when both
    /// carry the exact same comments, sessions, active assets, and device name.
    package static func diff(from previous: SyncDeviceSnapshot, to next: SyncDeviceSnapshot) -> SyncDeviceOp? {
        let prevComments = Dictionary(previous.state.comments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let nextComments = Dictionary(next.state.comments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var upsertedComments: [Comment] = []
        for comment in next.state.comments {
            if prevComments[comment.id] != comment {
                upsertedComments.append(comment)
            }
        }
        let prunedCommentIDs = prevComments.keys
            .filter { nextComments[$0] == nil }
            .sorted { $0.uuidString < $1.uuidString }

        let prevSessions = Dictionary(previous.state.sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let nextSessions = Dictionary(next.state.sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var upsertedSessions: [Session] = []
        for session in next.state.sessions {
            if prevSessions[session.id] != session {
                upsertedSessions.append(session)
            }
        }
        let prunedSessionIDs = prevSessions.keys
            .filter { nextSessions[$0] == nil }
            .sorted { $0.uuidString < $1.uuidString }

        let prevGroups = Dictionary(previous.state.cardGroups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let nextGroups = Dictionary(next.state.cardGroups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var upsertedCardGroups: [CardGroup] = []
        for group in next.state.cardGroups {
            if prevGroups[group.id] != group {
                upsertedCardGroups.append(group)
            }
        }
        let prunedCardGroupIDs = prevGroups.keys
            .filter { nextGroups[$0] == nil }
            .sorted { $0.uuidString < $1.uuidString }

        let totalChanged: Int? = next.state.totalCommentsCreated != previous.state.totalCommentsCreated
            ? next.state.totalCommentsCreated
            : nil

        var upsertedAssets: [String: SyncAssetDescriptor] = [:]
        for (path, desc) in next.assets where previous.assets[path] != desc {
            upsertedAssets[path] = desc
        }
        let removedAssetPaths = previous.assets.keys
            .filter { next.assets[$0] == nil }
            .sorted()

        let hasDelta = !upsertedComments.isEmpty
            || !prunedCommentIDs.isEmpty
            || !upsertedSessions.isEmpty
            || !prunedSessionIDs.isEmpty
            || !upsertedCardGroups.isEmpty
            || !prunedCardGroupIDs.isEmpty
            || totalChanged != nil
            || !upsertedAssets.isEmpty
            || !removedAssetPaths.isEmpty
            || previous.deviceName != next.deviceName

        guard hasDelta else { return nil }

        return SyncDeviceOp(
            deviceID: next.deviceID,
            deviceName: next.deviceName,
            seq: next.seq,
            writtenAt: next.writtenAt,
            upsertedComments: upsertedComments,
            prunedCommentIDs: prunedCommentIDs,
            upsertedSessions: upsertedSessions,
            prunedSessionIDs: prunedSessionIDs,
            upsertedCardGroups: upsertedCardGroups,
            prunedCardGroupIDs: prunedCardGroupIDs,
            totalCommentsCreated: totalChanged,
            upsertedAssets: upsertedAssets,
            removedAssetPaths: removedAssetPaths
        )
    }
}

/// Selection, empty-session clocks, orphan bookkeeping, legacy agent pairing and
/// document keys from other builds belong to this Mac. They never leave it and
/// never count as edits.
package enum SyncProjection {
    package static func make(_ state: AppState) -> AppState {
        var projection = AppState(sessions: state.sessions, comments: state.comments, activeSessionID: nil,
                                  totalCommentsCreated: state.totalCommentsCreated, orphanedImages: [],
                                  cardGroups: state.cardGroups, unknownFields: [:])
        for index in projection.sessions.indices {
            projection.sessions[index].emptySince = nil
            projection.sessions[index].unknownFields.removeValue(forKey: "claudeCodeSessionId")
        }
        return projection
    }
}

package struct SyncLayout: Sendable {
    package let root: URL

    package init(folder: URL) {
        root = folder.appendingPathComponent("sync-v4", isDirectory: true)
    }

    package var devices: URL { root.appendingPathComponent("devices", isDirectory: true) }
    package var blobs: URL { root.appendingPathComponent("blobs", isDirectory: true) }

    package func deviceDirectory(_ id: UUID) -> URL {
        devices.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    package func deviceSnapshotsDirectory(_ id: UUID) -> URL {
        deviceDirectory(id).appendingPathComponent("snapshots", isDirectory: true)
    }

    package func deviceOpsDirectory(_ id: UUID) -> URL {
        deviceDirectory(id).appendingPathComponent("ops", isDirectory: true)
    }

    package static func snapshotFilename(seq: UInt64) -> String {
        String(format: "%08llu.json", seq)
    }

    package static func opFilename(seq: UInt64, tag: String) -> String {
        String(format: "%08llu-%@.json", seq, tag)
    }

    package func snapshotFile(_ id: UUID, seq: UInt64) -> URL {
        deviceSnapshotsDirectory(id).appendingPathComponent(Self.snapshotFilename(seq: seq))
    }

    package func snapshotFile(_ id: UUID, filename: String) -> URL {
        deviceSnapshotsDirectory(id).appendingPathComponent(filename)
    }

    package func opFile(_ id: UUID, filename: String) -> URL {
        deviceOpsDirectory(id).appendingPathComponent(filename)
    }

    package func blob(_ digest: String) -> URL {
        blobs.appendingPathComponent("\(digest).blob")
    }

    /// Performs a lightweight coordinated read on the parent sync folder so
    /// FileProvider-backed drives (such as Google Drive) can refresh directory
    /// listings before JotBaton inspects or creates `sync-v4`.
    package static func refreshParentFolder(_ folder: URL) {
        _ = try? SyncIO.coordinate(folder, writing: false) { _ in }
    }

    /// Only these children of the app's own sync folder are ever created.
    package func prepare() throws {
        for directory in [root, devices, blobs] {
            try ensureRegularDirectory(directory)
        }
    }

    /// Creates this device's immutable snapshot/op namespace safely.
    package func prepareDevice(_ id: UUID) throws {
        for directory in [deviceDirectory(id), deviceSnapshotsDirectory(id), deviceOpsDirectory(id)] {
            try ensureRegularDirectory(directory)
        }
    }

    private func ensureRegularDirectory(_ directory: URL) throws {
        if !FileManager.default.fileExists(atPath: directory.path) {
            try SyncIO.coordinate(directory, writing: true) { target in
                guard !FileManager.default.fileExists(atPath: target.path) else { return }
                do {
                    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
                } catch let error as NSError
                    where (error.domain == NSCocoaErrorDomain && error.code == NSFileWriteFileExistsError)
                        || (error.domain == NSPOSIXErrorDomain && error.code == Int(EEXIST)) {
                    // Concurrent creation by another thread or cloud materialization.
                }
            }
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: directory.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory else {
            throw CloudSyncError.message(L10n.tr("The sync folder must not contain symbolic links."))
        }
    }
}

package enum SyncCloud {
    package typealias Availability = SyncFileAvailability

    package static let defaultCompactionOpThreshold = 25
    package static let defaultCompactionOpBytesThreshold = 256 * 1024

    package enum LoadResult: Equatable, Sendable {
        /// Reconstructed device state (`fromCache` is true when no cloud files needed reading).
        case snapshot(SyncDeviceSnapshot, fromCache: Bool)
        /// One or more required snapshot/op files are not materialized locally yet.
        case waiting
        /// Written by a newer JotBaton; this build must not merge it.
        case newerFormat(deviceName: String)
        /// Device folder exists but has no snapshots or ops yet.
        case empty
        case invalid
    }

    package struct PublishOutcome: Equatable, Sendable {
        package let snapshot: SyncDeviceSnapshot
        package let relativeFilePath: String
        package let wroteSnapshot: Bool
        package let didWrite: Bool
    }

    private struct Header: Decodable {
        let formatVersion: Int
        let deviceID: UUID
        let deviceName: String
    }

    package static func exists(_ url: URL, provider: any StorageProvider = ICloudStorageProvider()) -> Bool {
        provider.exists(url)
    }

    package static func availability(_ url: URL, provider: any StorageProvider = ICloudStorageProvider()) -> Availability {
        provider.availability(url)
    }

    package static func listDevices(_ layout: SyncLayout, provider: any StorageProvider = ICloudStorageProvider()) throws -> [UUID] {
        try provider.listDevices(layout)
    }

    /// Loads a remote device's latest state.
    ///
    /// Fast paths avoid touching unchanged snapshot files:
    /// 1. When `base.seq >= latestCloudSeq`, returns `.snapshot(base, fromCache: true)` with zero reads.
    /// 2. When `ops/` contains a contiguous sequence `base.seq + 1 ... latestCloudSeq`,
    ///    reads ONLY those tiny immutable op files and applies them onto `base`.
    /// 3. Otherwise (first contact or after remote compaction), reads the latest
    ///    immutable snapshot plus any trailing ops with `seq > snapshot.seq`.
    package static func loadDevice(
        _ id: UUID,
        base: SyncDeviceSnapshot?,
        layout: SyncLayout,
        provider: any StorageProvider = ICloudStorageProvider()
    ) -> LoadResult {
        let snapshots: [SyncSeqFileEntry]
        let ops: [SyncSeqFileEntry]
        do {
            snapshots = try provider.listSnapshots(for: id, layout: layout)
            ops = try provider.listOps(for: id, layout: layout)
        } catch {
            return .invalid
        }

        guard !snapshots.isEmpty || !ops.isEmpty else { return .empty }

        let latestSnapshot = snapshots.last
        let maxSeq = max(latestSnapshot?.seq ?? 0, ops.last?.seq ?? 0)

        // Fast path 1: local base is already at or ahead of the cloud tip.
        if let base, base.deviceID == id, base.seq >= maxSeq {
            return .snapshot(base, fromCache: true)
        }

        // Fast path 2: contiguous incremental ops from base.seq + 1 ... maxSeq.
        if let base, base.deviceID == id,
           let incrementalOps = contiguousOps(in: ops, after: base.seq, through: maxSeq) {
            switch applyOps(incrementalOps, onto: base, deviceID: id, layout: layout, provider: provider) {
            case .snapshot(let rebuilt, let fromCache):
                return .snapshot(rebuilt, fromCache: fromCache)
            case .waiting:
                return .waiting
            case .newerFormat(let name):
                return .newerFormat(deviceName: name)
            case .missingMidRead:
                // Remote compaction deleted an op right before read; fall through to snapshot path.
                break
            case .invalid:
                return .invalid
            }
        }

        // Snapshot + trailing ops path.
        guard let latestSnapshot else {
            return .invalid
        }
        let trailingOps = ops.filter { $0.seq > latestSnapshot.seq }
        if !trailingOps.isEmpty,
           contiguousOps(in: trailingOps, after: latestSnapshot.seq, through: maxSeq) == nil {
            // A middle op hasn't arrived from the cloud provider yet; wait instead of corrupting state.
            return .waiting
        }
        let snapshotURL = layout.snapshotFile(id, filename: latestSnapshot.filename)
        let trailingURLs = trailingOps.map { layout.opFile(id, filename: $0.filename) }

        // Trigger downloads for every needed file before waiting, so they materialize in parallel.
        var anyWaiting = false
        for url in [snapshotURL] + trailingURLs {
            switch provider.availability(url) {
            case .missing: return .invalid
            case .downloading: anyWaiting = true
            case .ready: break
            }
        }
        if anyWaiting { return .waiting }

        let baseSnapshot: SyncDeviceSnapshot
        switch decodeSnapshot(at: snapshotURL, expectedID: id, expectedSeq: latestSnapshot.seq, provider: provider) {
        case .file(let snap): baseSnapshot = snap
        case .newerFormat(let name): return .newerFormat(deviceName: name)
        case .missing: return .waiting
        case .invalid: return .invalid
        }

        guard !trailingOps.isEmpty else {
            return .snapshot(baseSnapshot, fromCache: false)
        }
        switch applyOps(trailingOps, onto: baseSnapshot, deviceID: id, layout: layout, provider: provider) {
        case .snapshot(let rebuilt, let fromCache): return .snapshot(rebuilt, fromCache: fromCache)
        case .waiting: return .waiting
        case .newerFormat(let name): return .newerFormat(deviceName: name)
        case .missingMidRead: return .waiting
        case .invalid: return .invalid
        }
    }

    /// Writes a snapshot directly (primarily used by tests and explicit initialization).
    package static func writeSnapshot(
        _ snapshot: SyncDeviceSnapshot,
        layout: SyncLayout,
        provider: any StorageProvider = ICloudStorageProvider()
    ) throws {
        try layout.prepareDevice(snapshot.deviceID)
        let data = try SyncIO.encode(snapshot)
        try provider.writeData(data, to: layout.snapshotFile(snapshot.deviceID, seq: snapshot.seq), onlyIfMissing: false)
    }

    /// Writes one immutable op file directly (primarily used by tests).
    @discardableResult
    package static func writeOp(
        _ op: SyncDeviceOp,
        tag: String = String(UUID().uuidString.prefix(8)),
        layout: SyncLayout,
        provider: any StorageProvider = ICloudStorageProvider()
    ) throws -> String {
        try layout.prepareDevice(op.deviceID)
        let filename = SyncLayout.opFilename(seq: op.seq, tag: tag)
        let data = try SyncIO.encode(op)
        try provider.writeData(data, to: layout.opFile(op.deviceID, filename: filename), onlyIfMissing: true)
        return filename
    }

    /// Publishes this Mac's changes as either a small immutable op file or a
    /// compacted immutable snapshot when first initializing or when the op log
    /// exceeds compaction thresholds.
    package static func publish(
        previous: SyncDeviceSnapshot?,
        currentState: AppState,
        currentAssets: [String: SyncAssetDescriptor],
        deviceID: UUID,
        deviceName: String,
        now: Date = Date(),
        layout: SyncLayout,
        provider: any StorageProvider = ICloudStorageProvider(),
        compactionOpThreshold: Int = defaultCompactionOpThreshold,
        compactionOpBytesThreshold: Int = defaultCompactionOpBytesThreshold
    ) throws -> PublishOutcome {
        try layout.prepareDevice(deviceID)
        let existingSnapshots = try provider.listSnapshots(for: deviceID, layout: layout)
        let existingOps = try provider.listOps(for: deviceID, layout: layout)

        var candidate = SyncDeviceSnapshot(
            deviceID: deviceID,
            deviceName: deviceName,
            seq: previous?.seq ?? 1,
            writtenAt: now,
            state: currentState,
            assets: currentAssets
        )

        if let previous, !existingSnapshots.isEmpty,
           SyncDeviceOp.diff(from: previous, to: candidate) == nil {
            let latestRelPath: String
            if let lastOp = existingOps.last, lastOp.seq >= (existingSnapshots.last?.seq ?? 0) {
                latestRelPath = "ops/\(lastOp.filename)"
            } else if let lastSnap = existingSnapshots.last {
                latestRelPath = "snapshots/\(lastSnap.filename)"
            } else {
                latestRelPath = "snapshots/\(SyncLayout.snapshotFilename(seq: previous.seq))"
            }
            return PublishOutcome(snapshot: previous, relativeFilePath: latestRelPath, wroteSnapshot: false, didWrite: false)
        }

        let cloudMaxSeq = max(existingSnapshots.last?.seq ?? 0, existingOps.last?.seq ?? 0)
        let nextSeq = max(previous?.seq ?? 0, cloudMaxSeq) + 1
        candidate.seq = nextSeq

        let opsBytes = existingOps.reduce(Int64(0)) { sum, entry in
            let url = layout.opFile(deviceID, filename: entry.filename)
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + Int64(size)
        }

        let shouldCompact = previous == nil
            || existingSnapshots.isEmpty
            || (existingOps.count + 1) >= max(compactionOpThreshold, 1)
            || opsBytes >= Int64(compactionOpBytesThreshold)

        if shouldCompact {
            let filename = SyncLayout.snapshotFilename(seq: nextSeq)
            let data = try SyncIO.encode(candidate)
            try provider.writeData(data, to: layout.snapshotFile(deviceID, filename: filename), onlyIfMissing: false)
            // Delete obsolete snapshots & ops ONLY after the new snapshot is durably written.
            for oldSnap in existingSnapshots where oldSnap.seq < nextSeq {
                try? provider.deleteItem(at: layout.snapshotFile(deviceID, filename: oldSnap.filename))
            }
            for oldOp in existingOps where oldOp.seq <= nextSeq {
                try? provider.deleteItem(at: layout.opFile(deviceID, filename: oldOp.filename))
            }
            return PublishOutcome(
                snapshot: candidate,
                relativeFilePath: "snapshots/\(filename)",
                wroteSnapshot: true,
                didWrite: true
            )
        }

        guard let previous, let op = SyncDeviceOp.diff(from: previous, to: candidate) else {
            let latestSnap = existingSnapshots.last!
            return PublishOutcome(
                snapshot: candidate,
                relativeFilePath: "snapshots/\(latestSnap.filename)",
                wroteSnapshot: false,
                didWrite: false
            )
        }

        let tag = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8))
        let filename = SyncLayout.opFilename(seq: nextSeq, tag: tag)
        let data = try SyncIO.encode(op)
        try provider.writeData(data, to: layout.opFile(deviceID, filename: filename), onlyIfMissing: true)
        return PublishOutcome(
            snapshot: candidate,
            relativeFilePath: "ops/\(filename)",
            wroteSnapshot: false,
            didWrite: true
        )
    }

    /// `nil` when the provider does not report upload state. A reported upload
    /// failure (quota, server) is thrown so it can be shown, not waited on.
    package static func uploadState(_ url: URL, provider: any StorageProvider = ICloudStorageProvider()) throws -> Bool? {
        try provider.uploadState(url)
    }

    // MARK: - Load Helpers

    private enum SnapshotDecodeResult {
        case file(SyncDeviceSnapshot)
        case newerFormat(deviceName: String)
        case missing
        case invalid
    }

    private enum OpApplyResult {
        case snapshot(SyncDeviceSnapshot, fromCache: Bool)
        case waiting
        case newerFormat(deviceName: String)
        case missingMidRead
        case invalid
    }

    /// Selects one op per sequence number covering exactly `(startSeq + 1)...endSeq`,
    /// or `nil` if any sequence number is missing.
    private static func contiguousOps(
        in ops: [SyncSeqFileEntry],
        after startSeq: UInt64,
        through endSeq: UInt64
    ) -> [SyncSeqFileEntry]? {
        guard endSeq > startSeq else { return nil }
        var bySeq: [UInt64: SyncSeqFileEntry] = [:]
        for entry in ops where entry.seq > startSeq && entry.seq <= endSeq {
            // If duplicates somehow exist for one seq, pick deterministic sorted last.
            bySeq[entry.seq] = entry
        }
        var ordered: [SyncSeqFileEntry] = []
        ordered.reserveCapacity(Int(endSeq - startSeq))
        for seq in (startSeq + 1)...endSeq {
            guard let entry = bySeq[seq] else { return nil }
            ordered.append(entry)
        }
        return ordered
    }

    private static func decodeSnapshot(
        at url: URL,
        expectedID: UUID,
        expectedSeq: UInt64,
        provider: any StorageProvider
    ) -> SnapshotDecodeResult {
        let data: Data
        do {
            data = try provider.readData(at: url)
        } catch where CloudFileStatus.isMissingFileError(error) {
            return .missing
        } catch {
            return .invalid
        }
        guard data.count < 128_000_000 else { return .invalid }
        do {
            let header = try JSONDecoder().decode(Header.self, from: data)
            guard header.deviceID == expectedID else { return .invalid }
            guard header.formatVersion <= SyncFormat.currentVersion else {
                return .newerFormat(deviceName: header.deviceName)
            }
            let snap = try JSONDecoder().decode(SyncDeviceSnapshot.self, from: data)
            guard snap.seq == expectedSeq, isValidSnapshot(snap) else { return .invalid }
            return .file(snap)
        } catch {
            return .invalid
        }
    }

    private static func applyOps(
        _ entries: [SyncSeqFileEntry],
        onto base: SyncDeviceSnapshot,
        deviceID: UUID,
        layout: SyncLayout,
        provider: any StorageProvider
    ) -> OpApplyResult {
        var anyWaiting = false
        for entry in entries {
            let url = layout.opFile(deviceID, filename: entry.filename)
            switch provider.availability(url) {
            case .missing: return .missingMidRead
            case .downloading: anyWaiting = true
            case .ready: break
            }
        }
        if anyWaiting { return .waiting }

        var current = base
        for entry in entries {
            let url = layout.opFile(deviceID, filename: entry.filename)
            let data: Data
            do {
                data = try provider.readData(at: url)
            } catch where CloudFileStatus.isMissingFileError(error) {
                return .missingMidRead
            } catch {
                return .invalid
            }
            guard data.count < 32_000_000 else { return .invalid }
            do {
                let header = try JSONDecoder().decode(Header.self, from: data)
                guard header.deviceID == deviceID else { return .invalid }
                guard header.formatVersion <= SyncFormat.currentVersion else {
                    return .newerFormat(deviceName: header.deviceName)
                }
                let op = try JSONDecoder().decode(SyncDeviceOp.self, from: data)
                guard op.seq == entry.seq else { return .invalid }
                current = current.applying(op)
            } catch {
                return .invalid
            }
        }
        guard isValidSnapshot(current) else { return .invalid }
        return .snapshot(current, fromCache: false)
    }

    private static func isValidSnapshot(_ snap: SyncDeviceSnapshot) -> Bool {
        Set(snap.state.comments.map(\.id)).count == snap.state.comments.count
            && Set(snap.state.sessions.map(\.id)).count == snap.state.sessions.count
            && Set(snap.state.cardGroups.map(\.id)).count == snap.state.cardGroups.count
    }
}

/// This Mac's sync bookkeeping. Nothing here is required to recover data: losing
/// it only means the next merge has no base and resolves every difference by time.
package struct SyncRecord: Codable, Sendable {
    package var publishedDigest: String?
    package var publishedSeq: UInt64 = 0
    package var publishedFilePath: String?
    package var publishedAt: Date?
    package var lastSuccessAt: Date?
    package var lastBlobCleanupAt: Date?
    package var conflicts: [SyncConflict] = []
    package init() {}

    package init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        publishedDigest = try container.decodeIfPresent(String.self, forKey: .publishedDigest)
        publishedSeq = try container.decodeIfPresent(UInt64.self, forKey: .publishedSeq) ?? 0
        publishedFilePath = try container.decodeIfPresent(String.self, forKey: .publishedFilePath)
        publishedAt = try container.decodeIfPresent(Date.self, forKey: .publishedAt)
        lastSuccessAt = try container.decodeIfPresent(Date.self, forKey: .lastSuccessAt)
        lastBlobCleanupAt = try container.decodeIfPresent(Date.self, forKey: .lastBlobCleanupAt)
        conflicts = try container.decodeIfPresent([SyncConflict].self, forKey: .conflicts) ?? []
    }
}

package enum SyncLocalStore {
    package static let restorePointLimit = 10

    package static func directory(in root: URL) -> URL { root.appendingPathComponent("sync-v4", isDirectory: true) }
    private static func record(in root: URL) -> URL { directory(in: root).appendingPathComponent("record.json") }
    private static func published(in root: URL) -> URL { directory(in: root).appendingPathComponent("published.json") }
    private static func digests(in root: URL) -> URL { directory(in: root).appendingPathComponent("asset-digests.json") }
    private static func bases(in root: URL) -> URL { directory(in: root).appendingPathComponent("base", isDirectory: true) }
    private static func restorePoints(in root: URL) -> URL { directory(in: root).appendingPathComponent("restore-points", isDirectory: true) }

    private static func save<T: Encodable>(_ value: T, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SyncIO.encode(value).write(to: url, options: .atomic)
    }

    private static func load<T: Decodable>(_ type: T.Type, from url: URL) throws -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    package static func loadRecord(in root: URL) throws -> SyncRecord { try load(SyncRecord.self, from: record(in: root)) ?? SyncRecord() }
    package static func saveRecord(_ value: SyncRecord, in root: URL) throws { try save(value, to: record(in: root)) }

    package static func loadPublished(in root: URL) -> SyncDeviceSnapshot? {
        try? load(SyncDeviceSnapshot.self, from: published(in: root))
    }

    package static func savePublished(_ snapshot: SyncDeviceSnapshot, in root: URL) throws {
        try save(snapshot, to: published(in: root))
    }

    package static func clearPublished(in root: URL) {
        try? FileManager.default.removeItem(at: published(in: root))
    }

    package static func loadDigests(in root: URL) -> [String: SyncAssets.CachedDigest] {
        (try? load([String: SyncAssets.CachedDigest].self, from: digests(in: root))) ?? [:]
    }
    package static func saveDigests(_ value: [String: SyncAssets.CachedDigest], in root: URL) throws { try save(value, to: digests(in: root)) }

    /// The copy of a device's state this Mac last merged: the three-way base
    /// and incremental op-log anchor.
    package static func loadBase(_ id: UUID, in root: URL) -> SyncDeviceSnapshot? {
        try? load(SyncDeviceSnapshot.self, from: bases(in: root).appendingPathComponent("\(id.uuidString).json"))
    }
    package static func saveBase(_ snapshot: SyncDeviceSnapshot, in root: URL) throws {
        try save(snapshot, to: bases(in: root).appendingPathComponent("\(snapshot.deviceID.uuidString).json"))
    }

    /// Clears cached three-way bases and published snapshot when switching sync
    /// providers or folders so the new destination initializes cleanly.
    package static func clearBases(in root: URL) {
        let dir = bases(in: root)
        if FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.removeItem(at: dir)
        }
        clearPublished(in: root)
    }

    /// The complete local document before a merge changed it, newest kept last.
    package static func saveRestorePoint(_ state: AppState, at date: Date = Date(), in root: URL) throws {
        let directory = restorePoints(in: root)
        let name = "\(Int64(date.timeIntervalSince1970 * 1000)).json"
        try save(state, to: directory.appendingPathComponent(name))
        let files = try restorePointFiles(in: root)
        for file in files.dropLast(restorePointLimit) { try? FileManager.default.removeItem(at: file) }
    }

    package static func hasRestorePoint(in root: URL) -> Bool {
        !((try? restorePointFiles(in: root)) ?? []).isEmpty
    }

    package static func latestRestorePoint(in root: URL) throws -> (url: URL, state: AppState)? {
        guard let url = try restorePointFiles(in: root).last,
              let state = try load(AppState.self, from: url) else { return nil }
        return (url, state)
    }

    private static func restorePointFiles(in root: URL) throws -> [URL] {
        let directory = restorePoints(in: root)
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" && Int64($0.deletingPathExtension().lastPathComponent) != nil }
            .sorted { Int64($0.deletingPathExtension().lastPathComponent)! < Int64($1.deletingPathExtension().lastPathComponent)! }
    }
}
