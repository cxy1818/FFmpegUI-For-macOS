import Foundation

public struct FFmpegProgress: Hashable, Sendable {
    public var frame: Int?
    public var fps: Double?
    public var bitrate: String?
    public var totalSize: Int64?
    public var outTime: Double?
    public var speed: Double?
    public var isEnd: Bool = false
}

public struct FFmpegProgressParser: Sendable {
    public private(set) var latest = FFmpegProgress()
    public private(set) var sawEnd = false

    public init() {}

    /// Consumes one `-progress pipe:1` line and returns a snapshot whenever a block completes.
    public mutating func consume(line rawLine: String) -> FFmpegProgress? {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, let separator = line.firstIndex(of: "=") else { return nil }
        let key = String(line[..<separator]).trimmingCharacters(in: .whitespaces)
        let value = String(line[line.index(after: separator)...]).trimmingCharacters(in: .whitespaces)

        switch key {
        case "frame":
            latest.frame = Int(value)
        case "fps":
            latest.fps = Double(value)
        case "bitrate":
            if value != "N/A" { latest.bitrate = value }
        case "total_size":
            latest.totalSize = Int64(value)
        case "out_time_us":
            if let microseconds = Double(value), microseconds >= 0 {
                latest.outTime = microseconds / 1_000_000
            }
        case "out_time":
            if let seconds = Timecode.parse(value) {
                latest.outTime = seconds
            }
        case "speed":
            let cleaned = value.replacingOccurrences(of: "x", with: "")
            if let speed = Double(cleaned), speed.isFinite {
                latest.speed = speed
            }
        case "progress":
            latest.isEnd = value == "end"
            if value == "end" { sawEnd = true }
            return latest
        default:
            break
        }
        return nil
    }
}

public struct IncrementalLineDecoder: Sendable {
    private var buffer = Data()

    public init() {}

    public mutating func append(_ data: Data) -> [String] {
        guard !data.isEmpty else { return [] }
        buffer.append(data)
        var lines: [String] = []
        while let newlineIndex = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[buffer.startIndex..<newlineIndex]
            if let line = String(data: lineData, encoding: .utf8) {
                lines.append(line.trimmingCharacters(in: CharacterSet(charactersIn: "\r")))
            } else {
                lines.append(String(decoding: lineData, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\r")))
            }
            buffer.removeSubrange(buffer.startIndex...newlineIndex)
        }
        // Avoid unbounded growth if a child writes an infinite line without a newline.
        if buffer.count > 1_048_576 {
            let tail = buffer.suffix(65_536)
            if let line = String(data: tail, encoding: .utf8) {
                lines.append(line)
            }
            buffer.removeAll(keepingCapacity: true)
        }
        return lines
    }

    public mutating func flush() -> String? {
        guard !buffer.isEmpty else { return nil }
        defer { buffer.removeAll(keepingCapacity: true) }
        return String(decoding: buffer, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\r\n"))
    }
}
