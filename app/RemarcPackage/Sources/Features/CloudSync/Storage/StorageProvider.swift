import CoreLocalization
import CorePlatform
import Darwin
import Foundation

package enum StorageProviderKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case iCloud
    case localFolder

    package var id: String { rawValue }
}

package enum SyncFileAvailability: Equatable, Sendable {
    case ready
    case downloading
    case missing
}

package struct SyncBlobEntry: Equatable, Sendable {
    package let digest: String
    package let createdAt: Date?
    package let size: Int64

    package init(digest: String, createdAt: Date?, size: Int64 = 0) {
        self.digest = digest
        self.createdAt = createdAt
        self.size = size
    }
}

package struct SyncConflictBlobEntry: Equatable, Sendable {
    package let filename: String
    package let digest: String
    package let createdAt: Date?
    package let size: Int64

    package init(filename: String, digest: String, createdAt: Date?, size: Int64 = 0) {
        self.filename = filename
        self.digest = digest
        self.createdAt = createdAt
        self.size = size
    }
}

package struct SyncSeqFileEntry: Equatable, Sendable, Comparable {
    package let seq: UInt64
    package let filename: String

    package init(seq: UInt64, filename: String) {
        self.seq = seq
        self.filename = filename
    }

    package static func < (lhs: SyncSeqFileEntry, rhs: SyncSeqFileEntry) -> Bool {
        if lhs.seq != rhs.seq { return lhs.seq < rhs.seq }
        return lhs.filename < rhs.filename
    }
}

/// Abstracts where `sync-v4` device snapshots/ops and content-addressed blobs live,
/// so the merge engine and coordinator stay identical across iCloud Drive,
/// Google Drive (FileProvider), Syncthing, and other local sync folders.
package protocol StorageProvider: Sendable {
    var kind: StorageProviderKind { get }
    var supportsSystemCloudSettings: Bool { get }
    func connect(createIfMissing: Bool, verifyWriteAccess: Bool) throws -> URL
    func exists(_ url: URL) -> Bool
    func availability(_ url: URL) -> SyncFileAvailability
    func listDevices(_ layout: SyncLayout) throws -> [UUID]
    func listSnapshots(for deviceID: UUID, layout: SyncLayout) throws -> [SyncSeqFileEntry]
    func listOps(for deviceID: UUID, layout: SyncLayout) throws -> [SyncSeqFileEntry]
    func listBlobs(_ layout: SyncLayout) throws -> [SyncBlobEntry]
    func readData(at url: URL) throws -> Data
    func writeData(_ data: Data, to url: URL, onlyIfMissing: Bool) throws
    func deleteItem(at url: URL) throws
    /// `nil` when the underlying storage does not report cloud upload state
    /// (for example Syncthing or an ordinary local folder). Throws on a
    /// provider-reported upload error (such as quota or network failure).
    func uploadState(_ url: URL) throws -> Bool?
}

extension StorageProvider {
    package func listConflictBlobs(_ layout: SyncLayout) throws -> [SyncConflictBlobEntry] {
        try CloudFileStatus.listConflictBlobs(in: layout.blobs, includeICloudPlaceholders: kind == .iCloud)
    }

    package func listDuplicateFolders(in folder: URL, layout: SyncLayout) -> [String] {
        CloudFileStatus.listDuplicateFolders(in: folder, layout: layout)
    }
}

/// Snapshot of a file's cloud/FileProvider status, decoupled from Foundation
/// I/O so both iCloud placeholders and Google Drive FileProvider dataless
/// states can be evaluated and unit-tested deterministically.
package struct CloudItemState: Equatable, Sendable {
    package let exists: Bool
    package let hasICloudPlaceholder: Bool
    package let isUbiquitous: Bool
    package let downloadingStatus: URLUbiquitousItemDownloadingStatus?
    package let isDownloading: Bool
    package let isDataless: Bool
    package let isUploaded: Bool?
    package let uploadingError: NSError?

    package init(exists: Bool, hasICloudPlaceholder: Bool = false, isUbiquitous: Bool = false,
                 downloadingStatus: URLUbiquitousItemDownloadingStatus? = nil,
                 isDownloading: Bool = false, isDataless: Bool = false,
                 isUploaded: Bool? = nil, uploadingError: NSError? = nil) {
        self.exists = exists
        self.hasICloudPlaceholder = hasICloudPlaceholder
        self.isUbiquitous = isUbiquitous
        self.downloadingStatus = downloadingStatus
        self.isDownloading = isDownloading
        self.isDataless = isDataless
        self.isUploaded = isUploaded
        self.uploadingError = uploadingError
    }
}

/// Shared cloud/FileProvider status inspection used by both iCloud Drive and
/// macOS FileProvider-backed folders (such as Google Drive for Desktop under
/// `~/Library/CloudStorage/GoogleDrive-*`, OneDrive, and Dropbox).
package enum CloudFileStatus {
    package static func iCloudPlaceholder(for url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
    }

    /// Checks the APFS `SF_DATALESS` flag via `lstat`, which inspects metadata
    /// without triggering synchronous FileProvider materialization (Apple TN3150).
    package static func isDataless(_ url: URL) -> Bool {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return false }
        return (st.st_flags & UInt32(SF_DATALESS)) != 0
    }

    package static func inspect(_ url: URL, checksICloudPlaceholder: Bool) -> CloudItemState {
        let fm = FileManager.default
        let exists = fm.fileExists(atPath: url.path)
        let hasPlaceholder = !exists && checksICloudPlaceholder
            && fm.fileExists(atPath: iCloudPlaceholder(for: url).path)
        guard exists else {
            return CloudItemState(exists: false, hasICloudPlaceholder: hasPlaceholder)
        }
        let keys: Set<URLResourceKey> = [
            .isUbiquitousItemKey,
            .ubiquitousItemDownloadingStatusKey,
            .ubiquitousItemIsDownloadingKey,
            .ubiquitousItemIsUploadedKey,
            .ubiquitousItemUploadingErrorKey,
        ]
        let values = try? url.resourceValues(forKeys: keys)
        return CloudItemState(
            exists: true,
            hasICloudPlaceholder: false,
            isUbiquitous: values?.isUbiquitousItem == true,
            downloadingStatus: values?.ubiquitousItemDownloadingStatus,
            isDownloading: values?.ubiquitousItemIsDownloading == true,
            isDataless: isDataless(url),
            isUploaded: values?.ubiquitousItemIsUploaded,
            uploadingError: values?.ubiquitousItemUploadingError as NSError?
        )
    }

    /// Evaluates whether a file is readable locally. Requests an asynchronous
    /// download whenever a newer or unmaterialized version is only in the cloud
    /// (covering both iCloud `.icloud` placeholders and FileProvider dataless
    /// placeholders used by Google Drive for Desktop).
    package static func availability(for state: CloudItemState, startDownload: () -> Void) -> SyncFileAvailability {
        guard state.exists else {
            guard state.hasICloudPlaceholder else { return .missing }
            startDownload()
            return .downloading
        }
        if state.isUbiquitous {
            if let status = state.downloadingStatus {
                if status != .current { startDownload() }
                if status == .notDownloaded { return .downloading }
            } else if state.isDownloading {
                return .downloading
            }
        }
        if state.isDataless {
            startDownload()
            return .downloading
        }
        return .ready
    }

    package static func availability(_ url: URL, checksICloudPlaceholder: Bool) -> SyncFileAvailability {
        let state = inspect(url, checksICloudPlaceholder: checksICloudPlaceholder)
        return availability(for: state) {
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        }
    }

    /// Evaluates FileProvider / iCloud upload state. Returns `nil` for plain
    /// local folders (e.g. Syncthing) where the OS does not track cloud uploads.
    package static func uploadState(for state: CloudItemState) throws -> Bool? {
        guard state.isUbiquitous else { return nil }
        if state.isUploaded == true { return true }
        if let error = state.uploadingError { throw error }
        return state.isUploaded
    }

    package static func uploadState(_ url: URL) throws -> Bool? {
        try uploadState(for: inspect(url, checksICloudPlaceholder: false))
    }

    package static func isMissingFileError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain
            && (nsError.code == NSFileNoSuchFileError || nsError.code == NSFileReadNoSuchFileError) {
            return true
        }
        if nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(ENOENT) { return true }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
            return isMissingFileError(underlying)
        }
        return false
    }

    package static func deleteCoordinated(_ url: URL) throws {
        do {
            try SyncIO.coordinate(url, writing: true, deleting: true) { target in
                do {
                    try FileManager.default.removeItem(at: target)
                } catch where isMissingFileError(error) {
                    return
                }
            }
        } catch where isMissingFileError(error) {
            return
        }
    }

    /// Lists `<UUID>` device subdirectories under `sync-v4/devices/`, ignoring
    /// symlinks, hidden entries, and third-party conflict artifacts.
    package static func listDeviceDirectories(in directory: URL) throws -> [UUID] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)
        } catch where isMissingFileError(error) {
            return []
        }
        return urls.compactMap { url in
            let name = url.lastPathComponent
            guard !name.hasPrefix("."), let id = UUID(uuidString: name) else { return nil }
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isSymbolicLink != true,
                  values.isDirectory == true else { return nil }
            return id
        }.sorted { $0.uuidString < $1.uuidString }
    }

    /// Lists immutable sequence-numbered JSON files (`<8-digit-seq>.json` for snapshots
    /// or `<8-digit-seq>-<tag>.json` for ops), deduplicating iCloud placeholders and
    /// ignoring temp/conflict sidecars.
    package static func listSeqFiles(
        in directory: URL,
        includeICloudPlaceholders: Bool,
        requiresTag: Bool
    ) throws -> [SyncSeqFileEntry] {
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        } catch where isMissingFileError(error) {
            return []
        }
        var seen = Set<String>()
        var entries: [SyncSeqFileEntry] = []
        for raw in names {
            var name = raw
            if includeICloudPlaceholders, name.hasPrefix("."), name.hasSuffix(".icloud") {
                name = String(name.dropFirst().dropLast(7))
            } else if name.hasPrefix(".") {
                continue
            }
            guard name.hasSuffix(".json") else { continue }
            let stem = String(name.dropLast(5))
            let seq: UInt64
            if requiresTag {
                let parts = stem.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count == 2,
                      !parts[0].isEmpty, parts[0].allSatisfy(\.isASCII),
                      let parsed = UInt64(parts[0]), parsed > 0,
                      !parts[1].isEmpty,
                      parts[1].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { continue }
                seq = parsed
            } else {
                guard !stem.isEmpty, stem.allSatisfy({ $0.isASCII && $0.isNumber }),
                      let parsed = UInt64(stem), parsed > 0 else { continue }
                seq = parsed
            }
            guard seen.insert(name).inserted else { continue }
            entries.append(SyncSeqFileEntry(seq: seq, filename: name))
        }
        return entries.sorted()
    }

    /// Scans `blobs/` using metadata keys only (no FileProvider materialization).
    /// Takes `max(creationDate, contentModificationDate)` so preserved old mtimes
    /// or newly copied blobs both respect the grace period conservatively.
    package static func listBlobs(in directory: URL, includeICloudPlaceholders: Bool) throws -> [SyncBlobEntry] {
        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .creationDateKey,
            .contentModificationDateKey,
            .fileSizeKey,
        ]
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)
        } catch where isMissingFileError(error) {
            return []
        }
        var entriesByDigest: [String: SyncBlobEntry] = [:]
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isSymbolicLink != true,
                  values.isRegularFile == true else { continue }
            var name = url.lastPathComponent
            if includeICloudPlaceholders, name.hasPrefix("."), name.hasSuffix(".icloud") {
                name = String(name.dropFirst().dropLast(7))
            } else if name.hasPrefix(".") {
                continue
            }
            guard name.hasSuffix(".blob") else { continue }
            let digest = String(name.dropLast(5))
            guard SyncAssets.isValidBlobDigest(digest) else { continue }
            let timestamp = [values.creationDate, values.contentModificationDate].compactMap { $0 }.max()
            let size = Int64(values.fileSize ?? 0)
            if let existing = entriesByDigest[digest] {
                let mergedDate: Date?
                switch (existing.createdAt, timestamp) {
                case let (lhs?, rhs?): mergedDate = max(lhs, rhs)
                case (nil, _), (_, nil): mergedDate = nil
                }
                entriesByDigest[digest] = SyncBlobEntry(digest: digest, createdAt: mergedDate, size: max(existing.size, size))
            } else {
                entriesByDigest[digest] = SyncBlobEntry(digest: digest, createdAt: timestamp, size: size)
            }
        }
        return entriesByDigest.values.sorted { $0.digest < $1.digest }
    }

    /// Extracts the canonical 64-char hex digest from a cloud-provider conflict
    /// duplicate blob filename such as `<digest> (1).blob`, `<digest> 2.blob`,
    /// or `<digest>.sync-conflict-....blob`. Canonical `<digest>.blob` and
    /// unrelated files return `nil`.
    package static func conflictBlobDigest(for filename: String) -> String? {
        guard !filename.hasPrefix("."), filename.hasSuffix(".blob") else { return nil }
        let stem = String(filename.dropLast(5))
        guard stem.count > 64 else { return nil }
        let digest = String(stem.prefix(64))
        guard SyncAssets.isValidBlobDigest(digest) else { return nil }
        let suffix = stem.dropFirst(64)
        guard isConflictSuffix(suffix) else { return nil }
        return digest
    }

    /// Scans `blobs/` for cloud-provider conflict duplicate blob files using
    /// metadata keys only (no FileProvider materialization).
    package static func listConflictBlobs(in directory: URL, includeICloudPlaceholders: Bool) throws -> [SyncConflictBlobEntry] {
        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .creationDateKey,
            .contentModificationDateKey,
            .fileSizeKey,
        ]
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)
        } catch where isMissingFileError(error) {
            return []
        }
        var entriesByFilename: [String: SyncConflictBlobEntry] = [:]
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isSymbolicLink != true,
                  values.isRegularFile == true else { continue }
            var name = url.lastPathComponent
            if includeICloudPlaceholders, name.hasPrefix("."), name.hasSuffix(".icloud") {
                name = String(name.dropFirst().dropLast(7))
            } else if name.hasPrefix(".") {
                continue
            }
            guard let digest = conflictBlobDigest(for: name) else { continue }
            let timestamp = [values.creationDate, values.contentModificationDate].compactMap { $0 }.max()
            let size = Int64(values.fileSize ?? 0)
            if let existing = entriesByFilename[name] {
                let mergedDate: Date?
                switch (existing.createdAt, timestamp) {
                case let (lhs?, rhs?): mergedDate = max(lhs, rhs)
                case (nil, _), (_, nil): mergedDate = nil
                }
                entriesByFilename[name] = SyncConflictBlobEntry(filename: name, digest: digest, createdAt: mergedDate, size: max(existing.size, size))
            } else {
                entriesByFilename[name] = SyncConflictBlobEntry(filename: name, digest: digest, createdAt: timestamp, size: size)
            }
        }
        return entriesByFilename.values.sorted { $0.filename < $1.filename }
    }

    /// Detects duplicate sync directories created by cloud providers such as
    /// Google Drive (`sync-v4 2`, `sync-v4 (1)`, `devices 2`, `<UUID> 2`) or
    /// Syncthing (`sync-v4.sync-conflict-...`). Only checks regular directories;
    /// legacy `sync-v3`, unrelated folders, and hidden items are ignored.
    package static func listDuplicateFolders(in folder: URL, layout: SyncLayout) -> [String] {
        var found: [String] = []
        found.append(contentsOf: duplicateDirectories(in: folder, matchingCanonical: "sync-v4", prefix: ""))
        found.append(contentsOf: duplicateDirectories(in: layout.root, matchingCanonical: "devices", prefix: "sync-v4/"))
        found.append(contentsOf: duplicateDirectories(in: layout.root, matchingCanonical: "blobs", prefix: "sync-v4/"))
        found.append(contentsOf: duplicateDeviceDirectories(in: layout.devices))
        return found.sorted()
    }

    private static func isConflictSuffix(_ suffix: Substring) -> Bool {
        guard let first = suffix.first else { return false }
        return first == " " || first == "(" || first == "." || first == "-" || first == "_"
    }

    private static func duplicateDirectories(in parent: URL, matchingCanonical canonical: String, prefix: String) -> [String] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: parent, includingPropertiesForKeys: keys) else {
            return []
        }
        return urls.compactMap { url in
            let name = url.lastPathComponent
            guard !name.hasPrefix("."), name != canonical, name.hasPrefix(canonical) else { return nil }
            let suffix = name.dropFirst(canonical.count)
            guard isConflictSuffix(suffix) else { return nil }
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isSymbolicLink != true,
                  values.isDirectory == true else { return nil }
            return prefix + name
        }
    }

    private static func duplicateDeviceDirectories(in directory: URL) -> [String] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys) else {
            return []
        }
        return urls.compactMap { url in
            let name = url.lastPathComponent
            guard !name.hasPrefix("."), UUID(uuidString: name) == nil, name.count > 36 else { return nil }
            let candidate = String(name.prefix(36))
            let suffix = name.dropFirst(36)
            guard UUID(uuidString: candidate) != nil, isConflictSuffix(suffix) else { return nil }
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isSymbolicLink != true,
                  values.isDirectory == true else { return nil }
            return "sync-v4/devices/\(name)"
        }
    }
}
