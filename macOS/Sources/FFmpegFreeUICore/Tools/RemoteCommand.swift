import Foundation

public enum RemoteRequest: Equatable, Sendable {
    case test
    case preset(inputPath: String, presetPath: String, inPoint: String?, outPoint: String?)
    case rawFFmpeg(arguments: [String], inputPath: String?, outputPath: String?)
}

public enum RemoteCommandError: LocalizedError, Equatable, Sendable {
    case empty
    case invalid(String)
    case rawCommandMissingOutput

    public var errorDescription: String? {
        switch self {
        case .empty: "远程调用内容为空。"
        case .invalid(let message): "远程调用参数无效：\(message)"
        case .rawCommandMissingOutput: "-ffmpeg 命令的最后必须是一个输出文件路径（不能用 - 或 nothing）。"
        }
    }
}

/// Parses the same textual command-line protocol as the Windows UDP listener:
///   `-i <input> -3fui_file <preset.json> [-3fuiVideoHelperInPointTime t] [-3fuiVideoHelperOutPointTime t]`
///   `-ffmpeg -i <input> ... <output>`
///   `-test`
public enum RemoteCommandParser {
    public static func parse(_ text: String) throws -> RemoteRequest {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw RemoteCommandError.empty }
        let tokens: [String]
        do {
            tokens = try ArgumentTokenizer.tokenize(trimmed)
        } catch {
            throw RemoteCommandError.invalid((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
        guard !tokens.isEmpty else { throw RemoteCommandError.empty }
        if tokens.count == 1, tokens[0] == "-test" {
            return .test
        }

        var inputPath = ""
        var presetPath = ""
        var inPoint: String?
        var outPoint: String?

        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            switch token {
            case "-ffmpeg":
                let rawTokens = Array(tokens[(index + 1)...])
                return try parseRawFFmpeg(rawTokens)
            case "-i":
                guard index + 1 < tokens.count else { throw RemoteCommandError.invalid("-i 后面缺少输入文件路径") }
                inputPath = tokens[index + 1]
                index += 2
            case "-3fui_file":
                guard index + 1 < tokens.count else { throw RemoteCommandError.invalid("-3fui_file 后面缺少预设文件路径") }
                presetPath = tokens[index + 1]
                index += 2
            case "-3fuiVideoHelperInPointTime":
                guard index + 1 < tokens.count else { throw RemoteCommandError.invalid("-3fuiVideoHelperInPointTime 后面缺少时间") }
                inPoint = tokens[index + 1]
                index += 2
            case "-3fuiVideoHelperOutPointTime":
                guard index + 1 < tokens.count else { throw RemoteCommandError.invalid("-3fuiVideoHelperOutPointTime 后面缺少时间") }
                outPoint = tokens[index + 1]
                index += 2
            case "-test":
                return .test
            default:
                index += 1
            }
        }

        guard !inputPath.isEmpty else { throw RemoteCommandError.invalid("缺少 -i 输入文件") }
        guard !presetPath.isEmpty else { throw RemoteCommandError.invalid("缺少 -3fui_file 预设文件") }
        return .preset(inputPath: inputPath, presetPath: presetPath, inPoint: inPoint, outPoint: outPoint)
    }

    private static func parseRawFFmpeg(_ rawTokens: [String]) throws -> RemoteRequest {
        var payload = rawTokens
        // Compatibility with callers that pass the complete command as one quoted argument.
        if payload.count == 1, payload[0].contains(where: \.isWhitespace) {
            do {
                payload = try ArgumentTokenizer.tokenize(payload[0])
            } catch {
                throw RemoteCommandError.invalid((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
        }
        guard !payload.isEmpty else { throw RemoteCommandError.invalid("-ffmpeg 后面没有参数") }
        if let first = payload.first, first == "ffmpeg" || first.hasSuffix("/ffmpeg") {
            payload.removeFirst()
        }
        guard !payload.isEmpty else { throw RemoteCommandError.invalid("-ffmpeg 命令为空") }

        let normalized = normalizeRawArguments(payload)
        guard let output = normalized.last, !output.hasPrefix("-"), output != "-", output != "N/A" else {
            throw RemoteCommandError.rawCommandMissingOutput
        }
        var input: String?
        if let flagIndex = normalized.firstIndex(of: "-i"), normalized.indices.contains(flagIndex + 1) {
            input = normalized[flagIndex + 1]
        }
        return .rawFFmpeg(arguments: normalized, inputPath: input, outputPath: output)
    }

    /// Adds the queue-friendly global flags if the external caller did not provide them.
    public static func normalizeRawArguments(_ arguments: [String]) -> [String] {
        var prefix: [String] = []
        if !arguments.contains("-hide_banner") { prefix.append("-hide_banner") }
        if !arguments.contains("-nostdin") { prefix.append("-nostdin") }
        if !arguments.contains("-y") && !arguments.contains("-n") { prefix.append("-y") }
        if !arguments.contains("-progress") {
            prefix += ["-progress", "pipe:1"]
            if !arguments.contains("-stats") && !arguments.contains("-nostats") {
                prefix.append("-nostats")
            }
        }
        return prefix + arguments
    }
}
