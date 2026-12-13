import Foundation

public struct WatcherStoreFile: Codable, Hashable, Sendable {
    public var version: Int
    public var watchers: [Watcher]

    public init(version: Int = WatcherStore.schemaVersion, watchers: [Watcher]) {
        self.version = version
        self.watchers = watchers
    }
}

public enum WatcherStoreError: Error, LocalizedError, Equatable, Sendable {
    case readFailed(String)
    case writeFailed(String)
    case unsupportedVersion(Int)
    case corruptFile(fileURL: URL, backupURL: URL?, reason: String)

    public var errorDescription: String? {
        switch self {
        case .readFailed(let reason):
            return "Could not read watchers: \(reason)"
        case .writeFailed(let reason):
            return "Could not save watchers: \(reason)"
        case .unsupportedVersion(let version):
            return "The watchers file uses unsupported schema version \(version)."
        case .corruptFile(let fileURL, let backupURL, let reason):
            if let backupURL {
                return "The watchers file at \(fileURL.path) is corrupt and was backed up to \(backupURL.path). \(reason)"
            }
            return "The watchers file at \(fileURL.path) is corrupt and could not be backed up. \(reason)"
        }
    }
}

public struct WatcherStore: Sendable {
    public static let schemaVersion = 1

    /// Serializes writes so overlapping saves (e.g. rapid inspector edits) can
    /// never interleave partial file contents.
    private static let writeQueue = DispatchQueue(label: "com.sighthook.watcherstore.write")

    public let fileURL: URL

    public init(fileURL: URL = WatcherStore.defaultFileURL) {
        self.fileURL = fileURL
    }

    public static var defaultFileURL: URL {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support", isDirectory: true)

        return applicationSupport
            .appendingPathComponent("SightHook", isDirectory: true)
            .appendingPathComponent("watchers.json", isDirectory: false)
    }

    public func load() throws -> [Watcher] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }

        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw WatcherStoreError.readFailed(error.localizedDescription)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)

            if let date = WatcherStore.makeISO8601Formatter(fractional: true).date(from: string) {
                return date
            }
            if let date = WatcherStore.makeISO8601Formatter(fractional: false).date(from: string) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO-8601 date: \(string)"
            )
        }

        struct SchemaHeader: Decodable {
            let version: Int
        }

        let header: SchemaHeader
        do {
            header = try decoder.decode(SchemaHeader.self, from: data)
        } catch {
            throw corruptFileError(reason: error.localizedDescription)
        }

        guard header.version == Self.schemaVersion else {
            throw WatcherStoreError.unsupportedVersion(header.version)
        }

        do {
            let file = try decoder.decode(WatcherStoreFile.self, from: data)
            return file.watchers
        } catch {
            throw corruptFileError(reason: error.localizedDescription)
        }
    }

    public func save(_ watchers: [Watcher]) throws {
        try Self.writeQueue.sync {
            try write(watchers)
        }
    }

    /// Serializes watchers as the same pretty-printed, versioned document used
    /// by `watchers.json`, suitable for sharing or backup.
    public func exportData(for watchers: [Watcher]) throws -> Data {
        let encoder = Self.makeEncoder()
        do {
            return try encoder.encode(
                WatcherStoreFile(version: Self.schemaVersion, watchers: watchers)
            )
        } catch {
            throw WatcherStoreError.writeFailed(error.localizedDescription)
        }
    }

    /// Loads watchers from an exported document, a bare `[Watcher]` array, or a
    /// single `Watcher` object. Future schema versions are rejected cleanly.
    public func importData(_ data: Data) throws -> [Watcher] {
        let decoder = Self.makeDecoder()

        struct SchemaHeader: Decodable {
            let version: Int
        }

        if let header = try? decoder.decode(SchemaHeader.self, from: data) {
            guard header.version == Self.schemaVersion else {
                throw WatcherStoreError.unsupportedVersion(header.version)
            }
            do {
                return try decoder.decode(WatcherStoreFile.self, from: data).watchers
            } catch {
                throw WatcherStoreError.readFailed(error.localizedDescription)
            }
        }

        if let watchers = try? decoder.decode([Watcher].self, from: data) {
            return watchers
        }

        if let watcher = try? decoder.decode(Watcher.self, from: data) {
            return [watcher]
        }

        throw WatcherStoreError.readFailed(
            "The imported JSON is not a SightHook watcher document."
        )
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(
                WatcherStore.makeISO8601Formatter(fractional: true).string(from: date)
            )
        }
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)

            if let date = WatcherStore.makeISO8601Formatter(fractional: true).date(from: string) {
                return date
            }
            if let date = WatcherStore.makeISO8601Formatter(fractional: false).date(from: string) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO-8601 date: \(string)"
            )
        }
        return decoder
    }

    private func write(_ watchers: [Watcher]) throws {
        let directoryURL = fileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true
            )
        } catch {
            throw WatcherStoreError.writeFailed(error.localizedDescription)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(
                WatcherStore.makeISO8601Formatter(fractional: true).string(from: date)
            )
        }

        do {
            let data = try encoder.encode(
                WatcherStoreFile(version: Self.schemaVersion, watchers: watchers)
            )
            try data.write(to: fileURL, options: .atomic)
        } catch {
            throw WatcherStoreError.writeFailed(error.localizedDescription)
        }
    }

    private static func makeISO8601Formatter(fractional: Bool) -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = fractional
            ? [.withInternetDateTime, .withFractionalSeconds]
            : [.withInternetDateTime]
        return formatter
    }

    private func corruptFileError(reason: String) -> WatcherStoreError {
        let backupURL = backupCorruptFile()
        return .corruptFile(
            fileURL: fileURL,
            backupURL: backupURL,
            reason: reason
        )
    }

    private func backupCorruptFile() -> URL? {
        let directoryURL = fileURL.deletingLastPathComponent()
        let baseName = fileURL.deletingPathExtension().lastPathComponent
        let fileExtension = fileURL.pathExtension.isEmpty ? "json" : fileURL.pathExtension

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let timestamp = formatter.string(from: Date())
        let uniqueSuffix = String(UUID().uuidString.prefix(8))
        let backupURL = directoryURL.appendingPathComponent(
            "\(baseName).corrupt-\(timestamp)-\(uniqueSuffix).\(fileExtension)"
        )

        do {
            try FileManager.default.moveItem(at: fileURL, to: backupURL)
            return backupURL
        } catch {
            return nil
        }
    }
}
