import Foundation

public enum IssueSeverity: String, Codable, Sendable {
    case warning
    case error
}

public struct PresetIssue: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var severity: IssueSeverity
    public var message: String

    public init(id: UUID = UUID(), severity: IssueSeverity, message: String) {
        self.id = id
        self.severity = severity
        self.message = message
    }
}

public enum PresetValidator {
    public static func validate(preset: EncodingPreset, capabilities: FFmpegCapabilities?) -> [PresetIssue] {
        var issues: [PresetIssue] = []
        func addError(_ message: String) { issues.append(.init(severity: .error, message: message)) }
        func addWarning(_ message: String) { issues.append(.init(severity: .warning, message: message)) }

        if let capabilities {
            if capabilities.isEmpty {
                addWarning("尚未找到可用的 FFmpeg，命令预览与实际编码尚不可用。")
            } else {
                if let encoder = preset.video.codec.encoderArgument, !capabilities.encoders.contains(encoder) {
                    addError("当前 FFmpeg 不包含视频编码器 \(encoder)。")
                }
                if let encoder = preset.audio.codec.encoderArgument, !capabilities.encoders.contains(encoder) {
                    addError("当前 FFmpeg 不包含音频编码器 \(encoder)。")
                }
                if preset.filters.sharpenEnabled, !capabilities.filters.contains("unsharp") {
                    addWarning("当前 FFmpeg 不包含 unsharp 滤镜，锐化可能失败。")
                }
                if preset.filters.denoise != .off, !capabilities.filters.contains("hqdn3d") {
                    addWarning("当前 FFmpeg 不包含 hqdn3d 滤镜，降噪可能失败。")
                }
                if preset.filters.burnSubtitles.enabled, !capabilities.filters.contains("subtitles") {
                    addError("当前 FFmpeg 不包含 subtitles 滤镜（libass），无法烧录字幕。")
                }
                if preset.frame.scaleEnabled, !capabilities.filters.contains("scale") {
                    addError("当前 FFmpeg 不包含 scale 滤镜。")
                }
            }
        }

        let hasVideo = preset.video.codec != .disabled
        let hasAudio = preset.audio.codec != .disabled
        if !hasVideo && !hasAudio {
            addError("视频和音频都被禁用，没有可输出的流。")
        }
        if preset.output.format.isAudioOnly && hasVideo {
            addError("\(preset.output.format.displayName) 是纯音频容器，请把视频编码器设为“禁用视频”。")
        }
        if !hasVideo && preset.filters.burnSubtitles.enabled {
            addError("已禁用视频流，无法烧录字幕。")
        }

        let hasVideoFilter = hasAnyVideoFilter(preset)
        if preset.video.codec == .copy && hasVideoFilter {
            addError("复制视频流时不能使用视频滤镜、缩放、帧率、裁剪或烧录字幕。")
        }

        if let bitrateIssue = validateBitrate(preset.video.bitrate), preset.video.codec.supportsBitrate, preset.video.rateControl == .bitrate {
            addError(bitrateIssue)
        }
        if preset.audio.codec.supportsBitrate, let bitrateIssue = validateBitrate(preset.audio.bitrate) {
            addError(bitrateIssue)
        }

        if preset.clip.enabled {
            if Timecode.parse(preset.clip.start) == nil {
                addError("剪辑起点格式无效：\(preset.clip.start)")
            }
            let end = preset.clip.end.trimmingCharacters(in: .whitespacesAndNewlines)
            if !end.isEmpty {
                if Timecode.parse(end) == nil {
                    addError("剪辑终点格式无效：\(end)")
                } else if let start = Timecode.parse(preset.clip.start), let endValue = Timecode.parse(end), endValue <= start {
                    addError("剪辑终点必须晚于起点。")
                }
            }
        }

        if preset.filters.burnSubtitles.enabled {
            let path = preset.filters.burnSubtitles.filePath.trimmingCharacters(in: .whitespacesAndNewlines)
            if path.isEmpty {
                addError("已开启烧录字幕，但还没有选择字幕文件。")
            } else if !FileManager.default.fileExists(atPath: path) {
                addError("字幕文件不存在：\(path)")
            }
        }

        if preset.frame.cropEnabled, (preset.frame.cropWidth <= 0 || preset.frame.cropHeight <= 0 || preset.frame.cropX < 0 || preset.frame.cropY < 0) {
            addError("裁剪参数必须是正整数宽高和非负坐标。")
        }
        if preset.frame.scaleEnabled, (preset.frame.width <= 0 || preset.frame.height <= 0) {
            addError("缩放分辨率必须大于 0。")
        }
        if preset.frame.fpsEnabled, (preset.frame.fps <= 0 || preset.frame.fps > 240) {
            addError("帧率必须在 0–240 之间。")
        }

        let extraArgs = preset.filters.extraArguments.trimmingCharacters(in: .whitespacesAndNewlines)
        if !extraArgs.isEmpty {
            do {
                _ = try ArgumentTokenizer.tokenize(extraArgs)
            } catch {
                addError("额外参数无效：\(error.localizedDescription)")
            }
        }

        if preset.output.location == .custom, preset.output.directory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            addError("选择了“指定目录”，但还没有设置输出目录。")
        }

        // Container/codec compatibility hints that would otherwise only surface as an FFmpeg error.
        switch preset.output.format {
        case .webm:
            if hasVideo, ![.libvpxVP9, .libsvtav1, .libaomAV1].contains(preset.video.codec) {
                addWarning("WebM 通常需要 VP9 或 AV1 视频编码器，当前视频编码器可能无法封装。")
            }
            if preset.audio.codec != .disabled, preset.audio.codec != .libopus {
                addWarning("WebM 通常需要 Opus 音频；当前音频编码器可能无法封装。")
            }
        case .mp4, .mov:
            if preset.audio.codec == .flac {
                addWarning("MP4/MOV 对 FLAC 的支持有限，建议改用 MKV 或 M4A。")
            }
            if preset.video.codec == .proresVideoToolbox || preset.video.codec == .proresKS {
                addWarning("ProRes 建议使用 MOV 容器；MP4 对 ProRes 的支持有限。")
            }
        case .mp3:
            if preset.audio.codec != .libmp3lame && preset.audio.codec != .copy {
                addWarning("MP3 容器通常需要 MP3 音频编码器。")
            }
        case .flac:
            if preset.audio.codec != .flac {
                addWarning("FLAC 容器需要 FLAC 音频编码器。")
            }
        default:
            break
        }

        if preset.video.codec == .libx265, preset.video.pixelFormat == "yuv420p10le", preset.output.format == .mp4, preset.output.appleHEVCTag {
            addWarning("10-bit x265 + hvc1 标签在部分旧播放器上兼容性较差；可改用 MKV 或关闭 hvc1 标签。")
        }
        if preset.video.codec == .ffv1, preset.output.format == .mp4 || preset.output.format == .mov {
            addError("FFV1 不能封装进 MP4/MOV，请改用 MKV。")
        }

        return issues
    }

    public static func hasAnyVideoFilter(_ preset: EncodingPreset) -> Bool {
        let frame = preset.frame
        let filters = preset.filters
        return frame.scaleEnabled
            || frame.fpsEnabled
            || frame.rotation != .none
            || frame.flipHorizontal
            || frame.flipVertical
            || frame.cropEnabled
            || filters.denoise != .off
            || filters.sharpenEnabled
            || filters.burnSubtitles.enabled
            || !filters.extraVideoFilter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func validateBitrate(_ raw: String) -> String? {
        do {
            _ = try CommandBuilder.normalizedBitrate(raw)
            return nil
        } catch {
            return "码率格式无效：\(raw)，示例：192k、8M"
        }
    }
}
