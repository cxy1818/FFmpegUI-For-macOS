import Foundation

public enum CommandBuilderError: LocalizedError, Equatable, Sendable {
    case emptyInput
    case invalidClipTime(String)
    case clipEndBeforeStart
    case invalidBitrate(String)
    case videoFiltersWithStreamCopy
    case subtitlesWithoutVideo
    case audioOnlyContainerNeedsVideoDisabled(OutputFormat)
    case noOutputStreams
    case noVideoCodecWithCopyFilters
    case invalidResolution
    case invalidCrop
    case invalidFPS
    case invalidExtraArguments(String)
    case encoderUnavailable(String)
    case audioEncoderUnavailable(String)
    case subtitleFileMissing(String)
    case outputDirectoryMissing

    public var errorDescription: String? {
        switch self {
        case .emptyInput: "请先选择输入文件"
        case .invalidClipTime(let value): "剪辑时间格式无效：\(value)，请使用 HH:MM:SS.mmm 或秒数"
        case .clipEndBeforeStart: "剪辑终点必须晚于起点"
        case .invalidBitrate(let value): "码率格式无效：\(value)，示例：192k、8M"
        case .videoFiltersWithStreamCopy: "复制视频流时不能使用视频滤镜、缩放、帧率、裁剪或烧录字幕"
        case .subtitlesWithoutVideo: "已禁用视频流，无法烧录字幕；请同时覆盖字幕滤镜"
        case .audioOnlyContainerNeedsVideoDisabled(let format): "\(format.displayName) 是纯音频容器，请把视频编码器设为“禁用视频”"
        case .noOutputStreams: "视频和音频都被禁用，没有可输出的流"
        case .noVideoCodecWithCopyFilters: "复制视频流时不能叠加滤镜"
        case .invalidResolution: "分辨率必须是正整数，且建议为偶数"
        case .invalidCrop: "裁剪参数必须是非负整数，宽高不能为 0"
        case .invalidFPS: "帧率必须大于 0 且不超过 240"
        case .invalidExtraArguments(let message): "额外参数无效：\(message)"
        case .encoderUnavailable(let name): "当前 FFmpeg 不包含视频编码器：\(name)"
        case .audioEncoderUnavailable(let name): "当前 FFmpeg 不包含音频编码器：\(name)"
        case .subtitleFileMissing(let path): "字幕文件不存在：\(path)"
        case .outputDirectoryMissing: "请选择有效的输出目录"
        }
    }
}

public struct TaskStep: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var arguments: [String]
    public var isNullOutput: Bool
    public var writesOutput: Bool
    /// Optional per-step executable override. Normal encoding steps use the task's
    /// binary (ffmpeg); multi-tool workflows (for example ffmpeg + whisper-cli) can
    /// run a different executable for one step.
    public var executablePath: String?

    public init(
        id: UUID = UUID(),
        title: String,
        arguments: [String],
        isNullOutput: Bool = false,
        writesOutput: Bool = true,
        executablePath: String? = nil
    ) {
        self.id = id
        self.title = title
        self.arguments = arguments
        self.isNullOutput = isNullOutput
        self.writesOutput = writesOutput
        self.executablePath = executablePath
    }

    public var displayCommand: String {
        ArgumentTokenizer.shellDisplay(arguments)
    }

    public func displayCommandLine(defaultExecutable: String = "ffmpeg") -> String {
        let executable: String
        if let executablePath, !executablePath.isEmpty {
            executable = URL(fileURLWithPath: executablePath).lastPathComponent
        } else {
            executable = defaultExecutable
        }
        return ArgumentTokenizer.shellDisplay([executable] + arguments)
    }
}

public struct BuiltCommand: Sendable, Hashable {
    public var steps: [TaskStep]
    public var outputURL: URL

    public var displayCommand: String {
        steps.map(\.displayCommand).joined(separator: "\n\n")
    }
}

public enum CommandBuilder {
    public static let nullOutputPath = "/dev/null"

    public static func build(
        preset: EncodingPreset,
        inputURL: URL,
        outputURL: URL? = nil,
        capabilities: FFmpegCapabilities? = nil,
        passLogDirectory: URL? = nil
    ) throws -> BuiltCommand {
        guard !inputURL.path.isEmpty else { throw CommandBuilderError.emptyInput }
        let resolvedOutput: URL
        if let outputURL {
            resolvedOutput = outputURL
        } else {
            resolvedOutput = try OutputPlanner.outputURL(for: preset, inputURL: inputURL)
        }

        try validateChoice(preset: preset, capabilities: capabilities)

        let hasVideo = preset.video.codec != .disabled
        let hasAudio = preset.audio.codec != .disabled

        if !hasVideo && !hasAudio {
            throw CommandBuilderError.noOutputStreams
        }
        if preset.output.format.isAudioOnly && hasVideo {
            throw CommandBuilderError.audioOnlyContainerNeedsVideoDisabled(preset.output.format)
        }
        if !hasVideo && preset.filters.burnSubtitles.enabled {
            throw CommandBuilderError.subtitlesWithoutVideo
        }

        let filterGraph = try videoFilterGraph(preset: preset)
        if preset.video.codec == .copy && filterGraph != nil {
            throw CommandBuilderError.videoFiltersWithStreamCopy
        }
        if preset.video.codec == .disabled && filterGraph != nil && !preset.filters.burnSubtitles.enabled {
            throw CommandBuilderError.videoFiltersWithStreamCopy
        }

        let extraArguments = try extraArguments(preset: preset)
        let prefix = basePrefix(preset: preset)
        let inputArguments = try inputArguments(preset: preset, inputURL: inputURL)
        let videoArguments = try videoArguments(preset: preset, filterGraph: filterGraph)
        let audioArguments = try audioArguments(audio: preset.audio)
        let containerArguments = containerArguments(preset: preset)

        let twoPass = preset.video.twoPass
            && preset.video.codec.supportsTwoPass
            && preset.video.rateControl == .bitrate
            && hasVideo
            && preset.video.codec != .copy

        if twoPass {
            let passDirectory = passLogDirectory
                ?? FileManager.default.temporaryDirectory.appendingPathComponent("ffmpegfreeui-passlog", isDirectory: true)
            let passPrefix = passDirectory.appendingPathComponent("ffmpeg-free-ui-pass").path

            var firstArguments = prefix + inputArguments + videoArguments
            firstArguments += ["-pass", "1", "-passlogfile", passPrefix]
            if preset.audio.codec != .disabled && preset.audio.codec != .copy {
                firstArguments += ["-an"]
            }
            firstArguments += ["-sn", "-dn", "-f", "null", nullOutputPath]

            var secondArguments = prefix + inputArguments + videoArguments + audioArguments
            secondArguments += ["-pass", "2", "-passlogfile", passPrefix]
            secondArguments += containerArguments + extraArguments
            secondArguments.append(resolvedOutput.path)

            let first = TaskStep(
                title: "第 1 遍 · 分析",
                arguments: firstArguments,
                isNullOutput: true,
                writesOutput: false
            )
            let second = TaskStep(
                title: "第 2 遍 · 编码并封装",
                arguments: secondArguments,
                isNullOutput: false,
                writesOutput: true
            )
            return BuiltCommand(steps: [first, second], outputURL: resolvedOutput)
        }

        var arguments = prefix + inputArguments
        if preset.video.codec == .disabled {
            arguments.append("-vn")
        } else {
            arguments += videoArguments
        }
        arguments += audioArguments
        if preset.output.removeSubtitles {
            arguments += ["-sn"]
        }
        arguments += containerArguments
        arguments += extraArguments
        arguments.append(resolvedOutput.path)

        let step = TaskStep(
            title: "编码并封装",
            arguments: arguments,
            isNullOutput: false,
            writesOutput: true
        )
        return BuiltCommand(steps: [step], outputURL: resolvedOutput)
    }

    // MARK: - Validation

    private static func validateChoice(preset: EncodingPreset, capabilities: FFmpegCapabilities?) throws {
        guard let capabilities, !capabilities.isEmpty else { return }
        if let encoder = preset.video.codec.encoderArgument, !capabilities.encoders.contains(encoder) {
            throw CommandBuilderError.encoderUnavailable(encoder)
        }
        if let encoder = preset.audio.codec.encoderArgument, !capabilities.encoders.contains(encoder) {
            throw CommandBuilderError.audioEncoderUnavailable(encoder)
        }
    }

    // MARK: - Arguments

    private static func basePrefix(preset: EncodingPreset) -> [String] {
        var prefix = ["-hide_banner", "-nostdin", "-y", "-progress", "pipe:1", "-nostats"]
        if preset.video.hardwareDecode,
           preset.video.codec != .copy,
           preset.video.codec != .disabled {
            prefix += ["-hwaccel", "videotoolbox"]
        }
        return prefix
    }

    private static func inputArguments(preset: EncodingPreset, inputURL: URL) throws -> [String] {
        var arguments: [String] = []
        if preset.clip.enabled {
            guard let start = Timecode.parse(preset.clip.start) else {
                throw CommandBuilderError.invalidClipTime(preset.clip.start)
            }
            if start > 0 {
                arguments += ["-ss", formatSeconds(start)]
            }
            arguments += ["-i", inputURL.path]
            let endText = preset.clip.end.trimmingCharacters(in: .whitespacesAndNewlines)
            if !endText.isEmpty {
                guard let end = Timecode.parse(endText) else {
                    throw CommandBuilderError.invalidClipTime(endText)
                }
                guard end > start else { throw CommandBuilderError.clipEndBeforeStart }
                arguments += ["-t", formatSeconds(end - start)]
            }
        } else {
            arguments += ["-i", inputURL.path]
        }
        return arguments
    }

    private static func videoArguments(preset: EncodingPreset, filterGraph: String?) throws -> [String] {
        let codec = preset.video.codec
        var arguments: [String] = []

        if let filterGraph {
            arguments += ["-vf", filterGraph]
        }

        switch codec {
        case .disabled:
            return []
        case .copy:
            arguments += ["-c:v", "copy"]
            return arguments
        default:
            guard let encoder = codec.encoderArgument else { return arguments }
            arguments += ["-c:v", encoder]
        }

        let video = preset.video
        if !video.pixelFormat.isEmpty {
            arguments += ["-pix_fmt", video.pixelFormat]
        }
        if !video.profile.isEmpty, codec.profileOptions.contains(video.profile) {
            if codec == .proresKS {
                arguments += ["-profile:v", proresKSProfileNumber(video.profile)]
            } else {
                arguments += ["-profile:v", video.profile]
            }
        }

        switch codec {
        case .hevcVideoToolbox, .h264VideoToolbox:
            if video.allowSoftwareFallback {
                arguments += ["-allow_sw", "1"]
            }
            if video.speedMode == .speed {
                arguments += ["-prio_speed", "1"]
            }
            if video.rateControl == .bitrate {
                arguments += ["-b:v", try normalizedBitrate(video.bitrate)]
            } else {
                arguments += ["-q:v", String(clampedQuality(video, codec: codec))]
            }
        case .proresVideoToolbox:
            if video.allowSoftwareFallback {
                arguments += ["-allow_sw", "1"]
            }
        case .proresKS:
            break
        case .libx264, .libx265:
            if codec.presetOptions.contains(video.preset) {
                arguments += ["-preset", video.preset]
            }
            if video.rateControl == .bitrate {
                arguments += ["-b:v", try normalizedBitrate(video.bitrate)]
            } else {
                arguments += ["-crf", String(clampedQuality(video, codec: codec))]
            }
        case .libsvtav1:
            if codec.presetOptions.contains(video.preset) {
                arguments += ["-preset", video.preset]
            }
            if video.rateControl == .bitrate {
                arguments += ["-b:v", try normalizedBitrate(video.bitrate)]
            } else {
                arguments += ["-crf", String(clampedQuality(video, codec: codec))]
            }
        case .libaomAV1:
            if codec.presetOptions.contains(video.preset) {
                arguments += ["-cpu-used", video.preset]
            }
            if video.rateControl == .bitrate {
                arguments += ["-b:v", try normalizedBitrate(video.bitrate)]
            } else {
                arguments += ["-crf", String(clampedQuality(video, codec: codec)), "-b:v", "0"]
            }
        case .libvpxVP9:
            arguments += ["-row-mt", "1"]
            if codec.presetOptions.contains(video.preset) {
                arguments += ["-cpu-used", video.preset]
            }
            if video.rateControl == .bitrate {
                arguments += ["-b:v", try normalizedBitrate(video.bitrate)]
            } else {
                arguments += ["-crf", String(clampedQuality(video, codec: codec)), "-b:v", "0"]
            }
        case .ffv1:
            arguments += ["-level", "3"]
        case .copy, .disabled:
            break
        }

        if preset.output.appleHEVCTag,
           (codec == .hevcVideoToolbox || codec == .libx265),
           preset.output.format == .mp4 || preset.output.format == .mov {
            arguments += ["-tag:v", "hvc1"]
        }
        return arguments
    }

    private static func audioArguments(audio: AudioSettings) throws -> [String] {
        switch audio.codec {
        case .disabled:
            return ["-an"]
        case .copy:
            return ["-c:a", "copy"]
        default:
            var arguments = ["-c:a", audio.codec.rawValue]
            if audio.codec.supportsBitrate {
                arguments += ["-b:a", try normalizedBitrate(audio.bitrate)]
            }
            return arguments
        }
    }

    private static func containerArguments(preset: EncodingPreset) -> [String] {
        var arguments: [String] = []
        if preset.output.fastStart, preset.output.format.supportsFastStart {
            arguments += ["-movflags", "+faststart"]
        }
        arguments += ["-f", preset.output.format.muxerName]
        return arguments
    }

    private static func extraArguments(preset: EncodingPreset) throws -> [String] {
        let text = preset.filters.extraArguments.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        do {
            return try ArgumentTokenizer.tokenize(text)
        } catch {
            throw CommandBuilderError.invalidExtraArguments(error.localizedDescription)
        }
    }

    // MARK: - Filters

    public static func videoFilterGraph(preset: EncodingPreset) throws -> String? {
        var filters: [String] = []
        let frame = preset.frame

        if frame.cropEnabled {
            guard frame.cropWidth > 0, frame.cropHeight > 0, frame.cropX >= 0, frame.cropY >= 0 else {
                throw CommandBuilderError.invalidCrop
            }
            filters.append("crop=\(frame.cropWidth):\(frame.cropHeight):\(frame.cropX):\(frame.cropY)")
        }

        if frame.scaleEnabled {
            guard frame.width > 0, frame.height > 0 else {
                throw CommandBuilderError.invalidResolution
            }
            switch frame.scaleMode {
            case .fit:
                filters.append("scale=\(frame.width):\(frame.height):force_original_aspect_ratio=decrease:force_divisible_by=2")
            case .exact:
                filters.append("scale=\(frame.width):\(frame.height)")
            }
        }

        if frame.fpsEnabled {
            guard frame.fps > 0, frame.fps <= 240 else {
                throw CommandBuilderError.invalidFPS
            }
            filters.append("fps=\(formatNumber(frame.fps))")
        }

        switch frame.rotation {
        case .none:
            break
        case .clockwise90:
            filters.append("transpose=1")
        case .clockwise180:
            filters.append("hflip")
            filters.append("vflip")
        case .clockwise270:
            filters.append("transpose=2")
        }

        if frame.flipHorizontal {
            filters.append("hflip")
        }
        if frame.flipVertical {
            filters.append("vflip")
        }

        if let denoise = preset.filters.denoise.filterValue {
            filters.append(denoise)
        }

        if preset.filters.sharpenEnabled {
            let amount = formatNumber(preset.filters.sharpen.amount)
            filters.append("unsharp=5:5:\(amount):5:5:0")
        }

        if preset.filters.burnSubtitles.enabled {
            let subtitles = preset.filters.burnSubtitles
            let path = subtitles.filePath.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !path.isEmpty else {
                throw CommandBuilderError.subtitleFileMissing("（未选择）")
            }
            guard FileManager.default.fileExists(atPath: path) else {
                // Preview should still render a command while the user is picking a file;
                // the queue performs the real existence check at enqueue time.
                throw CommandBuilderError.subtitleFileMissing(path)
            }
            var filter = "subtitles=\(escapeFilterPath(path))"
            if subtitles.forceStyle {
                let font = subtitles.fontName
                    .replacingOccurrences(of: "'", with: "")
                    .replacingOccurrences(of: ",", with: " ")
                let size = max(8, subtitles.fontSize)
                filter += ":force_style='FontName=\(font),FontSize=\(size)'"
            }
            filters.append(filter)
        }

        let extra = preset.filters.extraVideoFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        if !extra.isEmpty {
            filters.append(extra)
        }

        return filters.isEmpty ? nil : filters.joined(separator: ",")
    }

    /// Filtergraph escaping for a file path used inside `subtitles=...`.
    public static func escapeFilterPath(_ path: String) -> String {
        var result = ""
        let specials = CharacterSet(charactersIn: "\\':[],;")
        for scalar in path.unicodeScalars {
            if specials.contains(scalar) || scalar == " " {
                result.append("\\")
            }
            result.unicodeScalars.append(scalar)
        }
        return result
    }

    // MARK: - Helpers

    private static func clampedQuality(_ video: VideoSettings, codec: VideoCodec) -> Int {
        min(max(video.quality, codec.qualityRange.lowerBound), codec.qualityRange.upperBound)
    }

    private static func proresKSProfileNumber(_ profile: String) -> String {
        switch profile {
        case "proxy": "0"
        case "lt": "1"
        case "standard": "2"
        case "hq": "3"
        case "4444": "4"
        case "4444xq": "5"
        default: "3"
        }
    }

    public static func normalizedBitrate(_ raw: String) throws -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^[0-9]+(\.[0-9]+)?[kKmM]?$"#
        guard !value.isEmpty, value.range(of: pattern, options: .regularExpression) != nil else {
            throw CommandBuilderError.invalidBitrate(raw)
        }
        return value
    }

    private static func formatSeconds(_ value: Double) -> String {
        formatNumber(value)
    }

    private static func formatNumber(_ value: Double) -> String {
        if value == value.rounded() {
            return String(Int(value))
        }
        var text = String(format: "%.3f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}
