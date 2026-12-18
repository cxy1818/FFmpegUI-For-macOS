import Foundation

public enum AppAppearance: String, Codable, CaseIterable, Identifiable, Sendable {
    case dark
    case light
    case system

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .dark: "深色"
        case .light: "浅色"
        case .system: "跟随系统"
        }
    }
}

public struct AppSettings: Codable, Hashable, Sendable {
    public var customFFmpegPath: String = ""
    public var concurrencyLimit: Int = 2
    public var autoStartQueue: Bool = false
    public var overwriteExisting: Bool = false
    public var playSoundOnFinish: Bool = true
    public var appearance: AppAppearance = .dark
    public var selectedPresetID: String = ""
    public var remoteEnabled: Bool = false
    public var remotePort: Int = 10591
    public var whisperCLIPath: String = ""

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case customFFmpegPath, concurrencyLimit, autoStartQueue, overwriteExisting
        case playSoundOnFinish, appearance, selectedPresetID
        case remoteEnabled, remotePort, whisperCLIPath
    }

    /// Tolerant decoding keeps settings written by earlier macOS builds readable
    /// after new fields are added.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        customFFmpegPath = try container.decodeIfPresent(String.self, forKey: .customFFmpegPath) ?? ""
        concurrencyLimit = try container.decodeIfPresent(Int.self, forKey: .concurrencyLimit) ?? 2
        autoStartQueue = try container.decodeIfPresent(Bool.self, forKey: .autoStartQueue) ?? false
        overwriteExisting = try container.decodeIfPresent(Bool.self, forKey: .overwriteExisting) ?? false
        playSoundOnFinish = try container.decodeIfPresent(Bool.self, forKey: .playSoundOnFinish) ?? true
        appearance = try container.decodeIfPresent(AppAppearance.self, forKey: .appearance) ?? .dark
        selectedPresetID = try container.decodeIfPresent(String.self, forKey: .selectedPresetID) ?? ""
        remoteEnabled = try container.decodeIfPresent(Bool.self, forKey: .remoteEnabled) ?? false
        remotePort = try container.decodeIfPresent(Int.self, forKey: .remotePort) ?? 10591
        whisperCLIPath = try container.decodeIfPresent(String.self, forKey: .whisperCLIPath) ?? ""
    }

    public var normalizedConcurrency: Int {
        min(max(concurrencyLimit, 1), 8)
    }

    public var normalizedRemotePort: Int {
        (1...65535).contains(remotePort) ? remotePort : 10591
    }
}

public struct AppPaths: Hashable, Sendable {
    public var applicationSupport: URL
    public var logs: URL
    public var caches: URL

    public init(baseDirectory: URL? = nil) {
        let fileManager = FileManager.default
        if let baseDirectory {
            let base = baseDirectory.standardizedFileURL
            self.applicationSupport = base.appendingPathComponent("AppSupport", isDirectory: true)
            self.logs = base.appendingPathComponent("Logs", isDirectory: true)
            self.caches = base.appendingPathComponent("Caches", isDirectory: true)
            return
        }
        let home = fileManager.homeDirectoryForCurrentUser
        let supportBase = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? home.appendingPathComponent("Library/Application Support", isDirectory: true)
        self.applicationSupport = supportBase.appendingPathComponent("FFmpegFreeUI", isDirectory: true)
        self.logs = home.appendingPathComponent("Library/Logs/FFmpegFreeUI", isDirectory: true)
        self.caches = home.appendingPathComponent("Library/Caches/FFmpegFreeUI", isDirectory: true)
    }

    public var settingsFile: URL { applicationSupport.appendingPathComponent("settings.json") }
    public var presetsFile: URL { applicationSupport.appendingPathComponent("presets.json") }
    public var queueFile: URL { applicationSupport.appendingPathComponent("queue.json") }
    public var queueLogsDirectory: URL { logs.appendingPathComponent("queue", isDirectory: true) }
    public var passLogDirectory: URL { caches.appendingPathComponent("passlog", isDirectory: true) }
    public var toolsDirectory: URL { caches.appendingPathComponent("tools", isDirectory: true) }

    public func stdoutLogURL(taskID: UUID) -> URL {
        queueLogsDirectory.appendingPathComponent("\(taskID.uuidString).stdout.log")
    }

    public func stderrLogURL(taskID: UUID) -> URL {
        queueLogsDirectory.appendingPathComponent("\(taskID.uuidString).stderr.log")
    }

    public func passLogDirectory(taskID: UUID) -> URL {
        passLogDirectory.appendingPathComponent(taskID.uuidString, isDirectory: true)
    }

    public func ensureDirectories() throws {
        let fileManager = FileManager.default
        for directory in [applicationSupport, logs, caches, queueLogsDirectory, passLogDirectory, toolsDirectory] {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }
}

public enum AtomicJSON {
    public static func read<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }

    public static func write<T: Encodable>(_ value: T, to url: URL) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(value)
        try data.write(to: url, options: .atomic)
    }
}

public final class SettingsStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() -> AppSettings {
        guard let settings = try? AtomicJSON.read(AppSettings.self, from: fileURL) else {
            return AppSettings()
        }
        return settings
    }

    public func save(_ settings: AppSettings) throws {
        try AtomicJSON.write(settings, to: fileURL)
    }
}

public final class PresetStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadCustomPresets() -> [EncodingPreset] {
        guard let presets = try? AtomicJSON.read([EncodingPreset].self, from: fileURL) else {
            return []
        }
        return presets.map { preset in
            var copy = preset
            copy.isBuiltin = false
            return copy
        }
    }

    public func saveCustomPresets(_ presets: [EncodingPreset]) throws {
        var custom = presets.filter { !$0.isBuiltin }
        for index in custom.indices {
            custom[index].isBuiltin = false
        }
        try AtomicJSON.write(custom, to: fileURL)
    }
}

public struct PresetEnvelope: Codable, Sendable {
    public var schema: Int
    public var app: String
    public var exportedAt: Date
    public var preset: EncodingPreset

    public init(schema: Int = 1, app: String = "FFmpegFreeUI for macOS", exportedAt: Date = Date(), preset: EncodingPreset) {
        self.schema = schema
        self.app = app
        self.exportedAt = exportedAt
        self.preset = preset
    }
}

public enum PresetTransfer {
    public static func encode(_ preset: EncodingPreset) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(PresetEnvelope(preset: preset))
    }

    public static func decode(_ data: Data) throws -> EncodingPreset {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let envelope = try? decoder.decode(PresetEnvelope.self, from: data) {
            var preset = envelope.preset
            preset.isBuiltin = false
            return preset
        }
        var preset = try decoder.decode(EncodingPreset.self, from: data)
        preset.isBuiltin = false
        return preset
    }
}
