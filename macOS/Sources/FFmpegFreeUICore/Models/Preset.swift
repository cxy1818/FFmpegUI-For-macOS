import Foundation

// MARK: - Enums

public enum VideoCodec: String, Codable, CaseIterable, Identifiable, Sendable {
    case hevcVideoToolbox = "hevc_videotoolbox"
    case h264VideoToolbox = "h264_videotoolbox"
    case proresVideoToolbox = "prores_videotoolbox"
    case libx265 = "libx265"
    case libx264 = "libx264"
    case libsvtav1 = "libsvtav1"
    case libaomAV1 = "libaom-av1"
    case libvpxVP9 = "libvpx-vp9"
    case proresKS = "prores_ks"
    case ffv1 = "ffv1"
    case copy = "copy"
    case disabled = "-vn"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .hevcVideoToolbox: "HEVC · VideoToolbox 硬件"
        case .h264VideoToolbox: "H.264 · VideoToolbox 硬件"
        case .proresVideoToolbox: "ProRes · VideoToolbox 硬件"
        case .libx265: "H.265/HEVC · x265 软件"
        case .libx264: "H.264/AVC · x264 软件"
        case .libsvtav1: "AV1 · SVT-AV1 软件"
        case .libaomAV1: "AV1 · libaom 软件"
        case .libvpxVP9: "VP9 · libvpx 软件"
        case .proresKS: "ProRes · prores_ks 软件"
        case .ffv1: "FFV1 无损"
        case .copy: "复制视频流"
        case .disabled: "禁用视频"
        }
    }

    public var detail: String {
        switch self {
        case .hevcVideoToolbox:
            "Apple 芯片硬件编码，速度快、功耗低；高质量值优先保证观感。适合大多数发布与归档。"
        case .h264VideoToolbox:
            "硬件 H.264，兼容性最好，适合旧设备、网页和即时分享。"
        case .proresVideoToolbox:
            "硬件 ProRes，剪辑中间格式，体积大，不适合作为最终分发文件。"
        case .libx265:
            "压缩效率高的软件 HEVC，速度较慢；CRF 与预设控制质量和耗时。"
        case .libx264:
            "兼容性最广的软件 H.264，适合需要精确控制文件体积和兼容性的场景。"
        case .libsvtav1:
            "现代开源 AV1 编码器，压缩效率优秀，适合长期存档；播放端需要支持 AV1。"
        case .libaomAV1:
            "AV1 参考实现，速度很慢，通常只用于验证或离线归档。"
        case .libvpxVP9:
            "VP9 软件编码，适合 WebM/网页分发。"
        case .proresKS:
            "软件 ProRes，可控性更好，作为硬件 ProRes 的兼容备选。"
        case .ffv1:
            "无损视频存档，文件很大，通常封装为 MKV。"
        case .copy:
            "不重新编码，只重新封装或调整容器；不能同时使用视频滤镜。"
        case .disabled:
            "不输出视频流，用于只提取或转码音频。"
        }
    }

    public var isHardware: Bool {
        switch self {
        case .hevcVideoToolbox, .h264VideoToolbox, .proresVideoToolbox: true
        default: false
        }
    }

    public var isVideoToolbox: Bool { isHardware }

    public var encoderArgument: String? {
        switch self {
        case .copy, .disabled: nil
        default: rawValue
        }
    }

    public var supportsQuality: Bool {
        switch self {
        case .hevcVideoToolbox, .h264VideoToolbox, .libx265, .libx264, .libsvtav1, .libaomAV1, .libvpxVP9: true
        default: false
        }
    }

    public var supportsBitrate: Bool {
        switch self {
        case .hevcVideoToolbox, .h264VideoToolbox, .libx265, .libx264, .libsvtav1, .libaomAV1, .libvpxVP9: true
        default: false
        }
    }

    /// VideoToolbox uses 1...100 quality, the software encoders use CRF.
    public var qualityRange: ClosedRange<Int> {
        isVideoToolbox ? 1...100 : 0...63
    }

    public var qualityLabel: String {
        switch self {
        case .hevcVideoToolbox, .h264VideoToolbox: "质量（1–100，越高越好）"
        case .libx265, .libx264, .libsvtav1, .libaomAV1, .libvpxVP9: "CRF（越低越清晰）"
        default: "质量"
        }
    }

    public var supportsPreset: Bool {
        switch self {
        case .libx265, .libx264, .libsvtav1, .libaomAV1, .libvpxVP9: true
        default: false
        }
    }

    public var presetLabel: String {
        switch self {
        case .libx265, .libx264: "速度预设"
        case .libsvtav1: "preset（0 最慢 – 13 最快）"
        case .libaomAV1: "cpu-used（0 最慢 – 8 最快）"
        case .libvpxVP9: "cpu-used（0 最慢 – 5 最快）"
        default: "预设"
        }
    }

    public var presetOptions: [String] {
        switch self {
        case .libx265, .libx264:
            ["ultrafast", "superfast", "veryfast", "faster", "fast", "medium", "slow", "slower", "veryslow", "placebo"]
        case .libsvtav1: (0...13).map(String.init)
        case .libaomAV1: (0...8).map(String.init)
        case .libvpxVP9: (0...5).map(String.init)
        default: []
        }
    }

    public var profileOptions: [String] {
        switch self {
        case .h264VideoToolbox:
            ["baseline", "main", "high"]
        case .libx264:
            ["baseline", "main", "high", "high10", "high422", "high444"]
        case .hevcVideoToolbox:
            ["main", "main10", "main42210"]
        case .libx265:
            ["main", "main10", "mainstillpicture"]
        case .proresVideoToolbox, .proresKS:
            ["proxy", "lt", "standard", "hq", "4444", "4444xq"]
        default: []
        }
    }

    public var pixelFormatOptions: [String] {
        switch self {
        case .hevcVideoToolbox: ["yuv420p", "nv12", "p010le", "p210le", "p410le", "bgra"]
        case .h264VideoToolbox: ["yuv420p", "nv12", "bgra"]
        case .proresVideoToolbox, .proresKS: ["yuv422p10le", "yuv422p", "yuva444p10le", "bgra"]
        case .libx265: ["yuv420p", "yuv420p10le", "yuv422p10le", "yuv444p10le", "gray10le"]
        case .libx264: ["yuv420p", "yuv422p", "yuv444p", "yuv420p10le", "gray"]
        case .libsvtav1, .libaomAV1: ["yuv420p", "yuv420p10le", "yuv422p", "yuv444p"]
        case .libvpxVP9: ["yuv420p", "yuv420p10le", "yuv422p", "yuv444p", "gbrp"]
        case .ffv1: ["yuv420p", "yuv422p10le", "yuv444p10le", "gbrp", "gbrp16le"]
        default: []
        }
    }

    public var supportsTwoPass: Bool {
        self == .libx264 || self == .libx265
    }

    public var defaultSettings: VideoSettings {
        var settings = VideoSettings()
        settings.codec = self
        switch self {
        case .hevcVideoToolbox, .h264VideoToolbox:
            settings.rateControl = .quality
            settings.quality = 65
        case .proresVideoToolbox:
            settings.profile = "hq"
            // VideoToolbox ProRes can fail to open a hardware session on some Macs;
            // Apple's software ProRes fallback keeps the built-in preset usable.
            settings.allowSoftwareFallback = true
        case .libx265:
            settings.quality = 24
            settings.preset = "medium"
        case .libx264:
            settings.quality = 22
            settings.preset = "medium"
        case .libsvtav1:
            settings.quality = 30
            settings.preset = "6"
        case .libaomAV1:
            settings.quality = 30
            settings.preset = "6"
        case .libvpxVP9:
            settings.quality = 30
            settings.preset = "2"
        case .proresKS:
            settings.profile = "hq"
        case .ffv1, .copy, .disabled:
            break
        }
        return settings
    }

    /// The codecs we keep in the Mac catalog, in display order.
    public var catalogOrder: Int {
        switch self {
        case .hevcVideoToolbox: 0
        case .h264VideoToolbox: 1
        case .proresVideoToolbox: 2
        case .libx265: 3
        case .libx264: 4
        case .libsvtav1: 5
        case .libaomAV1: 6
        case .libvpxVP9: 7
        case .proresKS: 8
        case .ffv1: 9
        case .copy: 10
        case .disabled: 11
        }
    }
}

public enum VideoRateControl: String, Codable, CaseIterable, Identifiable, Sendable {
    case quality
    case bitrate

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .quality: "恒定质量"
        case .bitrate: "目标码率"
        }
    }
}

public enum VideoSpeedMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case quality
    case speed

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .quality: "质量优先"
        case .speed: "速度优先"
        }
    }
}

public struct VideoSettings: Codable, Hashable, Sendable {
    public var codec: VideoCodec = .hevcVideoToolbox
    public var rateControl: VideoRateControl = .quality
    public var quality: Int = 65
    public var bitrate: String = "8M"
    public var preset: String = ""
    public var profile: String = ""
    public var pixelFormat: String = ""
    public var speedMode: VideoSpeedMode = .quality
    public var allowSoftwareFallback: Bool = false
    public var twoPass: Bool = false
    public var hardwareDecode: Bool = false

    public init() {}
}

public enum AudioCodec: String, Codable, CaseIterable, Identifiable, Sendable {
    case aacAt = "aac_at"
    case aac = "aac"
    case alac = "alac"
    case flac = "flac"
    case libopus = "libopus"
    case libmp3lame = "libmp3lame"
    case ac3 = "ac3"
    case eac3 = "eac3"
    case pcmS16le = "pcm_s16le"
    case pcmS24le = "pcm_s24le"
    case copy = "copy"
    case disabled = "-an"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .aacAt: "AAC · AudioToolbox 硬件"
        case .aac: "AAC · FFmpeg 原生"
        case .alac: "ALAC 无损"
        case .flac: "FLAC 无损"
        case .libopus: "Opus"
        case .libmp3lame: "MP3 · LAME"
        case .ac3: "AC-3"
        case .eac3: "E-AC-3"
        case .pcmS16le: "PCM 16-bit"
        case .pcmS24le: "PCM 24-bit"
        case .copy: "复制音频流"
        case .disabled: "禁用音频"
        }
    }

    public var detail: String {
        switch self {
        case .aacAt: "Apple AudioToolbox AAC 编码器，在 Mac 上开箱即用，适合绝大多数 MP4/M4A。"
        case .aac: "FFmpeg 自带 AAC 实现，作为 AudioToolbox 之外的兼容备选。"
        case .alac: "Apple 无损音频，适合 Apple 生态与 MOV/M4A。"
        case .flac: "开源无损音频，适合音乐归档。"
        case .libopus: "现代低码率网络音频编码，推荐 64k–192k。"
        case .libmp3lame: "MP3 兼容编码，推荐 128k–320k。"
        case .ac3, .eac3: "杜比数字音频，常见于影音封装。"
        case .pcmS16le, .pcmS24le: "未压缩 PCM，适合剪辑和中间文件。"
        case .copy: "不重新编码，仅复制源音频。"
        case .disabled: "不输出音频流。"
        }
    }

    public var supportsBitrate: Bool {
        switch self {
        case .aacAt, .aac, .libopus, .libmp3lame, .ac3, .eac3: true
        default: false
        }
    }

    public var encoderArgument: String? {
        switch self {
        case .copy, .disabled: nil
        default: rawValue
        }
    }

    public var defaultBitrate: String {
        switch self {
        case .libopus: "128k"
        case .libmp3lame: "192k"
        case .ac3: "384k"
        case .eac3: "256k"
        default: "192k"
        }
    }

    public var bitrateOptions: [String] {
        switch self {
        case .libopus: ["64k", "96k", "128k", "160k", "192k", "256k"]
        case .libmp3lame: ["128k", "192k", "256k", "320k"]
        default: ["96k", "128k", "160k", "192k", "256k", "320k", "384k", "512k"]
        }
    }
}

public struct AudioSettings: Codable, Hashable, Sendable {
    public var codec: AudioCodec = .aacAt
    public var bitrate: String = "192k"

    public init() {}

    public init(codec: AudioCodec, bitrate: String = "") {
        self.codec = codec
        self.bitrate = bitrate.isEmpty && codec.supportsBitrate ? codec.defaultBitrate : bitrate
    }

    public mutating func applyDefaults(for codec: AudioCodec) {
        self.codec = codec
        if codec.supportsBitrate {
            bitrate = codec.defaultBitrate
        }
    }
}

public enum OutputFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case mp4
    case mov
    case matroska
    case webm
    case m4a
    case mp3
    case flac
    case wav
    case opus
    case ogg

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .mp4: "MP4 · .mp4"
        case .mov: "QuickTime MOV · .mov"
        case .matroska: "Matroska · .mkv"
        case .webm: "WebM · .webm"
        case .m4a: "MPEG-4 Audio · .m4a"
        case .mp3: "MP3 · .mp3"
        case .flac: "FLAC · .flac"
        case .wav: "WAV · .wav"
        case .opus: "Opus · .opus"
        case .ogg: "Ogg · .ogg"
        }
    }

    public var fileExtension: String {
        switch self {
        case .mp4: "mp4"
        case .mov: "mov"
        case .matroska: "mkv"
        case .webm: "webm"
        case .m4a: "m4a"
        case .mp3: "mp3"
        case .flac: "flac"
        case .wav: "wav"
        case .opus: "opus"
        case .ogg: "ogg"
        }
    }

    public var muxerName: String {
        switch self {
        case .mp4: "mp4"
        case .mov: "mov"
        case .matroska: "matroska"
        case .webm: "webm"
        case .m4a: "ipod"
        case .mp3: "mp3"
        case .flac: "flac"
        case .wav: "wav"
        case .opus, .ogg: "ogg"
        }
    }

    public var isAudioOnly: Bool {
        switch self {
        case .m4a, .mp3, .flac, .wav, .opus, .ogg: true
        default: false
        }
    }

    public var supportsFastStart: Bool {
        self == .mp4 || self == .mov || self == .m4a
    }
}

public enum OutputLocation: String, Codable, CaseIterable, Identifiable, Sendable {
    case sameAsInput
    case custom

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .sameAsInput: "与源文件相同目录"
        case .custom: "指定目录"
        }
    }
}

public struct OutputSettings: Codable, Hashable, Sendable {
    public var format: OutputFormat = .mp4
    public var location: OutputLocation = .sameAsInput
    public var directory: String = ""
    public var filenameTemplate: String = "{name}_encoded"
    public var fastStart: Bool = true
    public var appleHEVCTag: Bool = true
    public var removeSubtitles: Bool = false

    public init() {}
}

public enum ScaleMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case fit
    case exact

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .fit: "适应尺寸（保持比例，自动补偶数）"
        case .exact: "拉伸到指定尺寸"
        }
    }
}

public enum DenoiseMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case off
    case light
    case medium
    case strong

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .off: "关闭"
        case .light: "轻度"
        case .medium: "中度"
        case .strong: "强度"
        }
    }

    public var filterValue: String? {
        switch self {
        case .off: nil
        case .light: "hqdn3d=2:1.5:3:2.25"
        case .medium: "hqdn3d=4:3:6:4.5"
        case .strong: "hqdn3d=7:5:9:7"
        }
    }
}

public enum Rotation: Int, Codable, CaseIterable, Identifiable, Sendable {
    case none = 0
    case clockwise90 = 90
    case clockwise180 = 180
    case clockwise270 = 270

    public var id: Int { rawValue }
    public var displayName: String {
        switch self {
        case .none: "不旋转"
        case .clockwise90: "顺时针 90°"
        case .clockwise180: "旋转 180°"
        case .clockwise270: "顺时针 270°"
        }
    }
}

public struct FrameSettings: Codable, Hashable, Sendable {
    public var scaleEnabled: Bool = false
    public var width: Int = 1920
    public var height: Int = 1080
    public var scaleMode: ScaleMode = .fit
    public var fpsEnabled: Bool = false
    public var fps: Double = 30
    public var rotation: Rotation = .none
    public var flipHorizontal: Bool = false
    public var flipVertical: Bool = false
    public var cropEnabled: Bool = false
    public var cropWidth: Int = 1920
    public var cropHeight: Int = 1080
    public var cropX: Int = 0
    public var cropY: Int = 0

    public init() {}
}

public enum SharpenStrength: String, Codable, CaseIterable, Identifiable, Sendable {
    case light
    case medium
    case strong

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .light: "轻度"
        case .medium: "中度"
        case .strong: "强度"
        }
    }

    public var amount: Double {
        switch self {
        case .light: 0.5
        case .medium: 1.0
        case .strong: 1.5
        }
    }
}

public struct SubtitleSettings: Codable, Hashable, Sendable {
    public var enabled: Bool = false
    public var filePath: String = ""
    public var fontName: String = "PingFang SC"
    public var fontSize: Int = 24
    public var forceStyle: Bool = true

    public init() {}
}

public struct FilterSettings: Codable, Hashable, Sendable {
    public var denoise: DenoiseMode = .off
    public var sharpenEnabled: Bool = false
    public var sharpen: SharpenStrength = .medium
    public var burnSubtitles: SubtitleSettings = .init()
    public var extraVideoFilter: String = ""
    public var extraArguments: String = ""

    public init() {}
}

public struct ClipSettings: Codable, Hashable, Sendable {
    public var enabled: Bool = false
    public var start: String = "00:00:00.000"
    public var end: String = ""

    public init() {}
}

public struct EncodingPreset: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var summary: String
    public var output: OutputSettings
    public var video: VideoSettings
    public var frame: FrameSettings
    public var audio: AudioSettings
    public var filters: FilterSettings
    public var clip: ClipSettings
    public var isBuiltin: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        summary: String = "",
        output: OutputSettings = .init(),
        video: VideoSettings = .init(),
        frame: FrameSettings = .init(),
        audio: AudioSettings = .init(),
        filters: FilterSettings = .init(),
        clip: ClipSettings = .init(),
        isBuiltin: Bool = false
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.output = output
        self.video = video
        self.frame = frame
        self.audio = audio
        self.filters = filters
        self.clip = clip
        self.isBuiltin = isBuiltin
    }
}

public extension EncodingPreset {
    static let blank = EncodingPreset(
        name: "未命名预设",
        summary: "自定义预设"
    )
}
