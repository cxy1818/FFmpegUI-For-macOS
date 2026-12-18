import Foundation

public enum WhisperBackend: String, Codable, CaseIterable, Identifiable, Sendable {
    case ffmpegFilter
    case whisperCLI

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ffmpegFilter: "FFmpeg whisper 滤镜"
        case .whisperCLI: "whisper.cpp（whisper-cli）"
        }
    }
}

public enum WhisperGPUMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto
    case enabled
    case disabled

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: "自动"
        case .enabled: "启用"
        case .disabled: "禁用"
        }
    }
}

public enum WhisperOutputFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case srt
    case text
    case json

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .srt: "SRT 字幕"
        case .text: "纯文本"
        case .json: "JSON"
        }
    }

    public var fileExtension: String {
        switch self {
        case .srt: "srt"
        case .text: "txt"
        case .json: "json"
        }
    }

    public var ffmpegFilterValue: String {
        switch self {
        case .srt: "srt"
        case .text: "text"
        case .json: "json"
        }
    }
}

public struct WhisperSettings: Codable, Hashable, Sendable {
    public var backend: WhisperBackend = .ffmpegFilter
    public var modelPath: String = ""
    public var language: String = "auto"
    public var translate: Bool = false
    public var queueSeconds: Int = 20
    public var maxLineLength: Int = 42
    public var gpuMode: WhisperGPUMode = .auto
    public var gpuDevice: Int = 0
    public var audioStreamIndex: Int = 0
    public var outputFormat: WhisperOutputFormat = .srt
    public var vadModelPath: String = ""
    public var vadThreshold: Double = 0.5
    public var vadMinSpeechDuration: Double = 0.1
    public var vadMinSilenceDuration: Double = 0.5

    public init() {}
}

public enum WhisperBuilderError: LocalizedError, Equatable, Sendable {
    case missingModel
    case modelNotFound(String)
    case invalidOutputExtension(expected: String, actual: String)
    case invalidLanguage(String)
    case invalidQueue
    case invalidStreamIndex
    case vadModelNotFound(String)
    case whisperCLINotFound
    case formatUnsupportedByBackend(String)

    public var errorDescription: String? {
        switch self {
        case .missingModel: "请选择 Whisper ggml 模型文件（例如 ggml-base.bin）。"
        case .modelNotFound(let path): "Whisper 模型文件不存在：\(path)"
        case .invalidOutputExtension(let expected, let actual):
            "输出文件扩展名应为 .\(expected)，当前是 .\(actual)；请更改输出文件名或输出类型。"
        case .invalidLanguage(let text):
            "识别语言代码无效：\(text)。请填写 auto、zh、en、ja 等字母代码，不要包含空格或标点。"
        case .invalidQueue: "音频缓存长度 queue 必须在 1–60 秒之间。"
        case .invalidStreamIndex: "音频流索引必须是非负整数。"
        case .vadModelNotFound(let path): "VAD 模型文件不存在：\(path)"
        case .whisperCLINotFound: "未找到可执行的 whisper-cli。请安装 whisper.cpp 或在 Whisper 工具中选择其路径。"
        case .formatUnsupportedByBackend(let format):
            "whisper-cli 后端暂不支持输出 \(format)；请改用 SRT 或纯文本，或切换到 FFmpeg whisper 滤镜后端。"
        }
    }
}

public enum WhisperBuilder {
    public static let languageOptions = ["auto", "zh", "en", "ja", "ko", "fr", "de", "es", "ru", "it", "pt", "vi"]
    public static let modelSuggestions = ["ggml-tiny.bin", "ggml-base.bin", "ggml-small.bin", "ggml-medium.bin", "ggml-large-v3-turbo.bin", "ggml-large-v3.bin"]
    public static let modelDownloadPage = "https://huggingface.co/ggerganov/whisper.cpp/tree/main"
    public static let vadDownloadPage = "https://huggingface.co/ggml-org/whisper-vad/tree/main"

    public static func defaultOutputURL(inputURL: URL, format: WhisperOutputFormat) -> URL {
        let stem = inputURL.deletingPathExtension().lastPathComponent
        return inputURL.deletingLastPathComponent().appendingPathComponent("\(stem).\(format.fileExtension)")
    }

    /// Locates whisper-cli from an explicit path, environment variable and common prefixes.
    public static func whisperCLIURL(customPath: String? = nil) -> URL? {
        var candidates: [String] = []
        if let customPath, !customPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var path = (customPath as NSString).expandingTildeInPath
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
                path = (path as NSString).appendingPathComponent("whisper-cli")
            }
            candidates.append(path)
        }
        if let env = ProcessInfo.processInfo.environment["WHISPER_CLI_PATH"], !env.isEmpty {
            candidates.append((env as NSString).expandingTildeInPath)
        }
        candidates += ["/opt/homebrew/bin/whisper-cli", "/usr/local/bin/whisper-cli", "/opt/local/bin/whisper-cli"]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    // MARK: - Validation helpers

    private static func normalizedModelPath(_ settings: WhisperSettings) throws -> String {
        let path = (settings.modelPath as NSString).expandingTildeInPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { throw WhisperBuilderError.missingModel }
        guard FileManager.default.fileExists(atPath: path) else { throw WhisperBuilderError.modelNotFound(path) }
        return path
    }

    private static func normalizedLanguage(_ raw: String) throws -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let language = value.isEmpty ? "auto" : value
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789_-")
        guard !language.isEmpty, language.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw WhisperBuilderError.invalidLanguage(raw)
        }
        return language
    }

    private static func validateCommon(_ settings: WhisperSettings, inputURL: URL, outputURL: URL) throws -> (model: String, language: String) {
        let model = try normalizedModelPath(settings)
        let language = try normalizedLanguage(settings.language)
        guard (1...60).contains(settings.queueSeconds) else { throw WhisperBuilderError.invalidQueue }
        guard settings.audioStreamIndex >= 0 else { throw WhisperBuilderError.invalidStreamIndex }
        guard settings.gpuDevice >= 0 else { throw WhisperBuilderError.invalidStreamIndex }
        let actual = outputURL.pathExtension.lowercased()
        guard actual == settings.outputFormat.fileExtension else {
            throw WhisperBuilderError.invalidOutputExtension(expected: settings.outputFormat.fileExtension, actual: actual)
        }
        if !settings.vadModelPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           settings.backend == .ffmpegFilter {
            let vad = (settings.vadModelPath as NSString).expandingTildeInPath.trimmingCharacters(in: .whitespacesAndNewlines)
            guard FileManager.default.fileExists(atPath: vad) else { throw WhisperBuilderError.vadModelNotFound(vad) }
        }
        return (model, language)
    }

    // MARK: - FFmpeg whisper filter backend

    /// Builds the `-af whisper=...` filter string, mirroring the Windows build's options.
    public static func whisperFilter(settings: WhisperSettings, outputURL: URL) throws -> String {
        let (model, language) = try validateCommon(settings, inputURL: outputURL, outputURL: outputURL)
        var options: [String] = []
        options.append("model=\(CommandBuilder.escapeFilterPath(model))")
        options.append("language=\(language)")
        options.append("translate=\(settings.translate ? "true" : "false")")
        options.append("queue=\(settings.queueSeconds)")
        switch settings.gpuMode {
        case .auto:
            break
        case .enabled:
            options.append("use_gpu=true")
            options.append("gpu_device=\(settings.gpuDevice)")
        case .disabled:
            options.append("use_gpu=false")
        }
        options.append("destination=\(CommandBuilder.escapeFilterPath(outputURL.path))")
        options.append("format=\(settings.outputFormat.ffmpegFilterValue)")
        if settings.maxLineLength > 0 {
            options.append("max_len=\(settings.maxLineLength)")
        }
        let vadPath = (settings.vadModelPath as NSString).expandingTildeInPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !vadPath.isEmpty {
            options.append("vad_model=\(CommandBuilder.escapeFilterPath(vadPath))")
            options.append("vad_threshold=\(formatNumber(settings.vadThreshold))")
            options.append("vad_min_speech_duration=\(formatNumber(max(settings.vadMinSpeechDuration, 0)))")
            options.append("vad_min_silence_duration=\(formatNumber(max(settings.vadMinSilenceDuration, 0)))")
        }
        return "whisper=" + options.joined(separator: ":")
    }

    public static func ffmpegFilterSteps(inputURL: URL, outputURL: URL, settings: WhisperSettings) throws -> [TaskStep] {
        let filter = try whisperFilter(settings: settings, outputURL: outputURL)
        var arguments = ["-hide_banner", "-nostdin", "-y", "-progress", "pipe:1", "-nostats", "-i", inputURL.path]
        arguments += ["-map", "0:a:\(settings.audioStreamIndex)"]
        arguments += ["-vn", "-sn", "-dn", "-af", filter, "-f", "null", "-"]
        let step = TaskStep(
            title: "Whisper 识别并生成字幕",
            arguments: arguments,
            isNullOutput: false,
            writesOutput: true,
            executablePath: nil
        )
        return [step]
    }

    // MARK: - whisper.cpp CLI backend

    public static func whisperCLISteps(
        inputURL: URL,
        outputURL: URL,
        settings: WhisperSettings,
        whisperCLIURL: URL,
        wavURL: URL
    ) throws -> [TaskStep] {
        guard FileManager.default.isExecutableFile(atPath: whisperCLIURL.path) else {
            throw WhisperBuilderError.whisperCLINotFound
        }
        guard settings.outputFormat != .json else {
            throw WhisperBuilderError.formatUnsupportedByBackend(settings.outputFormat.displayName)
        }
        let (model, language) = try validateCommon(settings, inputURL: inputURL, outputURL: outputURL)

        var extractArguments = ["-hide_banner", "-nostdin", "-y", "-progress", "pipe:1", "-nostats", "-i", inputURL.path]
        extractArguments += ["-map", "0:a:\(settings.audioStreamIndex)"]
        extractArguments += ["-vn", "-sn", "-dn", "-ac", "1", "-ar", "16000", "-c:a", "pcm_s16le", wavURL.path]
        let extractStep = TaskStep(
            title: "提取 16 kHz 单声道音频",
            arguments: extractArguments,
            isNullOutput: false,
            writesOutput: true,
            executablePath: nil
        )

        let prefix = outputURL.deletingPathExtension().path
        var cliArguments = ["-m", model, "-f", wavURL.path, "-l", language]
        if settings.translate { cliArguments.append("-tr") }
        switch settings.outputFormat {
        case .srt: cliArguments.append("-osrt")
        case .text: cliArguments.append("-otxt")
        case .json: break
        }
        cliArguments += ["-of", prefix]
        if settings.gpuMode == .disabled {
            cliArguments.append("-ng")
        }
        let cliStep = TaskStep(
            title: "whisper-cli 识别并生成字幕",
            arguments: cliArguments,
            isNullOutput: false,
            writesOutput: true,
            executablePath: whisperCLIURL.path
        )
        return [extractStep, cliStep]
    }

    public static func buildSteps(
        inputURL: URL,
        outputURL: URL,
        settings: WhisperSettings,
        whisperCLIURL: URL?,
        wavURL: URL
    ) throws -> [TaskStep] {
        switch settings.backend {
        case .ffmpegFilter:
            return try ffmpegFilterSteps(inputURL: inputURL, outputURL: outputURL, settings: settings)
        case .whisperCLI:
            guard let whisperCLIURL else { throw WhisperBuilderError.whisperCLINotFound }
            return try whisperCLISteps(inputURL: inputURL, outputURL: outputURL, settings: settings, whisperCLIURL: whisperCLIURL, wavURL: wavURL)
        }
    }

    private static func formatNumber(_ value: Double) -> String {
        if value == value.rounded() { return String(Int(value)) }
        var text = String(format: "%.3f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}
