import SwiftUI
import AppKit
import FFmpegFreeUICore

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        TabView {
            GeneralSettingsView(model: model)
                .tabItem { Label("通用", systemImage: "gearshape") }
            FFmpegSettingsView(model: model)
                .tabItem { Label("FFmpeg", systemImage: "cpu") }
            QueueSettingsView(model: model)
                .tabItem { Label("队列与恢复", systemImage: "list.bullet.rectangle") }
            DataSettingsView(model: model)
                .tabItem { Label("数据与关于", systemImage: "internaldrive") }
        }
        .padding(4)
    }
}

// MARK: - General

private struct GeneralSettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("外观") {
                Picker("界面外观", selection: $model.settings.appearance) {
                    ForEach(AppAppearance.allCases) { appearance in
                        Text(appearance.displayName).tag(appearance)
                    }
                }
                .pickerStyle(.segmented)
                Text("macOS 版使用原生 SwiftUI / AppKit 控件与系统材质，不再包含 LakeUI 渲染、HDR 或 DirectX 设置。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("完成提示") {
                Toggle("任务完成或失败时播放系统提示音并跳转 Dock 图标", isOn: $model.settings.playSoundOnFinish)
                Text("完成播放 Glass 提示音，失败播放 Basso；使用系统声音，不额外打包 Windows 版 WAV 资源。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("快捷键") {
                shortcutRow("⌘O", "添加媒体文件")
                shortcutRow("⇧⌘O", "添加文件夹")
                shortcutRow("⌘↩", "将准备文件加入队列")
                shortcutRow("⌥⌘I", "显示 / 隐藏命令预览")
                shortcutRow("⇧⌘R", "开始全部队列任务")
                shortcutRow("⌘1 – ⌘6", "切换准备文件 / 参数面板 / 编码队列 / 集成工具 / 性能监控 / 插件与远程")
            }

            Section("当前产品形态") {
                Text("当前已包含：准备文件、参数面板、预设管理、FFmpeg 能力检测、编码队列与崩溃恢复、合并 / 混流 / 抽流、比特率可视化、PSNR / SSIM / VMAF 质量评测、Whisper 字幕（FFmpeg 滤镜或 whisper-cli）、原生性能监控、命令行插件与 UDP 远程调用。仅 Agent 智能体仍在后续阶段。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
    }

    private func shortcutRow(_ keys: String, _ title: String) -> some View {
        HStack {
            Text(keys)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            Text(title)
                .font(.system(size: 12))
            Spacer()
        }
    }
}

// MARK: - FFmpeg

private struct FFmpegSettingsView: View {
    @Bindable var model: AppModel
    @State private var customPath = ""

    var body: some View {
        Form {
            Section("当前 FFmpeg") {
                HStack(alignment: .top, spacing: 10) {
                    statusIcon
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.ffmpegStatusText)
                            .font(.system(size: 13, weight: .semibold))
                            .textSelection(.enabled)
                        if let installation = model.installation {
                            Text(installation.ffmpegURL.path)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .lineLimit(2)
                                .truncationMode(.middle)
                        }
                    }
                    Spacer(minLength: 8)
                    if model.ffmpegStatus == .searching {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("重新检测") {
                            Task { @MainActor in await model.refreshFFmpeg() }
                        }
                        .controlSize(.small)
                    }
                }

                if model.ffmpegReady {
                    LabeledContent("能力概览") {
                        Text(model.capabilities.summaryText)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("版本") {
                        Text(model.ffmpegShortVersion)
                            .font(.system(size: 11.5, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    if let probed = model.lastFFmpegProbeDate {
                        LabeledContent("最近检测") {
                            Text(probed.formatted(date: .abbreviated, time: .standard))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let notice = model.ffmpegNotice {
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(AppTheme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if case .failed(let message) = model.ffmpegStatus {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(AppTheme.danger)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if case .missing = model.ffmpegStatus {
                    Text("没有在应用内置目录、自定义路径、Homebrew 或 /usr/bin 中找到可执行的 ffmpeg。请运行 Scripts/fetch-ffmpeg.sh 或 Scripts/build-ffmpeg.sh 打包内置版本，或在下方指定自制 FFmpeg。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("自定义 FFmpeg 路径") {
                HStack(spacing: 8) {
                    TextField("留空表示自动查找（内置 → Homebrew → 系统）", text: $customPath)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                    Button("浏览…") {
                        if let url = FileDialogs.openFile(title: "选择 ffmpeg 可执行文件", message: "可以选择 ffmpeg 二进制本身，也可以选择包含 ffmpeg 的目录") {
                            var chosen = url
                            var isDirectory: ObjCBool = false
                            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                                chosen = url.appendingPathComponent("ffmpeg")
                            }
                            customPath = chosen.path
                        }
                    }
                }
                HStack {
                    Text("留空时优先使用应用内置的 Contents/Helpers/ffmpeg，然后依次检查 Homebrew 常见路径和 /usr/bin。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("恢复自动") {
                        customPath = ""
                        model.updateCustomFFmpegPath("")
                    }
                    Button("应用并重新检测") {
                        model.updateCustomFFmpegPath(customPath)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            Section("内置编码器可用性") {
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("视频")
                            .font(.system(size: 12, weight: .semibold))
                        ForEach(VideoCodec.allCases.filter { $0 != .copy && $0 != .disabled }) { codec in
                            availabilityRow(codec.displayName, available: model.ffmpegReady && model.capabilities.supports(codec))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 5) {
                        Text("音频")
                            .font(.system(size: 12, weight: .semibold))
                        ForEach(AudioCodec.allCases.filter { $0 != .copy && $0 != .disabled }) { codec in
                            availabilityRow(codec.displayName, available: model.ffmpegReady && model.capabilities.supports(codec))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("可用性来自 ffmpeg -encoders 的实际探测结果。缺失的编码器不会出现在命令中；请使用内置完整构建，或在自定义 FFmpeg 中启用对应组件。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !model.capabilities.hwaccels.isEmpty {
                    Text("硬件加速：" + model.capabilities.hwaccels.sorted().joined(separator: "、"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            customPath = model.settings.customFFmpegPath
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch model.ffmpegStatus {
        case .ready:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(AppTheme.success).font(.system(size: 18))
        case .searching:
            Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(AppTheme.warning).font(.system(size: 18))
        case .missing, .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(AppTheme.danger).font(.system(size: 18))
        }
    }

    private func availabilityRow(_ name: String, available: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: available ? "checkmark.circle.fill" : "minus.circle")
                .font(.system(size: 10.5))
                .foregroundStyle(available ? AppTheme.success : Color.secondary.opacity(0.55))
            Text(name)
                .font(.system(size: 11.5))
                .foregroundStyle(available ? .primary : .secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Queue

private struct QueueSettingsView: View {
    @Bindable var model: AppModel

    private var concurrencyBinding: Binding<Int> {
        Binding(
            get: { model.settings.concurrencyLimit },
            set: { model.settings.concurrencyLimit = min(max($0, 1), 8) }
        )
    }

    var body: some View {
        Form {
            Section("并发与调度") {
                Stepper(value: concurrencyBinding, in: 1...8) {
                    HStack {
                        Text("同时运行的任务数")
                        Spacer()
                        Text("\(model.settings.concurrencyLimit)")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(AppTheme.brand)
                    }
                }
                Text("建议按芯片与散热条件设置：轻量硬件编码可用 2–3 路；x265 / SVT-AV1 这类吃满 CPU 的软件编码建议 1 路。暂停中的任务仍占用一个并发位置。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("加入队列后自动开始（按并发上限自动补位）", isOn: $model.settings.autoStartQueue)
                Text("关闭时任务只会进入等待中，需要点击“开始”或“开始全部”。手动开始可以超过并发上限。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("输出文件") {
                Toggle("允许覆盖同名输出文件", isOn: $model.settings.overwriteExisting)
                Text("关闭（推荐）：新任务发现同名文件时自动改用 “文件名 (2).ext”。开启后，新任务会直接使用模板生成的名字并在编码时覆盖它；已经在队列中的任务不受影响。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("自恢复机制") {
                Text("每个步骤启动后，应用会把 PID、进程启动时间、可执行文件路径、当前步骤和 stdout 偏移写入磁盘。重新打开应用时：")
                    .font(.system(size: 12))
                bullet("进程仍在运行 → 重新连接并继续解析进度，日志继续追加到界面。")
                bullet("进程已正常结束且输出存在 → 标记为完成。")
                bullet("进程已消失但没有正常结束标记 → 标记为失败，可一键重置或重试。")
                HStack {
                    Spacer()
                    Button("打开队列数据目录") {
                        model.revealInFinder(model.paths.queueFile)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Circle().fill(AppTheme.brand).frame(width: 5, height: 5).padding(.top, 5)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Data & About

private struct DataSettingsView: View {
    @Bindable var model: AppModel

    private var appVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "6.6.12"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        if let build, build != short { return "\(short) (\(build))" }
        return short
    }

    var body: some View {
        Form {
            Section("FFmpegFreeUI for macOS") {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [AppTheme.brand.opacity(0.95), AppTheme.brand.opacity(0.50)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 58, height: 58)
                        Image(systemName: "film.stack")
                            .font(.system(size: 25, weight: .semibold))
                            .foregroundStyle(.black.opacity(0.82))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("FFmpegFreeUI")
                            .font(.system(size: 17, weight: .bold))
                        Text("版本 \(appVersion) · Apple Silicon · macOS 14+")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Text("原生 SwiftUI 界面；FFmpeg 作为独立进程执行全部编码任务。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                Text("上游 Windows 版的编码数据库、预设思想与工作流来自 FFmpegFreeUI（MIT）。macOS 版没有移植 WinForms / LakeUI / DirectX 渲染层，也没有包含 Windows 专用硬件编码器、AviSynth、WMI 性能监控或 Supporter 激活组件。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("数据目录") {
                pathRow(title: "设置与预设", path: model.paths.applicationSupport.path) {
                    model.revealInFinder(model.paths.settingsFile)
                }
                pathRow(title: "任务队列", path: model.paths.queueFile.path) {
                    model.revealInFinder(model.paths.queueFile)
                }
                pathRow(title: "编码日志", path: model.paths.queueLogsDirectory.path) {
                    model.revealInFinder(model.paths.queueLogsDirectory)
                }
                pathRow(title: "缓存目录", path: model.paths.caches.path) {
                    model.revealInFinder(model.paths.caches)
                }
                Text("数据保存在用户的 Application Support 与 Logs 目录，不写入应用包内部，也不使用 Windows 注册表或 exe 同目录的 Settings.json。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("FFmpeg 与许可") {
                Text("默认编码器矩阵：VideoToolbox（H.264 / HEVC / ProRes 硬件编码，硬件解码）、AudioToolbox AAC、libx264、libx265、SVT-AV1、libaom-av1、libvpx VP9、ProRes、FFV1、Opus、LAME MP3、FLAC、ALAC、PCM 等。实际可用性以当前 FFmpeg 探测结果为准。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("如果随应用分发包含 x264 / x265 的 GPL 版 FFmpeg，发布包必须同时附带对应 FFmpeg 源码与许可文本；应用自身代码仍按 MIT 许可发布。Mac App Store 沙盒分发不在本构建目标内。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
    }

    private func pathRow(title: String, path: String, reveal: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                Text(path)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            Spacer()
            Button("在 Finder 中显示", action: reveal)
                .controlSize(.small)
        }
    }
}
