import Foundation

public struct BitrateStream: Codable, Hashable, Sendable, Identifiable {
    public var index: Int
    public var codecType: String
    public var codecName: String
    public var ordinal: Int
    public var specifier: String
    public var frameCount: Int?
    public var duration: Double?

    public var id: Int { index }

    public var displayName: String {
        let kind = codecType == "video" ? "视频" : "音频"
        return "\(kind) #\(ordinal + 1) · \(codecName) · stream #\(index)"
    }

    public var shortName: String {
        let kind = codecType == "video" ? "视频" : "音频"
        return "\(kind) #\(ordinal + 1) \(codecName)"
    }
}

public struct BitrateBucket: Codable, Hashable, Sendable, Identifiable {
    public var time: Double
    public var endTime: Double
    public var kbps: Double
    public var bytes: Int64
    public var packetCount: Int
    public var keyframeCount: Int

    public var id: Double { time }
}

public struct BitrateAnalysis: Codable, Hashable, Sendable {
    public var stream: BitrateStream
    public var bucketSeconds: Double
    public var points: [BitrateBucket]
    public var totalBytes: Int64
    public var averageKbps: Double
    public var minimumKbps: Double
    public var maximumKbps: Double
    public var packetCount: Int
    public var keyframeCount: Int
    public var durationSeconds: Double
}

public enum BitrateAnalyzerError: LocalizedError, Equatable, Sendable {
    case probeFailed(String)
    case invalidBucketSeconds
    case noPackets

    public var errorDescription: String? {
        switch self {
        case .probeFailed(let message): "读取数据包失败：\(message)"
        case .invalidBucketSeconds: "图表采样间隔必须大于 0"
        case .noPackets: "该流中没有可分析的数据包（可能为空文件或索引损坏）"
        }
    }
}

public enum BitrateAnalyzer {
    public static let bucketOptions: [Double] = [0.1, 0.25, 0.5, 1, 2, 5]

    public static func streams(from info: MediaInfo) -> [BitrateStream] {
        var videoOrdinal = 0
        var audioOrdinal = 0
        var streams: [BitrateStream] = []
        for stream in info.streams {
            if stream.isVideo {
                streams.append(BitrateStream(
                    index: stream.index,
                    codecType: "video",
                    codecName: stream.codecName,
                    ordinal: videoOrdinal,
                    specifier: "v:\(videoOrdinal)",
                    frameCount: stream.frameCount,
                    duration: stream.duration ?? info.duration
                ))
                videoOrdinal += 1
            } else if stream.isAudio {
                streams.append(BitrateStream(
                    index: stream.index,
                    codecType: "audio",
                    codecName: stream.codecName,
                    ordinal: audioOrdinal,
                    specifier: "a:\(audioOrdinal)",
                    frameCount: stream.frameCount,
                    duration: stream.duration ?? info.duration
                ))
                audioOrdinal += 1
            }
        }
        return streams
    }

    public static func analyze(
        ffprobeURL: URL,
        inputURL: URL,
        stream: BitrateStream,
        bucketSeconds: Double
    ) async throws -> BitrateAnalysis {
        guard bucketSeconds > 0 else { throw BitrateAnalyzerError.invalidBucketSeconds }
        let result = try await CommandRunner.run(
            executable: ffprobeURL,
            arguments: [
                "-v", "error",
                "-select_streams", stream.specifier,
                "-show_entries", "packet=pts_time,dts_time,duration_time,size,flags",
                "-of", "json",
                inputURL.path,
            ]
        )
        guard result.exitCode == 0 else {
            let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw BitrateAnalyzerError.probeFailed(message.isEmpty ? "ffprobe 退出码 \(result.exitCode)" : message)
        }
        return try parsePackets(jsonData: Data(result.stdout.utf8), stream: stream, bucketSeconds: bucketSeconds)
    }

    // MARK: - Parsing

    private struct StringOrNumber: Decodable {
        let value: String

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let string = try? container.decode(String.self) {
                value = string
            } else if let int = try? container.decode(Int64.self) {
                value = String(int)
            } else if let double = try? container.decode(Double.self) {
                value = String(double)
            } else {
                value = ""
            }
        }
    }

    private struct PacketRecord: Decodable {
        let pts_time: StringOrNumber?
        let dts_time: StringOrNumber?
        let duration_time: StringOrNumber?
        let size: StringOrNumber?
        let flags: StringOrNumber?
    }

    private struct PacketDocument: Decodable {
        let packets: [PacketRecord]?
    }

    /// Parses the ffprobe packet JSON and aggregates packets into fixed-size time buckets.
    public static func parsePackets(jsonData: Data, stream: BitrateStream, bucketSeconds: Double) throws -> BitrateAnalysis {
        guard bucketSeconds > 0 else { throw BitrateAnalyzerError.invalidBucketSeconds }
        let document: PacketDocument
        do {
            document = try JSONDecoder().decode(PacketDocument.self, from: jsonData)
        } catch {
            throw BitrateAnalyzerError.probeFailed("无法解析 ffprobe 数据包 JSON：\(error.localizedDescription)")
        }
        let packets = document.packets ?? []
        guard !packets.isEmpty else { throw BitrateAnalyzerError.noPackets }

        struct Accumulator {
            var bytes: Int64 = 0
            var packets: Int = 0
            var keyframes: Int = 0
        }
        var buckets: [Int: Accumulator] = [:]
        var totalBytes: Int64 = 0
        var totalPackets = 0
        var totalKeyframes = 0
        var maxEnd = 0.0

        for packet in packets {
            let size = Int64(packet.size?.value ?? "") ?? 0
            guard size >= 0 else { continue }
            let time = max(parseDouble(packet.pts_time?.value) ?? parseDouble(packet.dts_time?.value) ?? 0, 0)
            let duration = max(parseDouble(packet.duration_time?.value) ?? 0, 0)
            let bucketIndex = max(0, Int(floor(time / bucketSeconds)))
            var acc = buckets[bucketIndex] ?? Accumulator()
            acc.bytes += size
            acc.packets += 1
            let isKey = (packet.flags?.value ?? "").contains("K")
            if isKey { acc.keyframes += 1 }
            buckets[bucketIndex] = acc
            totalBytes += size
            totalPackets += 1
            if isKey { totalKeyframes += 1 }
            maxEnd = max(maxEnd, time + max(duration, 0.000_001))
        }

        guard totalPackets > 0 else { throw BitrateAnalyzerError.noPackets }
        let bucketCount = max(1, Int(ceil(maxEnd / bucketSeconds)))
        var points: [BitrateBucket] = []
        points.reserveCapacity(bucketCount)
        var kbpsValues: [Double] = []
        kbpsValues.reserveCapacity(bucketCount)

        for index in 0..<bucketCount {
            let start = Double(index) * bucketSeconds
            let acc = buckets[index] ?? Accumulator()
            let kbps = Double(acc.bytes) * 8.0 / 1000.0 / bucketSeconds
            kbpsValues.append(kbps)
            points.append(BitrateBucket(
                time: start,
                endTime: min(start + bucketSeconds, max(maxEnd, start + bucketSeconds)),
                kbps: kbps,
                bytes: acc.bytes,
                packetCount: acc.packets,
                keyframeCount: acc.keyframes
            ))
        }

        let average = kbpsValues.reduce(0, +) / Double(max(kbpsValues.count, 1))
        let minimum = kbpsValues.min() ?? 0
        let maximum = kbpsValues.max() ?? 0
        return BitrateAnalysis(
            stream: stream,
            bucketSeconds: bucketSeconds,
            points: points,
            totalBytes: totalBytes,
            averageKbps: average,
            minimumKbps: minimum,
            maximumKbps: maximum,
            packetCount: totalPackets,
            keyframeCount: totalKeyframes,
            durationSeconds: Double(bucketCount) * bucketSeconds
        )
    }

    private static func parseDouble(_ raw: String?) -> Double? {
        guard let raw, raw != "N/A" else { return nil }
        guard let value = Double(raw), value.isFinite else { return nil }
        return value
    }
}
