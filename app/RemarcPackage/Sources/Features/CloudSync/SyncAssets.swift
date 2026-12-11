import CoreLocalization
import CorePlatform
import FeatureComments
import Foundation

/// Image files travel as content-addressed blobs: each distinct active image is
/// uploaded once and never rewritten.
///
/// - Plain screenshots / attachments upload `<UUID>.png` as one blob.
/// - Annotated screenshots upload ONLY `<UUID>.base.png` as one blob and inline
///   the vector marks into `SyncAssetDescriptor`; receiving Macs render `<UUID>.png`
///   deterministically on disk and bind `<UUID>.marks.json` to the local PNG hash.
/// - Soft-deleted (History) comments never pin cloud blobs; local files stay on
///   disk for history retention, while cloud blobs expire via GC after the grace window.
package enum SyncAssets {
    package static let blobGracePeriod: TimeInterval = 24 * 60 * 60
    package static let manualBlobGracePeriod: TimeInterval = 5 * 60
    package static let blobCleanupInterval: TimeInterval = 6 * 60 * 60
    package static let staleDeviceTTL: TimeInterval = 14 * 24 * 60 * 60
    package static let maxInlineMarksBytes = 512 * 1024

    /// Renders `(flattenedPNG, marksJSON)` locally from `(basePNGData, marksVersion, marksItemsJSON)`.
    package typealias AnnotatedImageRenderer = @Sendable (Data, Int, String) throws -> (flattenedPNG: Data, marksJSON: Data)

    package struct CachedDigest: Codable, Equatable, Sendable {
        let size: Int
        let modified: Date
        let digest: String
    }

    package struct CleanupOutcome: Equatable, Sendable {
        package let deletedCount: Int
        package let deletedBytes: Int64
        package let remainingCount: Int
        package let remainingBytes: Int64

        package init(deletedCount: Int, deletedBytes: Int64, remainingCount: Int, remainingBytes: Int64) {
            self.deletedCount = deletedCount
            self.deletedBytes = deletedBytes
            self.remainingCount = remainingCount
            self.remainingBytes = remainingBytes
        }
    }

    private struct RawMarksDocument: Decodable {
        let version: Int
        let imageFingerprint: String
        let items: [JSONValue]
    }

    private static let suffixes = [".base.png", ".marks.json", ".png"]

    /// SHA-256 hex digest (64 lowercase hexadecimal characters).
    package static func isValidBlobDigest(_ digest: String) -> Bool {
        digest.count == 64 && digest.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }
    }

    /// The only paths sync reads or writes: `images/<UUID>` plus a known suffix.
    package static func isValidPath(_ path: String) -> Bool {
        guard path.hasPrefix("images/") else { return false }
        let name = String(path.dropFirst(7))
        for suffix in suffixes where name.hasSuffix(suffix) {
            return UUID(uuidString: String(name.dropLast(suffix.count))) != nil
        }
        return false
    }

    /// Primary screenshot/attachment paths (`images/<UUID>.png`, never sidecars).
    package static func isValidPrimaryPath(_ path: String) -> Bool {
        isValidPath(path) && path.hasSuffix(".png") && !path.hasSuffix(".base.png")
    }

    package static func basePath(for primaryPath: String) -> String {
        String(primaryPath.dropLast(4)) + ".base.png"
    }

    package static func marksPath(for primaryPath: String) -> String {
        String(primaryPath.dropLast(4)) + ".marks.json"
    }

    /// Active primary image paths referenced by non-deleted comments only.
    /// Soft-deleted history comments keep their local images for retention,
    /// without pinning cloud blobs across devices.
    package static func activeImagePaths(referencedBy state: AppState) -> Set<String> {
        var paths = Set<String>()
        for comment in state.comments where !comment.isDeleted {
            for path in comment.attachments + [comment.type.imagePath].compactMap({ $0 })
            where isValidPrimaryPath(path) {
                paths.insert(path)
            }
        }
        return paths
    }

    /// Builds lean active asset descriptors for this Mac. Unchanged files reuse
    /// cached SHA-256 digests so a sync pass never re-hashes untouched screenshots.
    package static func manifest(
        for state: AppState,
        root: URL,
        cache: inout [String: CachedDigest]
    ) -> [String: SyncAssetDescriptor] {
        var manifest: [String: SyncAssetDescriptor] = [:]
        var touchedCachePaths = Set<String>()

        for path in activeImagePaths(referencedBy: state) {
            guard let pngDigest = cachedDigest(for: path, root: root, cache: &cache) else { continue }
            touchedCachePaths.insert(path)

            let baseRel = basePath(for: path)
            let marksRel = marksPath(for: path)
            if let annotated = annotatedDescriptor(
                pngDigest: pngDigest,
                basePath: baseRel,
                marksPath: marksRel,
                root: root,
                cache: &cache
            ) {
                touchedCachePaths.insert(baseRel)
                manifest[path] = annotated
            } else {
                manifest[path] = SyncAssetDescriptor(blobDigest: pngDigest)
            }
        }

        cache = cache.filter { touchedCachePaths.contains($0.key) }
        return manifest
    }

    /// Uploads blobs other Macs do not have yet. Existing blobs are never touched.
    package static func upload(
        _ manifest: [String: SyncAssetDescriptor],
        root: URL,
        layout: SyncLayout,
        provider: any StorageProvider = ICloudStorageProvider()
    ) throws {
        var checked = Set<String>()
        for (path, descriptor) in manifest {
            guard isValidPrimaryPath(path), isValidBlobDigest(descriptor.blobDigest) else { continue }
            guard checked.insert(descriptor.blobDigest).inserted else { continue }
            guard !provider.exists(layout.blob(descriptor.blobDigest)) else { continue }

            let sourcePath = descriptor.isAnnotated ? basePath(for: path) : path
            let data = try Data(contentsOf: root.appendingPathComponent(sourcePath), options: .mappedIfSafe)
            // Edited since it was hashed: the next pass publishes the new bytes.
            guard SyncIO.digest(data) == descriptor.blobDigest else { continue }
            try provider.writeData(data, to: layout.blob(descriptor.blobDigest), onlyIfMissing: true)
        }
    }

    /// Which active images to take from the other Mac, using the same three-way
    /// decision rule as document fields.
    package static func plan(
        local: [String: SyncAssetDescriptor],
        remote: [String: SyncAssetDescriptor],
        base: [String: SyncAssetDescriptor]?,
        referenced: Set<String>,
        localWinsTie: Bool
    ) -> [String: SyncAssetDescriptor] {
        var plan: [String: SyncAssetDescriptor] = [:]
        for (path, theirs) in remote where referenced.contains(path) && isValidPrimaryPath(path) {
            guard isValidBlobDigest(theirs.blobDigest) else { continue }
            guard let mine = local[path] else { plan[path] = theirs; continue }
            guard mine != theirs else { continue }
            let localChanged = base?[path] != mine
            let remoteChanged = base?[path] != theirs
            if !localChanged || (remoteChanged && !localWinsTie) { plan[path] = theirs }
        }
        return plan
    }

    /// Installs planned images whose blobs are ready and returns primary paths
    /// still waiting for the cloud provider. A missing image never fails a merge.
    package static func install(
        _ plan: [String: SyncAssetDescriptor],
        root: URL,
        layout: SyncLayout,
        provider: any StorageProvider = ICloudStorageProvider(),
        renderAnnotatedImage: AnnotatedImageRenderer? = nil
    ) throws -> Set<String> {
        guard !plan.isEmpty else { return [] }
        let images = root.appendingPathComponent("images", isDirectory: true)
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        guard try images.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw CloudSyncError.message(L10n.tr("The local images folder must not be a symbolic link."))
        }
        var waiting = Set<String>()
        for (path, descriptor) in plan where isValidPrimaryPath(path) && isValidBlobDigest(descriptor.blobDigest) {
            let blob = layout.blob(descriptor.blobDigest)
            guard provider.availability(blob) == .ready else { waiting.insert(path); continue }
            let data = try provider.readData(at: blob)
            guard SyncIO.digest(data) == descriptor.blobDigest else { waiting.insert(path); continue }

            let primaryURL = root.appendingPathComponent(path)
            let baseURL = root.appendingPathComponent(basePath(for: path))
            let marksURL = root.appendingPathComponent(marksPath(for: path))

            if let version = descriptor.marksVersion, let itemsJSON = descriptor.marksItemsJSON {
                if let renderer = renderAnnotatedImage,
                   let rendered = try? renderer(data, version, itemsJSON) {
                    try rendered.flattenedPNG.write(to: primaryURL, options: .atomic)
                    try data.write(to: baseURL, options: .atomic)
                    try rendered.marksJSON.write(to: marksURL, options: .atomic)
                } else {
                    // Fallback when no graphics renderer is available or marks fail to render:
                    // keep the base image readable and clear stale sidecars.
                    try data.write(to: primaryURL, options: .atomic)
                    try? FileManager.default.removeItem(at: baseURL)
                    try? FileManager.default.removeItem(at: marksURL)
                }
            } else {
                try data.write(to: primaryURL, options: .atomic)
                try? FileManager.default.removeItem(at: baseURL)
                try? FileManager.default.removeItem(at: marksURL)
            }
        }
        return waiting
    }

    /// Absolute paths from older builds cannot travel between Macs. Copies each
    /// such image family into the images folder and returns old → new paths.
    package static func localizeLegacyPaths(in state: AppState, root: URL) throws -> [String: String] {
        let fm = FileManager.default
        var mapping: [String: String] = [:]
        for comment in state.comments {
            for path in comment.attachments + [comment.type.imagePath].compactMap({ $0 })
            where path.hasPrefix("/") && mapping[path] == nil && fm.fileExists(atPath: path) {
                let name = UUID().uuidString
                let source = URL(fileURLWithPath: path).deletingPathExtension()
                let images = root.appendingPathComponent("images", isDirectory: true)
                try fm.createDirectory(at: images, withIntermediateDirectories: true)
                try fm.copyItem(at: URL(fileURLWithPath: path), to: images.appendingPathComponent("\(name).png"))
                for suffix in ["base.png", "marks.json"] {
                    let sidecar = source.appendingPathExtension(suffix)
                    if fm.fileExists(atPath: sidecar.path) {
                        try fm.copyItem(at: sidecar, to: images.appendingPathComponent("\(name).\(suffix)"))
                    }
                }
                mapping[path] = "images/\(name).png"
            }
        }
        return mapping
    }

    package static func applying(_ mapping: [String: String], to state: AppState) -> AppState {
        guard !mapping.isEmpty else { return state }
        var state = state
        for index in state.comments.indices {
            if let path = state.comments[index].type.imagePath, let mapped = mapping[path] {
                state.comments[index].type = .screenshot(imagePath: mapped)
            }
            state.comments[index].attachments = state.comments[index].attachments.map { mapping[$0] ?? $0 }
        }
        return state
    }

    /// Pure decision rule for blob garbage collection: a blob is eligible only
    /// when every device in `devices/` was readable in this pass, no active
    /// (non-stale) device references its digest, and its timestamp is older than
    /// `gracePeriod`.
    package static func unreferencedBlobs(
        existing: [SyncBlobEntry],
        referencedDigests: Set<String>,
        allDevicesReadable: Bool,
        now: Date,
        gracePeriod: TimeInterval = blobGracePeriod
    ) -> [String] {
        guard allDevicesReadable else { return [] }
        let cutoff = now.addingTimeInterval(-gracePeriod)
        return existing.compactMap { entry in
            guard isValidBlobDigest(entry.digest),
                  !referencedDigests.contains(entry.digest),
                  let createdAt = entry.createdAt,
                  createdAt <= cutoff else { return nil }
            return entry.digest
        }.sorted()
    }

    /// Pure decision rule for cloud-provider conflict blob duplicates (such as
    /// `<digest> (1).blob` or `<digest> 2.blob`): eligible when every device was
    /// readable, the duplicate is older than `gracePeriod`, and either the
    /// canonical `<digest>.blob` already exists or no active device references it.
    package static func removableConflictBlobs(
        conflicts: [SyncConflictBlobEntry],
        existingDigests: Set<String>,
        referencedDigests: Set<String>,
        allDevicesReadable: Bool,
        now: Date,
        gracePeriod: TimeInterval = blobGracePeriod
    ) -> [SyncConflictBlobEntry] {
        guard allDevicesReadable else { return [] }
        let cutoff = now.addingTimeInterval(-gracePeriod)
        return conflicts.filter { entry in
            guard let createdAt = entry.createdAt, createdAt <= cutoff else { return false }
            return existingDigests.contains(entry.digest) || !referencedDigests.contains(entry.digest)
        }.sorted { $0.filename < $1.filename }
    }

    /// Deletes unreferenced blobs and redundant conflict duplicate blobs older
    /// than `gracePeriod` and returns before/after counts and byte totals.
    /// Best-effort per file.
    @discardableResult
    package static func cleanupBlobs(
        referencedDigests: Set<String>,
        allDevicesReadable: Bool,
        layout: SyncLayout,
        provider: any StorageProvider = ICloudStorageProvider(),
        now: Date = Date(),
        gracePeriod: TimeInterval = blobGracePeriod
    ) throws -> CleanupOutcome {
        let existing = try provider.listBlobs(layout)
        let totalBytes = existing.reduce(Int64(0)) { $0 + $1.size }
        guard allDevicesReadable else {
            return CleanupOutcome(deletedCount: 0, deletedBytes: 0, remainingCount: existing.count, remainingBytes: totalBytes)
        }
        let victims = Set(unreferencedBlobs(
            existing: existing,
            referencedDigests: referencedDigests,
            allDevicesReadable: allDevicesReadable,
            now: now,
            gracePeriod: gracePeriod
        ))
        var canonicalDeletedCount = 0
        var canonicalDeletedBytes: Int64 = 0
        var deletedCanonicalDigests = Set<String>()
        for entry in existing where victims.contains(entry.digest) {
            do {
                try provider.deleteItem(at: layout.blob(entry.digest))
                canonicalDeletedCount += 1
                canonicalDeletedBytes += entry.size
                deletedCanonicalDigests.insert(entry.digest)
            } catch {
                debugLog("CloudSync: Failed to delete unreferenced blob \(entry.digest.prefix(12)): \(error)")
            }
        }

        let remainingDigests = Set(existing.map(\.digest)).subtracting(deletedCanonicalDigests)
        let conflictEntries = (try? provider.listConflictBlobs(layout)) ?? []
        let conflictVictims = removableConflictBlobs(
            conflicts: conflictEntries,
            existingDigests: remainingDigests,
            referencedDigests: referencedDigests,
            allDevicesReadable: allDevicesReadable,
            now: now,
            gracePeriod: gracePeriod
        )
        var conflictDeletedCount = 0
        var conflictDeletedBytes: Int64 = 0
        for entry in conflictVictims {
            do {
                try provider.deleteItem(at: layout.blobs.appendingPathComponent(entry.filename))
                conflictDeletedCount += 1
                conflictDeletedBytes += entry.size
            } catch {
                debugLog("CloudSync: Failed to delete conflict blob \(entry.filename): \(error)")
            }
        }

        return CleanupOutcome(
            deletedCount: canonicalDeletedCount + conflictDeletedCount,
            deletedBytes: canonicalDeletedBytes + conflictDeletedBytes,
            remainingCount: max(0, existing.count - canonicalDeletedCount),
            remainingBytes: max(0, totalBytes - canonicalDeletedBytes)
        )
    }

    // MARK: - Helpers

    private static func cachedDigest(
        for relativePath: String,
        root: URL,
        cache: inout [String: CachedDigest]
    ) -> String? {
        let url = root.appendingPathComponent(relativePath)
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
              values.isRegularFile == true,
              let size = values.fileSize,
              let modified = values.contentModificationDate else { return nil }
        if let cached = cache[relativePath], cached.size == size, cached.modified == modified {
            return cached.digest
        }
        guard let digest = try? SyncIO.fileDigest(url) else { return nil }
        cache[relativePath] = CachedDigest(size: size, modified: modified, digest: digest)
        return digest
    }

    private static func annotatedDescriptor(
        pngDigest: String,
        basePath: String,
        marksPath: String,
        root: URL,
        cache: inout [String: CachedDigest]
    ) -> SyncAssetDescriptor? {
        let marksURL = root.appendingPathComponent(marksPath)
        guard let marksValues = try? marksURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              marksValues.isRegularFile == true,
              let marksSize = marksValues.fileSize,
              marksSize > 0, marksSize <= maxInlineMarksBytes,
              let marksData = try? Data(contentsOf: marksURL),
              let raw = try? JSONDecoder().decode(RawMarksDocument.self, from: marksData),
              raw.imageFingerprint == pngDigest,
              let baseDigest = cachedDigest(for: basePath, root: root, cache: &cache),
              let canonicalItemsData = try? SyncIO.encode(raw.items),
              canonicalItemsData.count <= maxInlineMarksBytes,
              let canonicalItemsJSON = String(data: canonicalItemsData, encoding: .utf8) else {
            return nil
        }
        return SyncAssetDescriptor(
            blobDigest: baseDigest,
            marksVersion: raw.version,
            marksItemsJSON: canonicalItemsJSON
        )
    }
}
