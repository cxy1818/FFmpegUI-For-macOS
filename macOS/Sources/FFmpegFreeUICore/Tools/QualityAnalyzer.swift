import Foundation

public enum QualityMetric: String, Codable, CaseIterable, Identifiable, Sendable {
    case psnr
    case ssim
    case vmaf

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .psnr: "PSNR"
        case .ssim: "SSIM"
        case .vmaf: "VMAF"
        }
    }

    public var filterName: String {
        switch self {
        case .psnr: "psnr"
        case .ssim: "ssim"
        case .vmaf: "libvmaf"
        }
    }

    public var subtitle: String {
        switch self {
        case .psnr: "峰值信噪比，越高越好；结果单位 dB"
        case .ssim: "结构相似度，0–1，越高越好"
        case .vmaf: "Netflix 感知视频质量，0–100，越高越好"
        }
    }
}

public enum VMAFModelChoice: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto
    case hd
    case hdNeg
    case uhd
    case uhdNeg
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: "自动（按参考分辨率选择）"
        case .hd: "vmaf_v0.6.1（1080p 及以下默认）"
        case .hdNeg: "vmaf_v0.6.1neg（手机/小屏观看）"
        case .uhd: "vmaf_4k_v0.6.1（4K 观看）"
        case .uhdNeg: "vmaf_4k_v0.6.1neg（4K 负向模型）"
        case .custom: "本地 JSON 模型…"
        }
    }
}

public enum VMAFPool: String, Codable, CaseIterable, Identifiable, Sendable {
    case mean
    case harmonic_mean
    case min

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .mean: "mean（算术平均）"
        case .harmonic_mean: "harmonic_mean（调和平均）"
        case .min: "min（最低帧）"
        }
    }
}

public struct QualityOptions: Codable, Hashable, Sendable {
    public var metrics: Set<QualityMetric> = [.psnr, .ssim, .vmaf]
    public var vmafModel: VMAFModelChoice = .auto
    public var customModelPath: String = ""
    public var pool: VMAFPool = .mean
    public var subsample: Int = 0
    public var preferHardwareDecode: Bool = false
    public var startTime: String = ""
    public var duration: String = ""

    public init() {}
}

public struct QualityInvocation: Hashable, Sendable {
    public var arguments: [String]
    public var statsFile: URL
    public var displayCommand: String
}

public struct QualityResult: Hashable, Sendable {
    public var metric: QualityMetric
    public var value: Double
    public var perFrame: [Double]
    public var pooledMean: Double
    public var pooledHarmonicMean: Double
    public var pooledMin: Double
    public var frameCount: Int
    public var commandDisplay: String
}

public enum QualityAnalyzerError: LocalizedError, Equatable, Sendable {
    case missingReferenceVideo
    case invalidStartTime(String)
    case invalidDuration(String)
    case customModelMissing(String)
    case unsupportedMetric(String)
    case processFailed(String)
    case statsMissing
    case parseFailed(String)

    public var errorDescription: String? {
        switch self {
        case .missingReferenceVideo: "参考视频没有可用的视频流或分辨率。"
        case .invalidStartTime(let text): "开始时间无效：\(text)"
        case .invalidDuration(let text): "评测时长无效：\(text)"
        case .customModelMissing(let path): "找不到本地 VMAF 模型文件：\(path)"
        case .unsupportedMetric(let metric): "当前 FFmpeg 不包含 \(metric) 滤镜，无法评测。"
        case .processFailed(let message): "质量评测失败：\(message)"
        case .statsMissing: "FFmpeg 执行结束，但没有生成逐帧统计文件。"
        case .parseFailed(let message): "无法解析评测结果：\(message)"
        }
    }
}

public enum QualityAnalyzer {
    public static let supportedMetrics: [QualityMetric] = [.psnr, .ssim, .vmaf]

    public static func resolvedModel(choice: VMAFModelChoice, customPath: String, referenceInfo: MediaInfo) throws -> String {
        switch choice {
        case .auto:
            let height = referenceInfo.videoStream?.height ?? 0
            return "version=" + (height >= 2160 ? "vmaf_4k_v0.6.1" : "vmaf_v0.6.1")
        case .hd:
            return "version=vmaf_v0.6.1"
        case .hdNeg:
            return "version=vmaf_v0.6.1neg"
        case .uhd:
            return "version=vmaf_4k_v0.6.1"
        case .uhdNeg:
            return "version=vmaf_4k_v0.6.1neg"
        case .custom:
            let path = (customPath as NSString).expandingTildeInPath.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else {
                throw QualityAnalyzerError.customModelMissing(customPath)
            }
            return "path=" + CommandBuilder.escapeFilterPath(path)
        }
    }

    public static func makeInvocation(
        referenceURL: URL,
        distortedURL: URL,
        metric: QualityMetric,
        referenceInfo: MediaInfo,
        options: QualityOptions,
        workDirectory: URL,
        fileStem: String = "metric"
    ) throws -> QualityInvocation {
        guard let video = referenceInfo.videoStream, let width = video.width, let height = video.height, width > 0, height > 0 else {
            throw QualityAnalyzerError.missingReferenceVideo
        }

        let startSeconds: Double?
        let startText = options.startTime.trimmingCharacters(in: .whitespacesAndNewlines)
        if startText.isEmpty {
            startSeconds = nil
        } else {
            guard let parsed = Timecode.parse(startText), parsed >= 0 else {
                throw QualityAnalyzerError.invalidStartTime(startText)
            }
            startSeconds = parsed > 0 ? parsed : nil
        }

        let durationSeconds: Double?
        let durationText = options.duration.trimmingCharacters(in: .whitespacesAndNewlines)
        if durationText.isEmpty {
            durationSeconds = nil
        } else {
            guard let parsed = Timecode.parse(durationText), parsed > 0 else {
                throw QualityAnalyzerError.invalidDuration(durationText)
            }
            durationSeconds = parsed
        }

        let statsURL: URL
        switch metric {
        case .psnr, .ssim:
            statsURL = workDirectory.appendingPathComponent("\(fileStem).\(metric.rawValue).log")
        case .vmaf:
            statsURL = workDirectory.appendingPathComponent("\(fileStem).vmaf.json")
        }

        let escapedStats = CommandBuilder.escapeFilterPath(statsURL.path)
        let preprocess = "scale=\(width):\(height):flags=bicubic,format=yuv420p,setpts=PTS-STARTPTS"
        let pair = "[0:v]\(preprocess)[dist];[1:v]\(preprocess)[ref];[dist][ref]"

        let filterGraph: String
        switch metric {
        case .psnr:
            filterGraph = "\(pair)psnr=stats_file=\(escapedStats)[out]"
        case .ssim:
            filterGraph = "\(pair)ssim=stats_file=\(escapedStats)[out]"
        case .vmaf:
            let threads = max(1, ProcessInfo.processInfo.activeProcessorCount - 1)
            let model = try resolvedModel(choice: options.vmafModel, customPath: options.customModelPath, referenceInfo: referenceInfo)
            var filterOptions = [
                "log_fmt=json",
                "log_path=\(escapedStats)",
                "n_threads=\(threads)",
                "pool=\(options.pool.rawValue)",
            ]
            if options.subsample > 0 {
                filterOptions.append("n_subsample=\(options.subsample)")
            }
            filterOptions.append("model=\(model)")
            filterGraph = "\(pair)libvmaf=\(filterOptions.joined(separator: ":"))[out]"
        }

        var arguments = ["-hide_banner", "-nostdin", "-y"]
        func appendInput(_ url: URL) {
            if options.preferHardwareDecode {
                arguments += ["-hwaccel", "videotoolbox"]
            }
            if let startSeconds {
                arguments += ["-ss", formatNumber(startSeconds)]
            }
            arguments += ["-i", url.path]
        }
        // Distorted is input 0, reference is input 1 (matching the filter graph).
        appendInput(distortedURL)
        appendInput(referenceURL)
        arguments += ["-filter_complex", filterGraph, "-map", "[out]"]
        if let durationSeconds {
            arguments += ["-t", formatNumber(durationSeconds)]
        }
        arguments += ["-an", "-sn", "-dn", "-f", "null", CommandBuilder.nullOutputPath]

        return QualityInvocation(
            arguments: arguments,
            statsFile: statsURL,
            displayCommand: "ffmpeg " + ArgumentTokenizer.shellDisplay(arguments)
        )
    }

    public static func run(
        ffmpegURL: URL,
        referenceURL: URL,
        distortedURL: URL,
        metric: QualityMetric,
        referenceInfo: MediaInfo,
        options: QualityOptions,
        workDirectory: URL
    ) async throws -> QualityResult {
        let fileManager = FileManager.default
        let invocationDirectory = workDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: invocationDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: invocationDirectory) }

        let invocation = try makeInvocation(
            referenceURL: referenceURL,
            distortedURL: distortedURL,
            metric: metric,
            referenceInfo: referenceInfo,
            options: options,
            workDirectory: invocationDirectory,
            fileStem: "\(metric.rawValue)-\(UUID().uuidString.prefix(8))"
        )

        let commandResult = try await CommandRunner.run(executable: ffmpegURL, arguments: invocation.arguments)
        guard commandResult.exitCode == 0 else {
            let tail = commandResult.stderr.split(separator: "\n").suffix(8).joined(separator: "\n")
            throw QualityAnalyzerError.processFailed(tail.isEmpty ? "FFmpeg 退出码 \(commandResult.exitCode)" : tail)
        }

        let data = (try? Data(contentsOf: invocation.statsFile)) ?? Data()
        return try parseResult(
            metric: metric,
            statsData: data,
            stderr: commandResult.stderr,
            pool: options.pool,
            commandDisplay: invocation.displayCommand
        )
    }

    // MARK: - Result parsing

    public static func parseResult(
        metric: QualityMetric,
        statsData: Data,
        stderr: String,
        pool: VMAFPool,
        commandDisplay: String = ""
    ) throws -> QualityResult {
        switch metric {
        case .psnr, .ssim:
            let text = String(decoding: statsData, as: UTF8.self)
            var values = metric == .psnr ? parsePSNRStats(text) : parseSSIMStats(text)
            if values.isEmpty {
                values = parseSummaryFallback(metric: metric, stderr: stderr)
            }
            guard !values.isEmpty else {
                throw statsData.isEmpty ? QualityAnalyzerError.statsMissing : QualityAnalyzerError.parseFailed("没有找到 \(metric.displayName) 帧数据")
            }
            let finite = values.filter(\.isFinite)
            let mean: Double
            if finite.isEmpty {
                mean = values.contains(where: { $0.isInfinite }) ? .infinity : 0
            } else {
                mean = finite.reduce(0, +) / Double(finite.count)
            }
            return QualityResult(
                metric: metric,
                value: mean,
                perFrame: values,
                pooledMean: mean,
                pooledHarmonicMean: harmonicMean(values),
                pooledMin: values.min() ?? 0,
                frameCount: values.count,
                commandDisplay: commandDisplay
            )

        case .vmaf:
            let parsed = try parseVMAFJSON(statsData, pool: pool)
            return QualityResult(
                metric: metric,
                value: parsed.value,
                perFrame: parsed.perFrame,
                pooledMean: parsed.mean,
                pooledHarmonicMean: parsed.harmonicMean,
                pooledMin: parsed.min,
                frameCount: parsed.perFrame.count,
                commandDisplay: commandDisplay
            )
        }
    }

    /// Parses libvmaf JSON (`frames[].metrics.vmaf` and `pooled_metrics.vmaf`).
    public static func parseVMAFJSON(
        _ data: Data,
        pool: VMAFPool
    ) throws -> (value: Double, perFrame: [Double], mean: Double, harmonicMean: Double, min: Double) {
        guard !data.isEmpty else { throw QualityAnalyzerError.statsMissing }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw QualityAnalyzerError.parseFailed("VMAF JSON 格式无效")
        }
        let frames = root["frames"] as? [[String: Any]] ?? []
        let perFrame: [Double] = frames.compactMap { frame in
            guard let metrics = frame["metrics"] as? [String: Any] else { return nil }
            return (metrics["vmaf"] as? NSNumber)?.doubleValue
        }
        guard !perFrame.isEmpty else {
            throw QualityAnalyzerError.parseFailed("VMAF JSON 中没有 frames[].metrics.vmaf")
        }

        let pooled = ((root["pooled_metrics"] as? [String: Any])?["vmaf"] as? [String: Any])
        let mean = (pooled?["mean"] as? NSNumber)?.doubleValue ?? (perFrame.reduce(0, +) / Double(perFrame.count))
        let harmonic = (pooled?["harmonic_mean"] as? NSNumber)?.doubleValue ?? harmonicMean(perFrame)
        let minimum = (pooled?["min"] as? NSNumber)?.doubleValue ?? (perFrame.min() ?? 0)
        let value: Double
        switch pool {
        case .mean: value = mean
        case .harmonic_mean: value = harmonic
        case .min: value = minimum
        }
        return (value, perFrame, mean, harmonic, minimum)
    }

    public static func parsePSNRStats(_ text: String) -> [Double] {
        values(in: text, key: "psnr_avg:")
    }

    public static func parseSSIMStats(_ text: String) -> [Double] {
        values(in: text, key: "All:")
    }

    private static func values(in text: String, key: String) -> [Double] {
        var result: [Double] = []
        for line in text.split(separator: "\n") {
            guard let keyRange = line.range(of: key) else { continue }
            let rest = line[keyRange.upperBound...].trimmingCharacters(in: .whitespaces)
            let token = rest.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
            if let value = parseDoubleToken(token) {
                result.append(value)
            }
        }
        return result
    }

    private static func parseSummaryFallback(metric: QualityMetric, stderr: String) -> [Double] {
        guard let regex = try? NSRegularExpression(pattern: metric == .psnr ? #"average:([0-9.]+|inf)"# : #"All:([0-9.]+)"#) else {
            return []
        }
        let lines = stderr.split(separator: "\n").map(String.init)
        for line in lines.reversed() {
            guard line.contains(metric == .psnr ? "PSNR" : "SSIM") else { continue }
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            if let match = regex.firstMatch(in: line, range: range), match.numberOfRanges > 1,
               let valueRange = Range(match.range(at: 1), in: line),
               let value = parseDoubleToken(String(line[valueRange])) {
                return [value]
            }
        }
        return []
    }

    private static func parseDoubleToken(_ token: String) -> Double? {
        switch token.lowercased() {
        case "inf", "+inf", "infinity": return .infinity
        default:
            guard let value = Double(token), !value.isNaN else { return nil }
            return value
        }
    }

    private static func harmonicMean(_ values: [Double]) -> Double {
        let positive = values.filter { $0 > 0 }
        guard positive.count == values.count, !positive.isEmpty else { return 0 }
        let reciprocalSum = positive.reduce(0.0) { $0 + 1.0 / $1 }
        guard reciprocalSum > 0, reciprocalSum.isFinite else { return 0 }
        return Double(values.count) / reciprocalSum
    }

    private static func formatNumber(_ value: Double) -> String {
        if value == value.rounded() { return String(Int(value)) }
        var text = String(format: "%.3f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}
