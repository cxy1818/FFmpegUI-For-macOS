import Foundation

/// macOS-native replacement for the Windows `.3fui.dll` plugin ABI. A plugin is a
/// directory containing `plugin.json` and an executable. Binary .NET plugins are
/// intentionally not loaded.
public struct PluginManifest: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var version: String
    public var description: String
    public var executable: String
    public var arguments: [String]?
    public var outputExtension: String?

    public init(
        id: String,
        name: String,
        version: String = "1.0.0",
        description: String = "",
        executable: String,
        arguments: [String]? = nil,
        outputExtension: String? = nil
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.description = description
        self.executable = executable
        self.arguments = arguments
        self.outputExtension = outputExtension
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, version, description, executable, arguments, outputExtension
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        version = try container.decodeIfPresent(String.self, forKey: .version) ?? "1.0.0"
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        executable = try container.decode(String.self, forKey: .executable)
        arguments = try container.decodeIfPresent([String].self, forKey: .arguments)
        outputExtension = try container.decodeIfPresent(String.self, forKey: .outputExtension)
    }
}

public struct InstalledPlugin: Hashable, Sendable, Identifiable {
    public var manifest: PluginManifest
    public var directoryURL: URL
    public var executableURL: URL
    public var id: String { manifest.id + "|" + directoryURL.path }
    public var displayName: String { manifest.name.isEmpty ? manifest.id : manifest.name }
}

public struct PluginScanResult: Sendable {
    public var plugins: [InstalledPlugin]
    public var errors: [String]

    public static let empty = PluginScanResult(plugins: [], errors: [])
}

public enum PluginScanner {
    public static func pluginsDirectory(base: URL? = nil) -> URL {
        let appSupport = base ?? AppPaths().applicationSupport
        return appSupport.appendingPathComponent("Plugins", isDirectory: true)
    }

    public static func scan(directory: URL) -> PluginScanResult {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: directory.path) else { return .empty }
        let entries: [URL]
        do {
            entries = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        } catch {
            return PluginScanResult(plugins: [], errors: ["无法读取插件目录：\(error.localizedDescription)"])
        }

        var plugins: [InstalledPlugin] = []
        var errors: [String] = []
        let sorted = entries.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        for entry in sorted {
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: entry.path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
            let manifestURL = entry.appendingPathComponent("plugin.json")
            guard fileManager.fileExists(atPath: manifestURL.path) else {
                errors.append("\(entry.lastPathComponent)：缺少 plugin.json，已跳过。")
                continue
            }
            let manifest: PluginManifest
            do {
                let data = try Data(contentsOf: manifestURL)
                manifest = try JSONDecoder().decode(PluginManifest.self, from: data)
            } catch {
                errors.append("\(entry.lastPathComponent)：plugin.json 解析失败（\(error.localizedDescription)）。")
                continue
            }
            if manifest.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors.append("\(entry.lastPathComponent)：manifest.id 不能为空。")
                continue
            }
            if manifest.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors.append("\(entry.lastPathComponent)：manifest.name 不能为空。")
                continue
            }
            let executableRelative = manifest.executable.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !executableRelative.isEmpty, !executableRelative.hasPrefix("/") else {
                errors.append("\(entry.lastPathComponent)：executable 必须是插件目录内的相对路径。")
                continue
            }
            let directoryURL = entry.standardizedFileURL
            let candidate = directoryURL.appendingPathComponent(executableRelative).standardizedFileURL
            func trimmedPath(_ url: URL) -> String {
                url.path.hasSuffix("/") ? String(url.path.dropLast()) : url.path
            }
            let directoryPath = trimmedPath(directoryURL)
            let candidatePath = trimmedPath(candidate)
            guard candidatePath.hasPrefix(directoryPath + "/") else {
                errors.append("\(entry.lastPathComponent)：executable 不能跳出插件目录。")
                continue
            }
            guard fileManager.isExecutableFile(atPath: candidate.path) else {
                errors.append("\(entry.lastPathComponent)：找不到可执行文件 \(executableRelative)，请检查路径并执行 chmod +x。")
                continue
            }
            plugins.append(InstalledPlugin(manifest: manifest, directoryURL: directoryURL, executableURL: candidate))
        }
        return PluginScanResult(plugins: plugins, errors: errors)
    }

    /// Expands `{input}`, `{output}` and `{extra}` placeholders in the manifest's
    /// argument template. Without a template the convention is `<input> <output> [extra...]`.
    public static func buildArguments(
        manifest: PluginManifest,
        inputURL: URL,
        outputURL: URL,
        extraArguments: [String]
    ) -> [String] {
        let template = manifest.arguments ?? ["{input}", "{output}"]
        var result: [String] = []
        var usedExtraPlaceholder = false
        for token in template {
            if token == "{extra}" {
                usedExtraPlaceholder = true
                result.append(contentsOf: extraArguments)
            } else {
                result.append(
                    token
                        .replacingOccurrences(of: "{input}", with: inputURL.path)
                        .replacingOccurrences(of: "{output}", with: outputURL.path)
                )
            }
        }
        if !usedExtraPlaceholder {
            result.append(contentsOf: extraArguments)
        }
        return result
    }

    public static func makeStep(manifest: PluginManifest, inputURL: URL, outputURL: URL, extraArguments: [String]) -> TaskStep {
        let arguments = buildArguments(manifest: manifest, inputURL: inputURL, outputURL: outputURL, extraArguments: extraArguments)
        return TaskStep(
            title: "插件 · \(manifest.name)",
            arguments: arguments,
            isNullOutput: false,
            writesOutput: true,
            executablePath: nil
        )
    }

    public static func writeReadme(to directory: URL) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let readmeURL = directory.appendingPathComponent("README.md")
        guard !fileManager.fileExists(atPath: readmeURL.path) else { return }
        let text = """
        # FFmpegFreeUI macOS 插件目录

        macOS 版不再加载 Windows 的 `.3fui.dll`（.NET 程序集与 WinForms/WPF 自定义面板无法跨平台）。
        这里使用原生命令行插件协议：每个插件是一个子目录，包含 `plugin.json` 与可执行文件。

        ## plugin.json

        ```json
        {
          "id": "com.example.mytool",
          "name": "我的工具",
          "version": "1.0.0",
          "description": "把输入文件交给自己的脚本处理",
          "executable": "run.sh",
          "arguments": ["{input}", "{output}", "{extra}"],
          "outputExtension": "mp4"
        }
        ```

        - `executable`：相对插件目录的可执行文件（脚本请先 `chmod +x`）。
        - `arguments`：可选。支持 `{input}`、`{output}`、`{extra}` 占位符；省略时默认传 `{input} {output}` 再追加额外参数。
        - `outputExtension`：可选，用于建议输出文件扩展名。
        - 插件会以你自己的用户权限运行，并由编码队列执行；只安装你信任的插件。

        在应用的“插件与远程”页面点击“重新扫描”即可看到新插件，选择输入/输出文件后加入队列。
        """
        try text.write(to: readmeURL, atomically: true, encoding: .utf8)
    }
}
