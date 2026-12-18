import Foundation

public struct MediaStream: Codable, Hashable, Sendable, Identifiable {
    public var index: Int
    public var codecType: String
    public var codecName: String
    public var width: Int?
    public var height: Int?
    public var frameRate: Double?
    public var channels: Int?
    public var sampleRate: Int?
    public var bitRate: Int64?
    public var duration: Double?
    public var language: String?
    public var title: String?
    public var pixelFormat: String?
    public var frameCount: Int?

    public var id: Int { index }

    public init(
        index: Int,
        codecType: String,
        codecName: String,
        width: Int? = nil,
        height: Int? = nil,
        frameRate: Double? = nil,
        channels: Int? = nil,
        sampleRate: Int? = nil,
        bitRate: Int64? = nil,
        duration: Double? = nil,
        language: String? = nil,
        title: String? = nil,
        pixelFormat: String? = nil,
        frameCount: Int? = nil
    ) {
        self.index = index
        self.codecType = codecType
        self.codecName = codecName
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.channels = channels
        self.sampleRate = sampleRate
        self.bitRate = bitRate
        self.duration = duration
        self.language = language
        self.title = title
        self.pixelFormat = pixelFormat
        self.frameCount = frameCount
    }

    public var isVideo: Bool { codecType == "video" }
    public var isAudio: Bool { codecType == "audio" }
    public var isSubtitle: Bool { codecType == "subtitle" }

    public var kindDisplayName: String {
        switch codecType {
        case "video": "视频"
        case "audio": "音频"
        case "subtitle": "字幕"
        case "attachment": "附件"
        default: codecType
        }
    }

    public var detailText: String {
        switch codecType {
        case "video":
            var parts: [String] = [codecName.uppercased()]
            if let width, let height { parts.append("\(width)×\(height)") }
            if let frameRate { parts.append(String(format: "%.3g fps", frameRate)) }
            if let pixelFormat { parts.append(pixelFormat) }
            if let bitRate { parts.append(ByteCountFormatter.string(fromByteCount: bitRate, countStyle: .file) + "/s") }
            return parts.joined(separator: " · ")
        case "audio":
            var parts: [String] = [codecName.uppercased()]
            if let channels { parts.append("\(channels) 声道") }
            if let sampleRate { parts.append("\(sampleRate) Hz") }
            if let bitRate { parts.append(ByteCountFormatter.string(fromByteCount: bitRate, countStyle: .file) + "/s") }
            if let language, !language.isEmpty { parts.append(language) }
            return parts.joined(separator: " · ")
        default:
            var parts: [String] = [codecName]
            if let language, !language.isEmpty { parts.append(language) }
            if let title, !title.isEmpty { parts.append(title) }
            return parts.joined(separator: " · ")
        }
    }
}

public struct MediaInfo: Codable, Hashable, Sendable {
    public var duration: Double?
    public var size: Int64?
    public var bitRate: Int64?
    public var formatName: String?
    public var streams: [MediaStream]

    public init(duration: Double? = nil, size: Int64? = nil, bitRate: Int64? = nil, formatName: String? = nil, streams: [MediaStream] = []) {
        self.duration = duration
        self.size = size
        self.bitRate = bitRate
        self.formatName = formatName
        self.streams = streams
    }

    public var videoStream: MediaStream? { streams.first(where: \.isVideo) }
    public var audioStream: MediaStream? { streams.first(where: \.isAudio) }

    public var durationText: String {
        Timecode.compact(duration)
    }

    public var resolutionText: String {
        guard let video = videoStream, let width = video.width, let height = video.height else { return "" }
        return "\(width)×\(height)"
    }

    public var primarySummary: String {
        var parts: [String] = []
        if let duration { parts.append(Timecode.compact(duration)) }
        if let video = videoStream {
            if let width = video.width, let height = video.height {
                parts.append("\(width)×\(height)")
            }
            parts.append(video.codecName.uppercased())
        }
        if let audio = audioStream {
            parts.append(audio.codecName.uppercased())
        }
        return parts.joined(separator: " · ")
    }
}

public struct FFprobeOutput: Decodable, Sendable {
    struct Format: Decodable, Sendable {
        let duration: String?
        let size: String?
        let bit_rate: String?
        let format_name: String?
    }

    struct Stream: Decodable, Sendable {
        struct Tags: Decodable, Sendable {
            let language: String?
            let title: String?
        }

        let index: Int
        let codec_type: String?
        let codec_name: String?
        let width: Int?
        let height: Int?
        let r_frame_rate: String?
        let avg_frame_rate: String?
        let channels: Int?
        let sample_rate: String?
        let bit_rate: String?
        let duration: String?
        let pix_fmt: String?
        let nb_frames: String?
        let tags: Tags?
    }

    let format: Format?
    let streams: [Stream]?
}

public enum FFprobeError: LocalizedError, Sendable {
    case failed(message: String)
    case invalidJSON

    public var errorDescription: String? {
        switch self {
        case .failed(let message): message
        case .invalidJSON: "无法解析 ffprobe 输出"
        }
    }
}

public enum FFprobeService {
    public static func probe(ffprobeURL: URL, inputURL: URL) async throws -> MediaInfo {
        let result = try await CommandRunner.run(
            executable: ffprobeURL,
            arguments: [
                "-v", "error",
                "-print_format", "json",
                "-show_format",
                "-show_streams",
                inputURL.path,
            ]
        )
        guard result.exitCode == 0 else {
            let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw FFprobeError.failed(message: message.isEmpty ? "ffprobe 退出码 \(result.exitCode)" : message)
        }
        guard let data = result.stdout.data(using: .utf8) else {
            throw FFprobeError.invalidJSON
        }
        let decoded: FFprobeOutput
        do {
            decoded = try JSONDecoder().decode(FFprobeOutput.self, from: data)
        } catch {
            throw FFprobeError.invalidJSON
        }

        let format = decoded.format
        let streams = (decoded.streams ?? []).map { stream -> MediaStream in
            MediaStream(
                index: stream.index,
                codecType: stream.codec_type ?? "unknown",
                codecName: stream.codec_name ?? "unknown",
                width: stream.width,
                height: stream.height,
                frameRate: parseFraction(stream.avg_frame_rate) ?? parseFraction(stream.r_frame_rate),
                channels: stream.channels,
                sampleRate: stream.sample_rate.flatMap(Int.init),
                bitRate: stream.bit_rate.flatMap(Int64.init),
                duration: stream.duration.flatMap(Double.init),
                language: stream.tags?.language,
                title: stream.tags?.title,
                pixelFormat: stream.pix_fmt,
                frameCount: stream.nb_frames.flatMap(Int.init)
            )
        }

        return MediaInfo(
            duration: format?.duration.flatMap(Double.init) ?? streams.compactMap(\.duration).max(),
            size: format?.size.flatMap(Int64.init),
            bitRate: format?.bit_rate.flatMap(Int64.init),
            formatName: format?.format_name,
            streams: streams
        )
    }

    static func parseFraction(_ raw: String?) -> Double? {
        guard let raw, !raw.isEmpty else { return nil }
        if raw.contains("/") {
            let pieces = raw.split(separator: "/", maxSplits: 1).map(String.init)
            guard pieces.count == 2, let numerator = Double(pieces[0]), let denominator = Double(pieces[1]), denominator != 0 else {
                return nil
            }
            let value = numerator / denominator
            return value.isFinite && value > 0 ? value : nil
        }
        guard let value = Double(raw), value.isFinite, value > 0 else { return nil }
        return value
    }
}
