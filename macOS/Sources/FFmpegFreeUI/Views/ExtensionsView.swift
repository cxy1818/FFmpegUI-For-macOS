import SwiftUI
import AppKit
import FFmpegFreeUICore

struct ExtensionsView: View {
    @Bindable var model: AppModel
    @State private var plugins: [InstalledPlugin] = []
    @State private var scanErrors: [String] = []
    @State private var selectedPluginID: String?
    @State private var pluginInputPath = ""
    @State private var pluginOutputPath = ""
    @State private var pluginExtraArguments = ""
    @State private var pluginError: String?
    @State private var remotePortText = ""
    @State private var hasAppeared = false

    private var pluginsDirectory: URL {
        PluginScanner.pluginsDirectory(base: model.paths.applicationSupport)
    }

    private var selectedPlugin: InstalledPlugin? {
        plugins.first(where: { $0.id == selectedPluginID })
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(
                title: "插件与远程",
                subtitle: "macOS 原生扩展：命令行插件目录 + 兼容 Windows 版协议的 UDP 远程调用",
                systemImage: "puzzlepiece.extension"
            )
            .padding(.horizontal, AppTheme.pagePadding)
            .padding(.top, 20)
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    pluginCard
                    remoteCard
                    remoteProtocolCard
                }
                .padding(.horizontal, AppTheme.pagePadding)
                .padding(.bottom, AppTheme.pagePadding)
            }
        }
        .onAppear {
            if !hasAppeared {
                hasAppeared = true
                remotePortText = "\(model.settings.normalizedRemotePort)"
                preparePluginsDirectory()
            }
            rescanPlugins()
        }
    }

    // MARK: - Plugins

    private var pluginCard: some View {
        Card("原生插件", systemImage: "puzzlepiece.extension", subtitle: "每个插件是 Plugins/ 下的一个文件夹，包含 plugin.json 与可执行文件；旧版 Windows .3fui.dll 不会被加载", trailing: AnyView(pluginTrailing)) {
            VStack(alignment: .leading, spacing: 12) {
                if plugins.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("还没有安装插件。")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("点击“打开插件目录”，按照目录内自动生成的 README.md 放入自己的插件文件夹（plugin.json + 可执行脚本/程序），然后点击“重新扫描”。插件会以你的用户权限运行并由编码队列调度。")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.03)))
                } else {
                    VStack(spacing: 7) {
                        ForEach(plugins) { plugin in
                            Button {
                                selectedPluginID = plugin.id
                                pluginError = nil
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: selectedPluginID == plugin.id ? "puzzlepiece.extension.fill" : "puzzlepiece.extension")
                                        .foregroundStyle(selectedPluginID == plugin.id ? AppTheme.brand : .secondary)
                                        .frame(width: 20)
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 7) {
                                            Text(plugin.displayName)
                                                .font(.system(size: 12.5, weight: .semibold))
                                            Badge(text: "v\(plugin.manifest.version)", color: .secondary)
                                            Text(plugin.manifest.id)
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .foregroundStyle(.tertiary)
                                        }
                                        if !plugin.manifest.description.isEmpty {
                                            Text(plugin.manifest.description)
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(.secondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        Text(plugin.executableURL.path)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer(minLength: 4)
                                    if selectedPluginID == plugin.id {
                                        Badge(text: "已选择", color: AppTheme.brand)
                                    }
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(selectedPluginID == plugin.id ? AppTheme.brand.opacity(0.07) : Color.primary.opacity(0.03))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(selectedPluginID == plugin.id ? AppTheme.brand.opacity(0.35) : Color.primary.opacity(0.06), lineWidth: 1)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !scanErrors.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(scanErrors.enumerated()), id: \.offset) { _, message in
                            Text("• " + message)
                                .font(.system(size: 11.5))
                                .foregroundStyle(AppTheme.warning)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.warning.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                if let plugin = selectedPlugin {
                    DividerLine()
                    pluginRunner(plugin)
                }
            }
        }
    }

    private var pluginTrailing: some View {
        HStack(spacing: 6) {
            Button {
                rescanPlugins()
            } label: {
                Label("重新扫描", systemImage: "arrow.clockwise")
            }
            .controlSize(.small)
            Button {
                preparePluginsDirectory()
                model.revealInFinder(pluginsDirectory.appendingPathComponent("README.md"))
            } label: {
                Label("打开插件目录", systemImage: "folder")
            }
            .controlSize(.small)
        }
    }

    @ViewBuilder
    private func pluginRunner(_ plugin: InstalledPlugin) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("运行“\(plugin.displayName)”")
                    .font(.system(size: 12.5, weight: .semibold))
                Badge(text: "命令行插件", color: AppTheme.brand)
                Spacer()
            }
            HStack(spacing: 8) {
                Text("输入文件")
                    .fieldLabel()
                TextField("选择输入文件", text: $pluginInputPath)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .onChange(of: pluginInputPath) { _, newValue in
                        if pluginOutputPath.isEmpty || pluginOutputPath == suggestedPluginOutput(for: newValue, plugin: plugin) {
                            // keep empty until user asks for auto naming
                        }
                    }
                Button("选择…") {
                    if let url = FileDialogs.openFile(title: "选择插件输入文件", message: "选择交给“\(plugin.displayName)”处理的文件") {
                        pluginInputPath = url.path
                        if pluginOutputPath.isEmpty || FileManager.default.fileExists(atPath: pluginOutputPath) == false {
                            pluginOutputPath = suggestedPluginOutput(for: url.path, plugin: plugin)
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                Text("输出文件")
                    .fieldLabel()
                TextField("选择插件输出文件位置", text: $pluginOutputPath)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                Button("另存为…") {
                    let name = URL(fileURLWithPath: pluginOutputPath.isEmpty ? pluginInputPath : pluginOutputPath).lastPathComponent
                    if let url = FileDialogs.saveFile(title: "选择插件输出文件", defaultName: name.isEmpty ? "plugin-output" : name) {
                        pluginOutputPath = url.path
                    }
                }
            }
            HStack(spacing: 8) {
                Text("额外参数")
                    .fieldLabel()
                TextField("可选；按引号规则拆分后替换 {extra} 或追加到参数末尾", text: $pluginExtraArguments)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
            }
            if !pluginCommandPreview(plugin).isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("将要执行的命令")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(pluginCommandPreview(plugin))
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(9)
                    }
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(nsColor: .textBackgroundColor).opacity(0.86)))
                }
            }
            if let pluginError {
                Text(pluginError)
                    .font(.system(size: 11.5))
                    .foregroundStyle(AppTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Text("插件任务使用自己的可执行文件运行，不经过 FFmpeg；输出文件存在即视为成功。")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button {
                    enqueuePlugin(plugin)
                } label: {
                    Label("加入队列", systemImage: "plus.rectangle.on.rectangle")
                }
                .buttonStyle(ToneButtonStyle())
                .disabled(pluginInputPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || pluginOutputPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func suggestedPluginOutput(for input: String, plugin: InstalledPlugin) -> String {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
        let url = URL(fileURLWithPath: (input as NSString).expandingTildeInPath)
        let ext = (plugin.manifest.outputExtension ?? url.pathExtension).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let stem = url.deletingPathExtension().lastPathComponent + "_plugin"
        return url.deletingLastPathComponent().appendingPathComponent(ext.isEmpty ? stem : "\(stem).\(ext)").path
    }

    private func pluginCommandPreview(_ plugin: InstalledPlugin) -> String {
        let input = URL(fileURLWithPath: pluginInputPath.isEmpty ? "<input>" : (pluginInputPath as NSString).expandingTildeInPath)
        let output = URL(fileURLWithPath: pluginOutputPath.isEmpty ? "<output>" : (pluginOutputPath as NSString).expandingTildeInPath)
        let extra = (try? ArgumentTokenizer.tokenize(pluginExtraArguments)) ?? []
        let args = PluginScanner.buildArguments(manifest: plugin.manifest, inputURL: input, outputURL: output, extraArguments: extra)
        return ArgumentTokenizer.shellDisplay([plugin.executableURL.path] + args)
    }

    private func enqueuePlugin(_ plugin: InstalledPlugin) {
        pluginError = nil
        let inputURL = URL(fileURLWithPath: (pluginInputPath as NSString).expandingTildeInPath).standardizedFileURL
        let outputURL = URL(fileURLWithPath: (pluginOutputPath as NSString).expandingTildeInPath).standardizedFileURL
        guard FileManager.default.fileExists(atPath: inputURL.path) else {
            pluginError = "找不到输入文件：\(inputURL.path)"
            return
        }
        guard inputURL.path != outputURL.path else {
            pluginError = "输出文件不能与输入文件相同，否则插件可能覆盖正在读取的输入。"
            return
        }
        let extra: [String]
        do {
            extra = try ArgumentTokenizer.tokenize(pluginExtraArguments)
        } catch {
            pluginError = "额外参数无效：\((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)"
            return
        }
        try? FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let step = TaskStep(
            title: "插件 · \(plugin.displayName)",
            arguments: PluginScanner.buildArguments(manifest: plugin.manifest, inputURL: inputURL, outputURL: outputURL, extraArguments: extra),
            isNullOutput: false,
            writesOutput: true,
            executablePath: plugin.executableURL.path
        )
        _ = model.queue.enqueueCustom(
            name: "插件 · \(plugin.displayName) · \(inputURL.lastPathComponent)",
            kind: .plugin,
            inputPath: inputURL.path,
            outputPath: outputURL.path,
            presetName: plugin.displayName,
            steps: [step],
            binaryPath: plugin.executableURL,
            expectedDuration: nil
        )
        model.statusMessage = "插件任务已加入队列：\(plugin.displayName)"
        model.sidebarSelection = .queue
    }

    private func preparePluginsDirectory() {
        try? PluginScanner.writeReadme(to: pluginsDirectory)
    }

    private func rescanPlugins() {
        let result = PluginScanner.scan(directory: pluginsDirectory)
        plugins = result.plugins
        scanErrors = result.errors
        if let selectedPluginID, !plugins.contains(where: { $0.id == selectedPluginID }) {
            self.selectedPluginID = nil
        }
        if selectedPluginID == nil { selectedPluginID = plugins.first?.id }
    }

    // MARK: - Remote control

    private var remoteEnabledBinding: Binding<Bool> {
        Binding(
            get: { model.settings.remoteEnabled },
            set: { newValue in
                if newValue {
                    // Apply the port text before enabling so the listener starts on the visible port.
                    if let port = Int(remotePortText.trimmingCharacters(in: .whitespacesAndNewlines)), (1...65535).contains(port) {
                        model.settings.remotePort = port
                    }
                }
                model.settings.remoteEnabled = newValue
            }
        )
    }

    private var remoteCard: some View {
        Card("UDP 远程调用", systemImage: "antenna.radiowaves.left.and.right", subtitle: "兼容 Windows 版的文本命令行协议；仅绑定本机回环地址 127.0.0.1，不接受局域网连接") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("启用远程调用监听", isOn: remoteEnabledBinding)
                    .font(.system(size: 12.5, weight: .semibold))

                HStack(spacing: 10) {
                    Text("监听端口")
                        .fieldLabel()
                    TextField("10591", text: $remotePortText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 96)
                    Button("应用端口") {
                        let trimmed = remotePortText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard let port = Int(trimmed), (1...65535).contains(port) else {
                            model.alert = AppAlert(title: "端口无效", message: "端口必须是 1–65535 之间的整数。")
                            return
                        }
                        remotePortText = String(port)
                        model.settings.remotePort = port
                        model.syncRemoteControl()
                    }
                    Spacer()
                }

                HStack(alignment: .top, spacing: 9) {
                    let server = model.remoteServer
                    StatusDot(color: server.isRunning ? AppTheme.success : (server.lastError != nil ? AppTheme.danger : .secondary), pulsing: server.isRunning)
                        .padding(.top, 3)
                    VStack(alignment: .leading, spacing: 3) {
                        if server.isRunning {
                            Text("正在监听 127.0.0.1:\(server.boundPort ?? model.settings.normalizedRemotePort)")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("请求会加入编码队列；如果队列开启了“自动开始”，新任务会立即执行。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        } else if let error = server.lastError {
                            Text(error)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(AppTheme.danger)
                                .textSelection(.enabled)
                        } else {
                            Text("监听未启用")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("开启后，本机其他程序（例如非编软件的脚本）可以通过 UDP 把编码任务发送给 FFmpegFreeUI。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.035)))

                if let request = model.remoteServer.lastRequestText {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("最近一次请求")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(request)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        if let reply = model.remoteServer.lastReplyText {
                            Text("回复：\(reply)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(reply.hasPrefix("OK") ? AppTheme.success : AppTheme.danger)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.03)))
                }
            }
        }
    }

    private var remoteProtocolCard: some View {
        Card("协议与示例", systemImage: "terminal", subtitle: "每条 UDP 报文是一行 UTF-8 文本；成功回复以 OK: 开头，错误回复以 ERROR: 开头") {
            VStack(alignment: .leading, spacing: 10) {
                commandExample(
                    title: "测试连通性",
                    command: "printf '%s' '-test' | nc -u -w1 127.0.0.1 \(model.settings.normalizedRemotePort)"
                )
                commandExample(
                    title: "用预设文件添加编码任务（支持 Mac 版导出预设与 Windows 版 3FUI 预设）",
                    command: "printf '%s' '-i /path/to/input.mp4 -3fui_file /path/to/preset.json' | nc -u -w1 127.0.0.1 \(model.settings.normalizedRemotePort)"
                )
                commandExample(
                    title: "可选：由 VideoHelper 等工具提供的入点/出点（HH:MM:SS 或秒数）",
                    command: "printf '%s' '-i /path/to/input.mp4 -3fui_file /path/to/preset.json -3fuiVideoHelperInPointTime 00:00:10 -3fuiVideoHelperOutPointTime 00:01:00' | nc -u -w1 127.0.0.1 \(model.settings.normalizedRemotePort)"
                )
                commandExample(
                    title: "原始 FFmpeg 命令（自动补齐 -hide_banner -nostdin -y -progress）",
                    command: "printf '%s' '-ffmpeg -i /path/to/input.mp4 -c:v libx264 -crf 22 /path/to/output.mp4' | nc -u -w1 127.0.0.1 \(model.settings.normalizedRemotePort)"
                )
                Text("macOS 版把监听限制在 127.0.0.1，因此不能从其他设备直接远程调用；如确有跨设备需求，建议后续在独立的认证层中实现，而不是直接暴露本机 UDP 端口。路径请使用绝对路径。")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func commandExample(title: String, command: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                Spacer()
                Button {
                    model.copyToPasteboard(command)
                } label: {
                    Label("复制", systemImage: "doc.on.doc")
                }
                .controlSize(.mini)
                .buttonStyle(.borderless)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Text(command)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(9)
            }
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(nsColor: .textBackgroundColor).opacity(0.86)))
        }
    }
}

private extension Text {
    func fieldLabel() -> some View {
        self
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .frame(width: 78, alignment: .leading)
    }
}
