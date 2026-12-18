import Foundation
import FFmpegFreeUICore

enum Diagnostics {
    /// `FFmpegFreeUI --diagnose` prints the resolved FFmpeg/ffprobe, the probed
    /// capability summary and the data directories, then exits. Useful when the
    /// app cannot find a working FFmpeg on a user's Mac.
    static func runIfRequested() {
        guard CommandLine.arguments.contains("--diagnose") else { return }
        let paths = AppPaths()
        let settings = SettingsStore(fileURL: paths.settingsFile).load()
        let custom = settings.customFFmpegPath.trimmingCharacters(in: .whitespacesAndNewlines)
        print("FFmpegFreeUI macOS diagnostics")
        print("App bundle: \(Bundle.main.bundleURL.path)")
        print("Application Support: \(paths.applicationSupport.path)")
        print("Logs: \(paths.logs.path)")
        print("Custom FFmpeg path: \(custom.isEmpty ? "(auto)" : custom)")
        let candidates = FFmpegLocator.candidates(customPath: custom.isEmpty ? nil : custom)
        if candidates.isEmpty {
            print("FFmpeg candidates: none")
            print("Result: NO FFMPEG FOUND")
            exit(2)
        }
        for (index, item) in candidates.enumerated() {
            let probe = item.ffprobeURL?.path ?? "missing"
            print("Candidate \(index): [\(item.source.displayName)] \(item.ffmpegURL.path) (ffprobe: \(probe))")
        }
        let chosen = candidates[0]
        do {
            let version = try runSync(chosen.ffmpegURL, ["-hide_banner", "-version"])
            let firstLine = version.split(separator: "\n").first.map(String.init) ?? ""
            print("Selected: \(chosen.ffmpegURL.path)")
            print("Version: \(firstLine)")
            let encoders = try runSync(chosen.ffmpegURL, ["-hide_banner", "-encoders"])
            let expected = ["h264_videotoolbox", "hevc_videotoolbox", "prores_videotoolbox", "aac_at", "libx264", "libx265", "libsvtav1", "libopus", "libmp3lame"]
            let found = expected.filter { encoders.contains($0) }
            let missing = expected.filter { !encoders.contains($0) }
            print("Encoders present: \(found.joined(separator: ", "))")
            print("Encoders missing: \(missing.isEmpty ? "(none of the core list)" : missing.joined(separator: ", "))")
            if let ffprobe = chosen.ffprobeURL {
                let probeVersion = try runSync(ffprobe, ["-hide_banner", "-version"])
                print("ffprobe: \(probeVersion.split(separator: "\n").first.map(String.init) ?? "")")
            }
            print("Result: OK")
            exit(0)
        } catch {
            print("Result: FAILED - \(error.localizedDescription)")
            exit(1)
        }
    }

    private static func runSync(_ executable: URL, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "Diagnostics", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: "\(executable.lastPathComponent) exited with \(process.terminationStatus)"])
        }
        return String(decoding: data, as: UTF8.self)
    }
}
