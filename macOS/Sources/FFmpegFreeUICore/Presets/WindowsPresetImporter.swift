import Foundation

public struct WindowsImportResult: Sendable {
    public var preset: EncodingPreset
    public var warnings: [String]
}

/// Best-effort importer for FFmpegFreeUI 6.x Windows preset JSON files. Unknown or
/// Windows-only settings are dropped and reported in `warnings`.
public enum WindowsPresetImporter {
    public static func importPreset(data: Data, filename: String = "导入的预设") throws -> WindowsImportResult {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ImportError.notAnObject
        }
        var warnings: [String] = []
        var preset = BuiltinPresets.defaultPreset
        preset.id = UUID()
        preset.isBuiltin = false
        preset.name = filename.replacingOccurrences(of: ".json", with: "")
        preset.summary = (object["预设备注"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "从 Windows 版导入"
        preset.filters = .init()
        preset.frame = .init()
        preset.clip = .init()

        // Video encoder
        let rawVideo = string(object["视频参数_编码器_具体编码"])?.lowercased() ?? ""
        switch rawVideo {
        case "libx265":
            preset.video = VideoCodec.libx265.defaultSettings
        case "libx264", "libx264rgb":
            preset.video = VideoCodec.libx264.defaultSettings
        case "libsvtav1":
            preset.video = VideoCodec.libsvtav1.defaultSettings
        case "libaom-av1":
            preset.video = VideoCodec.libaomAV1.defaultSettings
        case "libvpx-vp9":
            preset.video = VideoCodec.libvpxVP9.defaultSettings
        case "prores_ks", "prores_aw":
            preset.video = VideoCodec.proresKS.defaultSettings
        case "ffv1":
            preset.video = VideoCodec.ffv1.defaultSettings
        case "copy":
            preset.video = VideoCodec.copy.defaultSettings
        case "-vn":
            preset.video = VideoCodec.disabled.defaultSettings
        case "hevc_nvenc", "hevc_qsv", "hevc_amf", "hevc_d3d12va", "hevc_mf", "hevc_vulkan", "libkvazaar", "libsvt_hevc":
            preset.video = VideoCodec.hevcVideoToolbox.defaultSettings
            warnings.append("视频编码器 \(rawVideo) 在 macOS 不可用，已替换为 HEVC · VideoToolbox。")
        case "h264_nvenc", "h264_qsv", "h264_amf", "h264_d3d12va", "h264_mf", "h264_vulkan", "libopenh264":
            preset.video = VideoCodec.h264VideoToolbox.defaultSettings
            warnings.append("视频编码器 \(rawVideo) 在 macOS 不可用，已替换为 H.264 · VideoToolbox。")
        case "av1_nvenc", "av1_qsv", "av1_amf", "av1_d3d12va", "av1_mf", "av1_vulkan":
            preset.video = VideoCodec.libsvtav1.defaultSettings
            warnings.append("视频编码器 \(rawVideo) 在 macOS 不可用，已替换为 AV1 · SVT-AV1。")
        case "":
            warnings.append("预设没有指定视频编码器，使用默认的 HEVC · VideoToolbox。")
        default:
            preset.video = VideoCodec.libx265.defaultSettings
            warnings.append("未知或不支持导入的视频编码器 \(rawVideo)，已替换为 H.265 · x265。")
        }

        if let encodedPreset = string(object["视频参数_编码器_编码预设"]), !encodedPreset.isEmpty {
            if preset.video.codec.presetOptions.contains(encodedPreset) {
                preset.video.preset = encodedPreset
            } else if !preset.video.codec.presetOptions.isEmpty {
                warnings.append("速度预设 \(encodedPreset) 不适用于 \(preset.video.codec.displayName)，已忽略。")
            }
        }
        if let profile = string(object["视频参数_编码器_配置文件"]), !profile.isEmpty {
            let normalized = profile.lowercased()
            if preset.video.codec.profileOptions.contains(normalized) {
                preset.video.profile = normalized
            } else if !preset.video.codec.profileOptions.isEmpty {
                warnings.append("配置文件 \(profile) 不适用于 \(preset.video.codec.displayName)，已忽略。")
            }
        }
        if let pixelFormat = string(object["视频参数_色彩管理_像素格式"]), !pixelFormat.isEmpty {
            if preset.video.codec.pixelFormatOptions.contains(pixelFormat) {
                preset.video.pixelFormat = pixelFormat
            } else {
                warnings.append("像素格式 \(pixelFormat) 不在 Mac 版建议列表中，已忽略。")
            }
        }

        // Quality / bitrate
        let controlRaw = int(object["视频参数_比特率_控制方式"]) ?? 0
        let bitrate = string(object["视频参数_比特率_基础"]) ?? ""
        let qualityValue = string(object["视频参数_质量控制_值"]) ?? ""
        if controlRaw == 1, !bitrate.isEmpty, preset.video.codec.supportsBitrate {
            preset.video.rateControl = .bitrate
            if (try? CommandBuilder.normalizedBitrate(bitrate)) != nil {
                preset.video.bitrate = bitrate
            } else {
                warnings.append("码率 \(bitrate) 无法识别，保留默认值 \(preset.video.bitrate)。")
            }
        } else if preset.video.codec.supportsQuality, let value = Int(qualityValue) {
            preset.video.rateControl = .quality
            let range = preset.video.codec.qualityRange
            let clamped = min(max(value, range.lowerBound), range.upperBound)
            if preset.video.codec.isVideoToolbox && value > 63 {
                // Already in VideoToolbox range.
                preset.video.quality = clamped
            } else if preset.video.codec.isVideoToolbox {
                // Imported presets usually carry CRF-like values. Map them to a reasonable hardware quality.
                let mapped = 90 - value
                preset.video.quality = min(max(mapped, 1), 100)
                warnings.append("原预设的质量值 \(value) 属于软件编码器；VideoToolbox 使用 1–100 质量值，已换算为 \(preset.video.quality)，请检查实际效果。")
            } else {
                preset.video.quality = clamped
            }
            if rawVideo.isEmpty == false, (rawVideo.contains("_nvenc") || rawVideo.contains("_qsv") || rawVideo.contains("_amf") || rawVideo.contains("_mf")), value > 0 {
                warnings.append("硬件编码器的质量刻度已被替换，请按实际效果重新调整质量/码率。")
            }
        } else if !qualityValue.isEmpty {
            warnings.append("原预设的质量控制方式或数值无法直接映射，已使用 \(preset.video.codec.displayName) 的默认质量。")
        }

        // Audio codec
        let rawAudio = string(object["音频参数_编码器_代号"])?.lowercased() ?? ""
        switch rawAudio {
        case "audio.copy":
            preset.audio = .init(codec: .copy)
        case "audio.disable":
            preset.audio = .init(codec: .disabled)
        case "aac.native", "aac.nmr":
            preset.audio = .init(codec: .aac)
        case "aac.audiotoolbox":
            preset.audio = .init(codec: .aacAt)
        case "mp3.lame":
            preset.audio = .init(codec: .libmp3lame)
        case "opus.libopus":
            preset.audio = .init(codec: .libopus)
        case "flac.native":
            preset.audio = .init(codec: .flac)
        case "alac.native":
            preset.audio = .init(codec: .alac)
        case "pcm.s16le":
            preset.audio = .init(codec: .pcmS16le)
        case "pcm.s24le":
            preset.audio = .init(codec: .pcmS24le)
        case "pcm.s32le":
            preset.audio = .init(codec: .pcmS24le)
            warnings.append("32-bit PCM 在 Mac 版导入为 PCM 24-bit。")
        case "ac3.native":
            preset.audio = .init(codec: .ac3)
        case "eac3.native":
            preset.audio = .init(codec: .eac3)
        case "aac.mediafoundation", "mp3.mediafoundation":
            preset.audio = .init(codec: rawAudio.hasPrefix("aac") ? .aacAt : .libmp3lame)
            warnings.append("音频编码器 \(rawAudio) 在 macOS 不可用，已替换为 \(preset.audio.codec.displayName)。")
        case "aac.fdk", "aac.fdk.xhe", "aac.fdk.he", "aac.fdk.hev2":
            preset.audio = .init(codec: .aacAt)
            warnings.append("FDK AAC 未包含在默认内置 FFmpeg 中，已替换为 AudioToolbox AAC。")
        case "alac.audiotoolbox":
            preset.audio = .init(codec: .alac)
        case "":
            preset.audio = .init(codec: .aacAt)
            warnings.append("预设没有指定音频编码器，使用默认的 AudioToolbox AAC。")
        default:
            preset.audio = .init(codec: .aacAt)
            warnings.append("音频编码器 \(rawAudio) 未在 Mac 版中提供，已替换为 AudioToolbox AAC。")
        }
        if preset.audio.codec.supportsBitrate {
            if let bitrate = string(object["音频参数_比特率"]), (try? CommandBuilder.normalizedBitrate(bitrate)) != nil {
                preset.audio.bitrate = bitrate
            } else {
                preset.audio.bitrate = preset.audio.codec.defaultBitrate
            }
        }

        // Container
        let rawContainer = string(object["输出容器"])?.lowercased() ?? ""
        let formatMap: [String: OutputFormat] = [
            "mp4": .mp4, "mov": .mov, "mkv": .matroska, "webm": .webm,
            "m4a": .m4a, "mp3": .mp3, "flac": .flac, "wav": .wav, "opus": .opus, "ogg": .ogg,
        ]
        if let format = formatMap[rawContainer] {
            preset.output.format = format
        } else if !rawContainer.isEmpty {
            warnings.append("输出容器后缀 \(rawContainer) 未识别，保留默认 MP4。")
        }
        if bool(object["输出_MP4索引前置"]) == true {
            preset.output.fastStart = true
        }

        // Clip / filters: map only simple fields.
        if let resolution = string(object["视频参数_分辨率"]), !resolution.isEmpty {
            let parts = resolution.lowercased().split(separator: "x").map(String.init)
            if parts.count == 2, let width = Int(parts[0]), let height = Int(parts[1]), width > 0, height > 0 {
                preset.frame.scaleEnabled = true
                preset.frame.width = width
                preset.frame.height = height
                preset.frame.scaleMode = .exact
            }
        }
        if let fps = string(object["视频参数_帧速率"]), let value = Double(fps), value > 0, value <= 240 {
            preset.frame.fpsEnabled = true
            preset.frame.fps = value
        }
        if let crop = string(object["视频参数_分辨率_裁剪滤镜参数"]), !crop.isEmpty {
            warnings.append("裁剪滤镜参数“\(crop)”未自动导入，请在画面页重新设置。")
        }

        // The Windows preset may contain many more keys (filters, upscaling, loudness, etc.).
        let knownKeys = Set(["预设备注", "视频参数_编码器_具体编码", "视频参数_编码器_编码预设", "视频参数_编码器_配置文件", "视频参数_色彩管理_像素格式", "视频参数_比特率_控制方式", "视频参数_比特率_基础", "视频参数_质量控制_值", "音频参数_编码器_代号", "音频参数_比特率", "输出容器", "输出_MP4索引前置", "视频参数_分辨率", "视频参数_帧速率", "视频参数_分辨率_裁剪滤镜参数"])
        let unsupportedCount = object.keys.filter { !knownKeys.contains($0) && !$0.hasPrefix("预设文件版本") && !$0.hasPrefix("额外保存输出位置") && !$0.hasPrefix("输出命名_") && !$0.hasPrefix("输出目录") }.count
        if unsupportedCount > 0 {
            warnings.append("另有 \(unsupportedCount) 个 Windows 版参数未迁移（滤镜、字幕样式、色彩管理、响度等），请在 Mac 版中按需重新设置。")
        }

        return WindowsImportResult(preset: preset, warnings: warnings)
    }

    private static func string(_ value: Any?) -> String? {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    private static func bool(_ value: Any?) -> Bool? {
        if let bool = value as? Bool { return bool }
        if let number = value as? NSNumber { return number.boolValue }
        return nil
    }

    public enum ImportError: LocalizedError {
        case notAnObject

        public var errorDescription: String? {
            switch self {
            case .notAnObject: "这不是有效的 Windows 版预设 JSON 文件。"
            }
        }
    }
}
