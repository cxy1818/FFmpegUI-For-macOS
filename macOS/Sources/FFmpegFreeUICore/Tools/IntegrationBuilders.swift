import Foundation

public enum IntegrationError: LocalizedError, Equatable, Sendable {
    case notEnoughInputs
    case invalidOutputPath
    case missingInput(String)
    case noSubtitleCodecForStream

    public var errorDescription: String? {
        switch self {
        case .notEnoughInputs: "至少需要两个输入文件。"
        case .invalidOutputPath: "请选择有效的输出文件位置。"
        case .missingInput(let path): "输入文件不存在：\(path)"
        case .noSubtitleCodecForStream: "所选字幕流不支持转换为文本字幕。"
        }
    }
}

public struct ExtractPlan: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var stream: MediaStream
    public var ordinal: Int
    public var outputURL: URL
    public var step: TaskStep
    public var displayName: String

    public init(id: UUID = UUID(), stream: MediaStream, ordinal: Int, outputURL: URL, step: TaskStep, displayName: String) {
        self.id = id
        self.stream = stream
        self.ordinal = ordinal
        self.outputURL = outputURL
        self.step = step
        self.displayName = displayName
    }
}

public enum IntegrationBuilder {
    public static let prefix = ["-hide_banner", "-nostdin", "-y", "-progress", "pipe:1", "-nostats"]

    // MARK: - Merge (concat demuxer, stream copy)

    public static func writeConcatList(inputs: [URL], listURL: URL) throws {
        guard inputs.count >= 2 else { throw IntegrationError.notEnoughInputs }
        for input in inputs where !FileManager.default.fileExists(atPath: input.path) {
            throw IntegrationError.missingInput(input.path)
        }
        try FileManager.default.createDirectory(at: listURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let lines = inputs.map { input -> String in
            let escaped = input.path.replacingOccurrences(of: "'", with: "'\\''")
            return "file '\(escaped)'"
        }
        let content = "ffconcat version 1.0\n" + lines.joined(separator: "\n") + "\n"
        try content.write(to: listURL, atomically: true, encoding: .utf8)
    }

    public static func merge(
        inputs: [URL],
        outputURL: URL,
        listURL: URL,
        format: OutputFormat
    ) throws -> TaskStep {
        guard inputs.count >= 2 else { throw IntegrationError.notEnoughInputs }
        guard outputURL.pathExtension.lowercased() == format.fileExtension else {
            throw IntegrationError.invalidOutputPath
        }
        try writeConcatList(inputs: inputs, listURL: listURL)

        var arguments = prefix
        arguments += ["-f", "concat", "-safe", "0", "-i", listURL.path]
        arguments += ["-map", "0:v?", "-map", "0:a?", "-c", "copy"]
        if format.supportsFastStart {
            arguments += ["-movflags", "+faststart"]
        }
        arguments += ["-f", format.muxerName, outputURL.path]
        return TaskStep(title: "无损合并", arguments: arguments)
    }

    // MARK: - Mux (stream copy)

    public static func mux(
        base: URL,
        extras: [URL],
        outputURL: URL,
        format: OutputFormat
    ) throws -> TaskStep {
        let inputs = [base] + extras
        for input in inputs where !FileManager.default.fileExists(atPath: input.path) {
            throw IntegrationError.missingInput(input.path)
        }
        guard outputURL.pathExtension.lowercased() == format.fileExtension else {
            throw IntegrationError.invalidOutputPath
        }

        var arguments = prefix
        for input in inputs {
            arguments += ["-i", input.path]
        }
        // Video comes only from the first input; audio and subtitles come from every input.
        arguments += ["-map", "0:v?"]
        for index in inputs.indices {
            arguments += ["-map", "\(index):a?", "-map", "\(index):s?"]
        }
        arguments += ["-c", "copy", "-map_metadata", "0"]
        if format.supportsFastStart {
            arguments += ["-movflags", "+faststart"]
        }
        arguments += ["-f", format.muxerName, outputURL.path]
        return TaskStep(title: "混流封装", arguments: arguments)
    }

    // MARK: - Extract

    public static func extractPlans(
        inputURL: URL,
        info: MediaInfo,
        selectedStreamIDs: Set<Int>,
        outputDirectory: URL
    ) throws -> [ExtractPlan] {
        guard !inputURL.path.isEmpty, FileManager.default.fileExists(atPath: inputURL.path) else {
            throw IntegrationError.missingInput(inputURL.path)
        }
        let stem = inputURL.deletingPathExtension().lastPathComponent
        var plans: [ExtractPlan] = []
        var ordinalByType: [String: Int] = [:]

        for stream in info.streams {
            let ordinal = ordinalByType[stream.codecType, default: 0]
            ordinalByType[stream.codecType] = ordinal + 1
            guard selectedStreamIDs.contains(stream.index) else { continue }

            let typePrefix: String
            let typeOrdinal: String
            let extensionName: String
            let mapSpec: String
            let codecArgs: [String]
            let muxer: String

            switch stream.codecType {
            case "video":
                typePrefix = "视频"
                typeOrdinal = "v\(ordinal + 1)"
                extensionName = "mkv"
                mapSpec = "0:v:\(ordinal)"
                codecArgs = ["-c:v", "copy", "-an", "-sn", "-dn"]
                muxer = "matroska"
            case "audio":
                typePrefix = "音频"
                typeOrdinal = "a\(ordinal + 1)"
                mapSpec = "0:a:\(ordinal)"
                switch stream.codecName.lowercased() {
                case "aac", "alac":
                    extensionName = "m4a"
                    muxer = "ipod"
                    codecArgs = ["-c:a", "copy", "-vn", "-sn", "-dn"]
                case "mp3":
                    extensionName = "mp3"
                    muxer = "mp3"
                    codecArgs = ["-c:a", "copy", "-vn", "-sn", "-dn"]
                default:
                    extensionName = "mka"
                    muxer = "matroska"
                    codecArgs = ["-c:a", "copy", "-vn", "-sn", "-dn"]
                }
            case "subtitle":
                typePrefix = "字幕"
                typeOrdinal = "s\(ordinal + 1)"
                extensionName = "mks"
                mapSpec = "0:s:\(ordinal)"
                codecArgs = ["-c:s", "copy", "-vn", "-an", "-dn"]
                muxer = "matroska"
            default:
                continue
            }

            let filename = "\(stem).\(typeOrdinal).\(extensionName)"
            let outputURL = outputDirectory.appendingPathComponent(filename, isDirectory: false)
            var arguments = prefix
            arguments += ["-i", inputURL.path]
            arguments += ["-map", mapSpec]
            arguments += codecArgs
            arguments += ["-f", muxer, outputURL.path]

            let displayName = "\(typePrefix) #\(ordinal + 1) · \(stream.codecName)"
            let step = TaskStep(title: "抽取\(typePrefix) #\(ordinal + 1)", arguments: arguments)
            plans.append(ExtractPlan(
                stream: stream,
                ordinal: ordinal + 1,
                outputURL: outputURL,
                step: step,
                displayName: displayName
            ))
        }
        return plans
    }
}
