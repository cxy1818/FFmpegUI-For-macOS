import SwiftUI
import AppKit
import FFmpegFreeUICore

struct WhisperToolView: View {
    @Bindable var model: AppModel
    @State private var inputPath = ""
    @State private var outputPath = ""
    @State private var lastAutoOutput = ""
    @State private var settings = WhisperSettings()
    @State private var localWhisperCLIPath = ""
    @State private var errorMessage: String?

    private var cliURL: URL? {
        WhisperBuilder.whisperCLIURL(customPath: localWhisperCLIPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : localWhisperCLIPath)
    }

    private var filterAvailable: Bool { model.whisperFilterAvailable }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            inputOutputCard
            modelCard
            parameterCard
            actionCard
        }
        .onAppear {
            localWhisperCLIPath = model.settings.whisperCLIPath
            if !filterAvailable, cliURL != nil {
                settings.backend = .whisperCLI
            }
        }
        .onChange(of: model.whisperFilterAvailable) { _, available in
            if !available, cliURL != nil, settings.backend == .ffmpegFilter {
                settings.backend = .whisperCLI
                if settings.outputFormat == .json { settings.outputFormat = .srt }
            }
        }
        .onChange(of: settings.backend) { _, backend in
            if backend == .whisperCLI, settings.outputFormat == .json {
                settings.outputFormat = .srt
            }
            refreshDefaultOutputIfNeeded()
        }
        .onChange(of: settings.outputFormat) { _, newFormat in
            if settings.backend == .whisperCLI && newFormat == .json {
                settings.outputFormat = .srt
            }
            refreshDefaultOutputIfNeeded()
        }
    }

    // MARK: - Input / output

    private var inputOutputCard: some View {
        Card("输入与输出", systemImage: "waveform.badge.mic", subtitle: "输入可以是任意带音频的视频或音频文件；识别结果写到独立字幕文件，媒体流本身不会重新编码") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text("输入文件")
                        .fieldLabelSmall()
                    TextField("选择要识别语音的视频或音频文件", text: $inputPath)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                        .onChange(of: inputPath) { _, _ in refreshDefaultOutputIfNeeded() }
                    Button("选择…") {
                        if let url = FileDialogs.openFile(title: "选择要生成字幕的文件", message: "选择包含语音的视频或音频文件") {
                            inputPath = url.path
                            refreshDefaultOutputIfNeeded(force: true)
                        }
                    }
                }
                HStack(spacing: 8) {
                    Text("输出类型")
                        .fieldLabelSmall()
                    Picker("输出类型", selection: $settings.outputFormat) {
                        ForEach(WhisperOutputFormat.allCases) { format in
                            Text(format.displayName + " · ." + format.fileExtension)
                                .tag(format)
                                .disabled(settings.backend == .whisperCLI && format == .json)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 360)
                    Spacer()
                }
                HStack(spacing: 8) {
                    Text("输出文件")
                        .fieldLabelSmall()
                    TextField("选择字幕输出位置", text: $outputPath)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                        .onChange(of: outputPath) { _, newValue in
                            if newValue != lastAutoOutput { /* user edited manually */ }
                        }
                    Button("另存为…") {
                        let name = suggestedOutputName()
                        if let url = FileDialogs.saveFile(title: "保存字幕/转写结果", defaultName: name) {
                            outputPath = url.path
                        }
                    }
                }
                if !inputPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   !FileManager.default.fileExists(atPath: (inputPath as NSString).expandingTildeInPath) {
                    Text("找不到输入文件：\(inputPath)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(AppTheme.warning)
                }
            }
        }
    }

    // MARK: - Model / backend

    private var modelCard: some View {
        Card("识别后端与模型", systemImage: "brain.head.profile", subtitle: "Whisper 模型不内置，需要 ggml 格式模型文件（例如 ggml-base.bin、ggml-small.bin、ggml-large-v3-turbo.bin）") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text("识别后端")
                        .fieldLabelSmall()
                    Picker("识别后端", selection: $settings.backend) {
                        Text("FFmpeg whisper 滤镜").tag(WhisperBackend.ffmpegFilter)
                        Text("whisper.cpp（whisper-cli）").tag(WhisperBackend.whisperCLI)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 380)
                    Spacer()
                }

                HStack(spacing: 8) {
                    availabilityBadge(
                        title: "FFmpeg whisper 滤镜",
                        available: filterAvailable,
                        availableText: "当前 FFmpeg 支持 whisper 滤镜",
                        missingText: "当前 FFmpeg 未包含 whisper 滤镜"
                    )
                    availabilityBadge(
                        title: "whisper-cli",
                        available: cliURL != nil,
                        availableText: cliURL?.path ?? "已找到",
                        missingText: "未找到 whisper-cli"
                    )
                }

                if settings.backend == .ffmpegFilter, !filterAvailable {
                    warningBox("当前 FFmpeg 没有 whisper 滤镜。Homebrew 的常规 ffmpeg 构建默认不包含它：可以安装带 whisper 滤镜的 FFmpeg 构建，或切换到上方“whisper.cpp（whisper-cli）”后端（brew install whisper.cpp）。")
                }
                if settings.backend == .whisperCLI {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            Text("whisper-cli")
                                .fieldLabelSmall()
                            TextField("留空自动查找，例如 /opt/homebrew/bin/whisper-cli", text: $localWhisperCLIPath)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                                .onChange(of: localWhisperCLIPath) { _, newValue in
                                    model.updateWhisperCLIPath(newValue)
                                }
                            Button("选择…") {
                                if let url = FileDialogs.openFile(title: "选择 whisper-cli 可执行文件", message: "Homebrew 的 whisper.cpp 通常安装在 /opt/homebrew/bin/whisper-cli") {
                                    localWhisperCLIPath = url.path
                                    model.updateWhisperCLIPath(url.path)
                                }
                            }
                        }
                        if cliURL == nil {
                            warningBox("未找到 whisper-cli。安装方法：brew install whisper.cpp；安装后点击“重新检测”或在上面选择可执行文件路径。")
                            Button("重新检测") {
                                model.updateWhisperCLIPath(localWhisperCLIPath)
                            }
                            .controlSize(.small)
                        } else {
                            Text("whisper-cli 后端会先用 FFmpeg 提取 16 kHz 单声道 WAV，再交给 whisper-cli 生成 SRT/文本；不读取 VAD 参数与 JSON 输出。")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                DividerLine()

                HStack(spacing: 8) {
                    Text("模型文件")
                        .fieldLabelSmall()
                    TextField("选择 ggml-*.bin 模型文件", text: $settings.modelPath)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                    Button("选择…") {
                        if let url = FileDialogs.openFile(title: "选择 Whisper ggml 模型", message: "选择 ggml-base.bin、ggml-small.bin 等模型文件", allowedExtensions: ["bin"]) {
                            settings.modelPath = url.path
                        }
                    }
                    Menu("下载页") {
                        Button("打开 Whisper 模型下载页（Hugging Face）") {
                            NSWorkspace.shared.open(URL(string: WhisperBuilder.modelDownloadPage)!)
                        }
                        Button("打开 VAD 模型下载页") {
                            NSWorkspace.shared.open(URL(string: WhisperBuilder.vadDownloadPage)!)
                        }
                    }
                    .fixedSize()
                }
                if !settings.modelPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   !FileManager.default.fileExists(atPath: (settings.modelPath as NSString).expandingTildeInPath) {
                    Text("找不到模型文件：\(settings.modelPath)")
                        .font(.system(size: 11.39))
                        .foregroundStyle(AppTheme.warning)
                }
                Text("常用模型：" + WhisperBuilder.modelSuggestions.joined(separator: "、") + "。模型越大越准确也越慢；英文专用模型文件名带 .en。")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func availabilityBadge(title: String, available: Bool, availableText: String, missingText: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: available ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(available ? AppTheme.success : AppTheme.danger)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(available ? availableText : missingText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill((available ? AppTheme.success : AppTheme.danger).opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder((available ? AppTheme.success : AppTheme.danger).opacity(0.15), lineWidth: 1))
    }

    private func warningBox(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppTheme.warning)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.warning.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - Parameters

    private var parameterCard: some View {
        Card("识别参数", systemImage: "slider.horizontal.3", subtitle: "选项对应 FFmpeg whisper 滤镜的 language / translate / queue / max_len / gpu 与 VAD 参数") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    HStack(spacing: 7) {
                        Text("语言")
                            .fieldLabelSmall()
                        Picker("语言", selection: $settings.language) {
                            ForEach(WhisperBuilder.languageOptions, id: \.self) { code in
                                Text(code == "auto" ? "auto · 自动检测" : code).tag(code)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 150)
                    }
                    Toggle("翻译成英语（-tr / translate=true）", isOn: $settings.translate)
                        .font(.system(size: 12))
                    Spacer()
                }

                HStack(spacing: 14) {
                    HStack(spacing: 7) {
                        Text("音频流索引")
                            .fieldLabelSmall()
                        TextField("0", value: $settings.audioStreamIndex, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 52)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack(spacing: 7) {
                        Text("音频缓存 queue")
                            .fieldLabelSmall()
                        Slider(value: Binding(get: { Double(settings.queueSeconds) }, set: { settings.queueSeconds = Int($0.rounded()) }), in: 1...60, step: 1)
                            .frame(width: 150)
                        Text("\(settings.queueSeconds) 秒")
                            .font(.system(size: 11.5, design: .monospaced))
                            .frame(width: 46, alignment: .trailing)
                    }
                    Spacer()
                }

                if settings.backend == .ffmpegFilter {
                    HStack(spacing: 14) {
                        HStack(spacing: 7) {
                            Text("GPU 加速")
                                .fieldLabelSmall()
                            Picker("GPU 模式", selection: $settings.gpuMode) {
                                ForEach(WhisperGPUMode.allCases) { mode in
                                    Text(mode.displayName).tag(mode)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(width: 170)
                        }
                        if settings.gpuMode == .enabled {
                            HStack(spacing: 7) {
                                Text("GPU 设备")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                TextField("0", value: $settings.gpuDevice, format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 46)
                                    .multilineTextAlignment(.trailing)
                            }
                        }
                        HStack(spacing: 7) {
                            Text("片段最大字符")
                                .fieldLabelSmall()
                            Slider(value: Binding(get: { Double(settings.maxLineLength) }, set: { settings.maxLineLength = Int($0.rounded()) }), in: 0...100, step: 1)
                                .frame(width: 120)
                            Text(settings.maxLineLength == 0 ? "不限" : "\(settings.maxLineLength)")
                                .font(.system(size: 11.5, design: .monospaced))
                                .frame(width: 32, alignment: .trailing)
                        }
                        Spacer()
                    }
                } else {
                    HStack(spacing: 10) {
                        Text("GPU 加速")
                            .fieldLabelSmall()
                        Picker("GPU 模式", selection: $settings.gpuMode) {
                            Text("自动").tag(WhisperGPUMode.auto)
                            Text("禁用（-ng）").tag(WhisperGPUMode.disabled)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 176)
                        Text("whisper-cli 默认使用 Metal GPU；可显式禁用，不传递 VAD 与片段字符参数。")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                        Spacer()
                    }
                }

                if settings.backend == .ffmpegFilter {
                    DividerLine()
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 8) {
                            Text("VAD 模型")
                                .fieldLabelSmall()
                            TextField("可选：silero VAD ggml 模型（留空关闭 VAD）", text: $settings.vadModelPath)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                            Button("选择…") {
                                if let url = FileDialogs.openFile(title: "选择 VAD 模型", message: "选择 whisper.cpp 使用的 VAD 模型，例如 ggml-silero-v6.2.0.bin", allowedExtensions: ["bin"]) {
                                    settings.vadModelPath = url.path
                                }
                            }
                        }
                        if !settings.vadModelPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            HStack(spacing: 16) {
                                parameterSlider(title: "VAD 阈值", value: $settings.vadThreshold, range: 0...1, text: String(format: "%.2f", settings.vadThreshold))
                                parameterSlider(title: "最短语音", value: $settings.vadMinSpeechDuration, range: 0...5, text: String(format: "%.2f s", settings.vadMinSpeechDuration))
                                parameterSlider(title: "最短静音", value: $settings.vadMinSilenceDuration, range: 0...5, text: String(format: "%.2f s", settings.vadMinSilenceDuration))
                            }
                        }
                        Text("VAD 用于按语音/静音边界切分长音频，减少静音导致的重复或漏字；不设置也能识别。推荐模型：ggml-silero-v6.2.0.bin。")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func parameterSlider(title: String, value: Binding<Double>, range: ClosedRange<Double>, text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text(text)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            Slider(value: value, in: range)
                .frame(width: 120)
        }
    }

    // MARK: - Action

    private var actionCard: some View {
        Card("生成并加入队列", systemImage: "text.badge.plus", subtitle: "任务进入编码队列后可以暂停/继续/停止，并保存完整日志；识别完成后输出文件即为字幕") {
            VStack(alignment: .leading, spacing: 12) {
                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 11.5))
                        .foregroundStyle(AppTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }

                DisclosureGroup("查看将要执行的命令") {
                    VStack(alignment: .leading, spacing: 8) {
                        if let preview = previewCommands() {
                            ForEach(Array(preview.enumerated()), id: \.offset) { _, command in
                                ScrollView(.horizontal, showsIndicators: false) {
                                    Text(command)
                                        .font(.system(size: 11, design: .monospaced))
                                        .textSelection(.enabled)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(9)
                                }
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(nsColor: .textBackgroundColor).opacity(0.86)))
                            }
                        } else {
                            Text("填写输入文件、模型与输出位置后这里会显示命令预览。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 8)
                }
                .font(.system(size: 12, weight: .semibold))

                HStack(spacing: 10) {
                    Text(outputSummaryText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button {
                        enqueue()
                    } label: {
                        Label("加入队列", systemImage: "plus.rectangle.on.rectangle")
                    }
                    .buttonStyle(ToneButtonStyle())
                    .disabled(inputPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    // MARK: - Helpers

    private func expandedInputURL() -> URL {
        URL(fileURLWithPath: (inputPath as NSString).expandingTildeInPath).standardizedFileURL
    }

    private var outputSummaryText: String {
        if outputPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           inputPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "输出：选择输入文件后自动生成 .\(settings.outputFormat.fileExtension) 文件"
        }
        return "输出：\(resolvedOutputURL().path)"
    }

    private func resolvedOutputURL() -> URL {
        let trimmed = outputPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath).standardizedFileURL
        }
        return WhisperBuilder.defaultOutputURL(inputURL: expandedInputURL(), format: settings.outputFormat)
    }

    private func suggestedOutputName() -> String {
        let input = expandedInputURL()
        let stem = input.deletingPathExtension().lastPathComponent
        return "\(stem.isEmpty ? "subtitle" : stem).\(settings.outputFormat.fileExtension)"
    }

    private func refreshDefaultOutputIfNeeded(force: Bool = false) {
        let input = expandedInputURL()
        if input.path.isEmpty || input.lastPathComponent.isEmpty { return }
        let auto = WhisperBuilder.defaultOutputURL(inputURL: input, format: settings.outputFormat).path
        if force || outputPath.isEmpty || outputPath == lastAutoOutput {
            outputPath = auto
        }
        lastAutoOutput = auto
    }

    private func previewCommands() -> [String]? {
        let input = expandedInputURL()
        guard !inputPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let output = resolvedOutputURL()
        let wav = model.paths.toolsDirectory.appendingPathComponent("whisper-preview.wav")
        do {
            let steps = try WhisperBuilder.buildSteps(inputURL: input, outputURL: output, settings: settings, whisperCLIURL: cliURL, wavURL: wav)
            return steps.map { $0.displayCommandLine() }
        } catch {
            return nil
        }
    }

    private func enqueue() {
        errorMessage = nil
        guard let ffmpeg = model.installation?.ffmpegURL, model.ffmpegReady else {
            errorMessage = "FFmpeg 不可用，请先检查设置。"
            return
        }
        let input = expandedInputURL()
        guard FileManager.default.fileExists(atPath: input.path) else {
            errorMessage = "找不到输入文件：\(input.path)"
            return
        }
        let output = resolvedOutputURL()
        // Normalize the output extension to the chosen format so whisper-cli's -of prefix matches.
        let actualExt = output.pathExtension.lowercased()
        guard actualExt == settings.outputFormat.fileExtension else {
            errorMessage = "输出文件扩展名应为 .\(settings.outputFormat.fileExtension)，当前是 .\(actualExt)。请修改输出文件名或更改输出类型。"
            return
        }
        let wav = model.paths.toolsDirectory.appendingPathComponent("whisper-\(UUID().uuidString).wav")
        do {
            try model.paths.ensureDirectories()
            let steps = try WhisperBuilder.buildSteps(inputURL: input, outputURL: output, settings: settings, whisperCLIURL: cliURL, wavURL: wav)
            _ = model.queue.enqueueCustom(
                name: "Whisper · \(input.lastPathComponent)",
                kind: .whisper,
                inputPath: input.path,
                outputPath: output.path,
                presetName: "Whisper 字幕（\(settings.backend == .ffmpegFilter ? "FFmpeg 滤镜" : "whisper-cli")）",
                steps: steps,
                binaryPath: ffmpeg,
                expectedDuration: nil
            )
            model.statusMessage = "Whisper 任务已加入队列"
            model.sidebarSelection = .queue
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

private extension Text {
    func fieldLabelSmall() -> some View {
        self
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .frame(width: 88, alignment: .leading)
    }
}
