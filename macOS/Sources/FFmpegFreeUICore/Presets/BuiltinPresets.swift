import Foundation

public enum BuiltinPresets {
    public static let all: [EncodingPreset] = [
        hevcHardware,
        h264Hardware,
        proresHardware,
        x265Quality,
        x264Compatible,
        svtAV1Archive,
        audioAAC,
        audioOpus,
        remuxCopy,
    ]

    public static let defaultPreset = hevcHardware

    // Stable IDs make saved selections and tests deterministic.
    private static func id(_ value: String) -> UUID {
        UUID(uuidString: value) ?? UUID()
    }

    public static let hevcHardware: EncodingPreset = {
        var preset = EncodingPreset(
            id: id("3F000001-0000-4000-8000-000000000001"),
            name: "HEVC · VideoToolbox 高质量",
            summary: "Apple 芯片硬件 HEVC，质量 65，AAC 192k；日常转码与归档的首选。",
            isBuiltin: true
        )
        preset.video = VideoCodec.hevcVideoToolbox.defaultSettings
        preset.audio = .init(codec: .aacAt, bitrate: "192k")
        return preset
    }()

    public static let h264Hardware: EncodingPreset = {
        var preset = EncodingPreset(
            id: id("3F000001-0000-4000-8000-000000000002"),
            name: "H.264 · VideoToolbox 高兼容",
            summary: "硬件 H.264，适合旧设备、网页与即时分享；AAC 160k。",
            isBuiltin: true
        )
        preset.video = VideoCodec.h264VideoToolbox.defaultSettings
        preset.video.profile = "high"
        preset.audio = .init(codec: .aacAt, bitrate: "160k")
        return preset
    }()

    public static let proresHardware: EncodingPreset = {
        var preset = EncodingPreset(
            id: id("3F000001-0000-4000-8000-000000000003"),
            name: "ProRes 422 HQ · 剪辑中间格式",
            summary: "VideoToolbox ProRes 422 HQ + PCM 24-bit，MOV 封装；用于剪辑而非最终分发。",
            isBuiltin: true
        )
        preset.video = VideoCodec.proresVideoToolbox.defaultSettings
        preset.video.profile = "hq"
        preset.video.pixelFormat = "yuv422p10le"
        preset.video.allowSoftwareFallback = true
        preset.audio = .init(codec: .pcmS24le)
        preset.output.format = .mov
        preset.output.filenameTemplate = "{name}_prores"
        return preset
    }()

    public static let x265Quality: EncodingPreset = {
        var preset = EncodingPreset(
            id: id("3F000001-0000-4000-8000-000000000004"),
            name: "H.265 · x265 高质量",
            summary: "软件 x265，CRF 24 / medium，AAC 192k；追求压缩效率时使用。",
            isBuiltin: true
        )
        preset.video = VideoCodec.libx265.defaultSettings
        preset.audio = .init(codec: .aacAt, bitrate: "192k")
        return preset
    }()

    public static let x264Compatible: EncodingPreset = {
        var preset = EncodingPreset(
            id: id("3F000001-0000-4000-8000-000000000005"),
            name: "H.264 · x264 高兼容",
            summary: "软件 x264，CRF 22 / medium，yuv420p，AAC 192k；兼容性最稳。",
            isBuiltin: true
        )
        preset.video = VideoCodec.libx264.defaultSettings
        preset.video.pixelFormat = "yuv420p"
        preset.audio = .init(codec: .aacAt, bitrate: "192k")
        return preset
    }()

    public static let svtAV1Archive: EncodingPreset = {
        var preset = EncodingPreset(
            id: id("3F000001-0000-4000-8000-000000000006"),
            name: "AV1 · SVT-AV1 存档",
            summary: "SVT-AV1，CRF 30 / preset 6，Opus 128k，MKV 封装；适合长期存储。",
            isBuiltin: true
        )
        preset.video = VideoCodec.libsvtav1.defaultSettings
        preset.audio = .init(codec: .libopus, bitrate: "128k")
        preset.output.format = .matroska
        return preset
    }()

    public static let audioAAC: EncodingPreset = {
        var preset = EncodingPreset(
            id: id("3F000001-0000-4000-8000-000000000007"),
            name: "音频 · AAC 256k",
            summary: "仅音频；AudioToolbox AAC 256k，M4A 封装。",
            isBuiltin: true
        )
        preset.video = VideoCodec.disabled.defaultSettings
        preset.audio = .init(codec: .aacAt, bitrate: "256k")
        preset.output.format = .m4a
        preset.output.filenameTemplate = "{name}_audio"
        return preset
    }()

    public static let audioOpus: EncodingPreset = {
        var preset = EncodingPreset(
            id: id("3F000001-0000-4000-8000-000000000008"),
            name: "音频 · Opus 128k",
            summary: "仅音频；Opus 128k，Ogg 封装的 .opus 文件。",
            isBuiltin: true
        )
        preset.video = VideoCodec.disabled.defaultSettings
        preset.audio = .init(codec: .libopus, bitrate: "128k")
        preset.output.format = .opus
        preset.output.filenameTemplate = "{name}_audio"
        return preset
    }()

    public static let remuxCopy: EncodingPreset = {
        var preset = EncodingPreset(
            id: id("3F000001-0000-4000-8000-000000000009"),
            name: "仅复制封装 · MKV",
            summary: "不重新编码，仅把源视频与音频复制进 MKV；速度最快且无损。",
            isBuiltin: true
        )
        preset.video = VideoCodec.copy.defaultSettings
        preset.audio = .init(codec: .copy)
        preset.output.format = .matroska
        preset.output.filenameTemplate = "{name}_remux"
        return preset
    }()
}
