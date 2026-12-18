import Foundation

public enum FFmpegProbeError: LocalizedError, Sendable {
    case failed(message: String)

    public var errorDescription: String? {
        switch self {
        case .failed(let message): message
        }
    }
}

public enum FFmpegProbe {
    public static func probe(ffmpegURL: URL) async throws -> FFmpegCapabilities {
        async let versionRun = CommandRunner.run(
            executable: ffmpegURL,
            arguments: ["-hide_banner", "-version"]
        )
        async let encoderRun = CommandRunner.run(
            executable: ffmpegURL,
            arguments: ["-hide_banner", "-encoders"]
        )
        async let decoderRun = CommandRunner.run(
            executable: ffmpegURL,
            arguments: ["-hide_banner", "-decoders"]
        )
        async let hardwareRun = CommandRunner.run(
            executable: ffmpegURL,
            arguments: ["-hide_banner", "-hwaccels"]
        )
        async let filterRun = CommandRunner.run(
            executable: ffmpegURL,
            arguments: ["-hide_banner", "-filters"]
        )
        async let muxerRun = CommandRunner.run(
            executable: ffmpegURL,
            arguments: ["-hide_banner", "-muxers"]
        )
        async let pixelFormatRun = CommandRunner.run(
            executable: ffmpegURL,
            arguments: ["-hide_banner", "-pix_fmts"]
        )

        let versionResult = try await versionRun
        guard versionResult.exitCode == 0 else {
            let detail = versionResult.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw FFmpegProbeError.failed(message: detail.isEmpty ? "ffmpeg 无法执行" : detail)
        }

        let encoderResult = try await encoderRun
        let decoderResult = try await decoderRun
        let hardwareResult = try await hardwareRun
        let filterResult = try await filterRun
        let muxerResult = try await muxerRun
        let pixelFormatResult = try await pixelFormatRun

        let versionLines = versionResult.stdout.split(separator: "\n").map(String.init)
        let version = versionLines.first(where: { $0.contains("ffmpeg version") }) ?? versionLines.first ?? ""
        let configuration = versionLines.first(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("configuration:") }) ?? ""

        return FFmpegCapabilities(
            version: version.trimmingCharacters(in: .whitespacesAndNewlines),
            configuration: configuration.trimmingCharacters(in: .whitespacesAndNewlines),
            encoders: parseCodecList(encoderResult.stdout),
            decoders: parseCodecList(decoderResult.stdout),
            hwaccels: parsePlainList(hardwareResult.stdout),
            filters: parseFilterList(filterResult.stdout),
            muxers: parseMuxerList(muxerResult.stdout),
            pixelFormats: parsePixelFormatList(pixelFormatResult.stdout),
            binaryPath: ffmpegURL.path,
            probedAt: Date()
        )
    }

    static func parseCodecList(_ output: String) -> Set<String> {
        let allowed = Set("VASFXD.BI")
        var result = Set<String>()
        for line in output.split(separator: "\n") {
            let parts = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard parts.count >= 2 else { continue }
            let flags = parts[0]
            let name = parts[1]
            guard flags.count == 6, flags.allSatisfy({ allowed.contains($0) }), name != "=", !name.hasPrefix("=") else { continue }
            result.insert(name)
        }
        return result
    }

    static func parsePlainList(_ output: String) -> Set<String> {
        var result = Set<String>()
        var inList = false
        for rawLine in output.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if !inList {
                if line.hasSuffix(":") && line.lowercased().contains("hardware acceleration") {
                    inList = true
                }
                continue
            }
            guard !line.isEmpty else { continue }
            if line.hasSuffix(":") { continue }
            result.insert(line)
        }
        // Some builds omit the heading; accept a single known name on the first line.
        if result.isEmpty {
            for rawLine in output.split(separator: "\n") {
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                guard !line.isEmpty, !line.hasSuffix(":"), !line.contains(" ") else { continue }
                result.insert(line)
            }
        }
        return result
    }

    static func parseFilterList(_ output: String) -> Set<String> {
        var result = Set<String>()
        for line in output.split(separator: "\n") {
            guard line.contains("->") else { continue }
            let parts = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard parts.count >= 3 else { continue }
            let name = parts[1]
            guard name != "=", !name.isEmpty else { continue }
            result.insert(name)
        }
        return result
    }

    static func parseMuxerList(_ output: String) -> Set<String> {
        let allowed = Set("DE.d")
        var result = Set<String>()
        for line in output.split(separator: "\n") {
            let parts = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard parts.count >= 2 else { continue }
            let flags = parts[0]
            let name = parts[1]
            // Muxer flags are a left-aligned two-character field (for example " E",
            // "DE" or "D."), so whitespace splitting yields "E", "DE" or "D".
            // FFmpeg is inconsistent about the field width across versions, so accept 1...3.
            guard (1...3).contains(flags.count),
                  flags.allSatisfy({ allowed.contains($0) }),
                  flags.contains("E"),
                  name != "=",
                  name != "supported" else { continue }
            result.insert(name)
        }
        return result
    }

    static func parsePixelFormatList(_ output: String) -> Set<String> {
        let allowed = Set("IOPSB.")
        var result = Set<String>()
        for line in output.split(separator: "\n") {
            let parts = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard parts.count >= 2 else { continue }
            let flags = parts[0]
            let name = parts[1]
            guard (4...5).contains(flags.count), flags.allSatisfy({ allowed.contains($0) }), name != "=" else { continue }
            result.insert(name)
        }
        return result
    }
}
