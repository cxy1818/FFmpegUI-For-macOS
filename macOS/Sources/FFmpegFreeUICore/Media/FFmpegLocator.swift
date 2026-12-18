import Foundation

public enum FFmpegSource: String, Codable, Sendable {
    case bundled
    case custom
    case environment
    case homebrew
    case system

    public var displayName: String {
        switch self {
        case .bundled: "应用内置"
        case .custom: "自定义路径"
        case .environment: "环境变量"
        case .homebrew: "Homebrew"
        case .system: "系统路径"
        }
    }
}

public struct FFmpegInstallation: Hashable, Sendable {
    public var ffmpegURL: URL
    public var ffprobeURL: URL?
    public var source: FFmpegSource

    public init(ffmpegURL: URL, ffprobeURL: URL?, source: FFmpegSource) {
        self.ffmpegURL = ffmpegURL
        self.ffprobeURL = ffprobeURL
        self.source = source
    }
}

public enum FFmpegLocator {
    public static func locate(customPath: String? = nil) -> FFmpegInstallation? {
        candidates(customPath: customPath).first
    }

    public static func candidates(customPath: String? = nil) -> [FFmpegInstallation] {
        var raw: [(URL, FFmpegSource)] = []

        if let env = ProcessInfo.processInfo.environment["FFMPEGFREEUI_FFMPEG"], !env.isEmpty {
            raw.append((normalizedExecutableURL(env), .environment))
        }

        if let customPath {
            let trimmed = customPath.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                raw.append((normalizedExecutableURL(trimmed), .custom))
            }
        }

        // Contents/Helpers/ffmpeg is where the packaged app carries its pinned build.
        let bundleURL = Bundle.main.bundleURL
        raw.append((bundleURL.appendingPathComponent("Contents/Helpers/ffmpeg"), .bundled))
        if let resourceURL = Bundle.main.resourceURL {
            raw.append((resourceURL.appendingPathComponent("Helpers/ffmpeg"), .bundled))
            raw.append((resourceURL.appendingPathComponent("ffmpeg"), .bundled))
        }
        if let executableURL = Bundle.main.executableURL {
            let directory = executableURL.deletingLastPathComponent()
            raw.append((directory.appendingPathComponent("ffmpeg"), .bundled))
            raw.append((directory.appendingPathComponent("../Helpers/ffmpeg").standardizedFileURL, .bundled))
        }

        // During `swift run` from the repository, also consider a helper placed next to the package.
        #if DEBUG
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        raw.append((cwd.appendingPathComponent("Helpers/ffmpeg"), .bundled))
        #endif

        raw.append((URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg"), .homebrew))
        raw.append((URL(fileURLWithPath: "/usr/local/bin/ffmpeg"), .homebrew))
        raw.append((URL(fileURLWithPath: "/opt/local/bin/ffmpeg"), .homebrew))
        raw.append((URL(fileURLWithPath: "/usr/bin/ffmpeg"), .system))

        var seen = Set<String>()
        var installations: [FFmpegInstallation] = []
        for (url, source) in raw {
            let standardized = url.standardizedFileURL
            guard seen.insert(standardized.path).inserted else { continue }
            guard FileManager.default.isExecutableFile(atPath: standardized.path) else { continue }
            installations.append(makeInstallation(ffmpegURL: standardized, source: source))
        }
        return installations
    }

    public static func makeInstallation(ffmpegURL: URL, source: FFmpegSource) -> FFmpegInstallation {
        let sibling = ffmpegURL.deletingLastPathComponent().appendingPathComponent("ffprobe")
        let ffprobe = FileManager.default.isExecutableFile(atPath: sibling.path) ? sibling : nil
        return FFmpegInstallation(ffmpegURL: ffmpegURL, ffprobeURL: ffprobe, source: source)
    }

    private static func normalizedExecutableURL(_ rawPath: String) -> URL {
        let expanded = (rawPath as NSString).expandingTildeInPath
        var url = URL(fileURLWithPath: expanded)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
            url.appendPathComponent("ffmpeg")
        }
        return url
    }
}
