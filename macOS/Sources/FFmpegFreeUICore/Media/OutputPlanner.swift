import Foundation

public enum OutputPlannerError: LocalizedError, Equatable, Sendable {
    case inputHasNoFilename
    case customDirectoryEmpty
    case emptyFilename

    public var errorDescription: String? {
        switch self {
        case .inputHasNoFilename: "输入文件没有有效的文件名"
        case .customDirectoryEmpty: "选择了“指定目录”，但还没有设置输出目录"
        case .emptyFilename: "输出文件名模板生成了空文件名"
        }
    }
}

public enum OutputPlanner {
    public static func outputDirectory(for preset: EncodingPreset, inputURL: URL) throws -> URL {
        switch preset.output.location {
        case .sameAsInput:
            return inputURL.deletingLastPathComponent()
        case .custom:
            let raw = (preset.output.directory as NSString).expandingTildeInPath
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { throw OutputPlannerError.customDirectoryEmpty }
            return URL(fileURLWithPath: raw, isDirectory: true)
        }
    }

    public static func outputURL(for preset: EncodingPreset, inputURL: URL, date: Date = Date()) throws -> URL {
        let baseName = inputURL.deletingPathExtension().lastPathComponent
        guard !baseName.isEmpty else { throw OutputPlannerError.inputHasNoFilename }

        let directory = try outputDirectory(for: preset, inputURL: inputURL)
        let stem = try renderedStem(template: preset.output.filenameTemplate, preset: preset, baseName: baseName, date: date)
        return directory
            .appendingPathComponent(stem + "." + preset.output.format.fileExtension, isDirectory: false)
    }

    /// Returns `preferred` when it does not exist or overwriting is allowed, otherwise
    /// appends ` (2)`, ` (3)`, ... until a free name is found.
    public static func availableOutputURL(
        preferred: URL,
        overwrite: Bool,
        fileManager: FileManager = .default
    ) -> URL {
        if overwrite || !fileManager.fileExists(atPath: preferred.path) {
            return preferred
        }
        let directory = preferred.deletingLastPathComponent()
        let ext = preferred.pathExtension
        let stem = preferred.deletingPathExtension().lastPathComponent
        var index = 2
        while index < 100_000 {
            let name = ext.isEmpty ? "\(stem) (\(index))" : "\(stem) (\(index)).\(ext)"
            let candidate = directory.appendingPathComponent(name, isDirectory: false)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
            index += 1
        }
        return directory.appendingPathComponent("\(stem)-\(UUID().uuidString.prefix(8)).\(ext)", isDirectory: false)
    }

    public static func renderedStem(template: String, preset: EncodingPreset, baseName: String, date: Date) throws -> String {
        var template = template.trimmingCharacters(in: .whitespacesAndNewlines)
        if template.isEmpty {
            template = "{name}_encoded"
        }
        let codecToken: String
        if preset.video.codec == .disabled {
            codecToken = "audio"
        } else {
            codecToken = preset.video.codec.rawValue.replacingOccurrences(of: "-", with: "")
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let dateToken = String(format: "%04d%02d%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
        let timeToken = String(format: "%02d%02d%02d", components.hour ?? 0, components.minute ?? 0, components.second ?? 0)

        var stem = template
            .replacingOccurrences(of: "{name}", with: baseName)
            .replacingOccurrences(of: "{codec}", with: codecToken)
            .replacingOccurrences(of: "{date}", with: dateToken)
            .replacingOccurrences(of: "{time}", with: timeToken)

        // A filename template must not create directories or invalid HFS/APFS names.
        stem = stem
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if stem.hasPrefix(".") {
            stem = "_" + stem.dropFirst()
        }
        guard !stem.isEmpty, stem != "." , stem != ".." else {
            throw OutputPlannerError.emptyFilename
        }
        return stem
    }
}
