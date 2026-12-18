import Foundation

public struct FFmpegCapabilities: Codable, Hashable, Sendable {
    public var version: String
    public var configuration: String
    public var encoders: Set<String>
    public var decoders: Set<String>
    public var hwaccels: Set<String>
    public var filters: Set<String>
    public var muxers: Set<String>
    public var pixelFormats: Set<String>
    public var binaryPath: String
    public var probedAt: Date

    public init(
        version: String = "",
        configuration: String = "",
        encoders: Set<String> = [],
        decoders: Set<String> = [],
        hwaccels: Set<String> = [],
        filters: Set<String> = [],
        muxers: Set<String> = [],
        pixelFormats: Set<String> = [],
        binaryPath: String = "",
        probedAt: Date = Date()
    ) {
        self.version = version
        self.configuration = configuration
        self.encoders = encoders
        self.decoders = decoders
        self.hwaccels = hwaccels
        self.filters = filters
        self.muxers = muxers
        self.pixelFormats = pixelFormats
        self.binaryPath = binaryPath
        self.probedAt = probedAt
    }

    public static let empty = FFmpegCapabilities()

    public var isEmpty: Bool {
        encoders.isEmpty && filters.isEmpty && muxers.isEmpty && version.isEmpty
    }

    public var hasVideoToolbox: Bool {
        hwaccels.contains("videotoolbox")
            || encoders.contains("h264_videotoolbox")
            || encoders.contains("hevc_videotoolbox")
            || encoders.contains("prores_videotoolbox")
    }

    public var hasAudioToolbox: Bool {
        encoders.contains("aac_at")
    }

    public func supports(_ codec: VideoCodec) -> Bool {
        guard let encoder = codec.encoderArgument else { return true }
        return encoders.contains(encoder)
    }

    public func supports(_ codec: AudioCodec) -> Bool {
        guard let encoder = codec.encoderArgument else { return true }
        return encoders.contains(encoder)
    }

    public var summaryText: String {
        if isEmpty { return "尚未检测" }
        let videoCount = VideoCodec.allCases.filter { $0 != .copy && $0 != .disabled && supports($0) }.count
        let audioCount = AudioCodec.allCases.filter { $0 != .copy && $0 != .disabled && supports($0) }.count
        return "视频 \(videoCount) · 音频 \(audioCount) · 滤镜 \(filters.count) · 硬件解码 \(hasVideoToolbox ? "VideoToolbox" : "无")"
    }
}
