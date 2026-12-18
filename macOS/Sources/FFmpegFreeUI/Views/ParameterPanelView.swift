import SwiftUI
import FFmpegFreeUICore

enum ParameterSection: String, CaseIterable, Identifiable {
    case output
    case video
    case frame
    case audio
    case filters
    case clip
    case advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .output: "输出文件"
        case .video: "视频编码"
        case .frame: "画面"
        case .audio: "音频"
        case .filters: "滤镜与字幕"
        case .clip: "剪辑"
        case .advanced: "高级参数"
        }
    }

    var icon: String {
        switch self {
        case .output: "shippingbox"
        case .video: "film"
        case .frame: "rectangle.arrowtriangle.2.outward"
        case .audio: "waveform"
        case .filters: "camera.filters"
        case .clip: "scissors"
        case .advanced: "terminal"
        }
    }
}

struct ParameterPanelView: View {
    @Bindable var model: AppModel
    @State private var section: ParameterSection = .video

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(
                title: "参数面板",
                subtitle: "所有改动即时反映到右侧命令预览；内置预设只读，另存后可自由修改",
                systemImage: "slider.horizontal.3"
            )
            .padding(.horizontal, AppTheme.pagePadding)
            .padding(.top, 20)
            .padding(.bottom, 12)

            presetBar
                .padding(.horizontal, AppTheme.pagePadding)
                .padding(.bottom, 10)

            if !model.validationIssues.isEmpty {
                issueBanner
                    .padding(.horizontal, AppTheme.pagePadding)
                    .padding(.bottom, 10)
            }

            HStack(alignment: .top, spacing: 0) {
                sectionRail
                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(width: 1)
                    .frame(maxHeight: .infinity)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        sectionContent
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Preset bar

    private var presetPickerBinding: Binding<UUID> {
        Binding(
            get: { model.selectedPresetID },
            set: { model.selectPreset(id: $0) }
        )
    }

    private var presetBar: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(AppTheme.brand.opacity(0.14))
                    .frame(width: 34, height: 34)
                Image(systemName: "bookmark.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.brand)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Picker("预设", selection: presetPickerBinding) {
                        Section("内置预设") {
                            ForEach(model.builtinPresets) { item in
                                Text(item.name).tag(item.id)
                            }
                        }
                        if !model.customPresets.isEmpty {
                            Section("我的预设") {
                                ForEach(model.customPresets) { item in
                                    Text(item.name).tag(item.id)
                                }
                            }
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(maxWidth: 310, alignment: .leading)

                    if model.hasUnsavedPresetChanges {
                        Badge(text: "有未保存修改", color: AppTheme.warning, systemImage: "circle.fill")
                    }
                    if model.selectedPresetIsBuiltin {
                        Badge(text: "内置 · 只读", color: .secondary)
                    } else {
                        Badge(text: "自定义", color: AppTheme.brand)
                    }
                }
                Text(model.preset.summary.isEmpty ? "自定义预设" : model.preset.summary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 6)

            Button {
                if model.selectedPresetIsBuiltin {
                    model.savePresetSheetPresented = true
                } else {
                    model.saveSelectedCustomPreset()
                }
            } label: {
                Label(model.selectedPresetIsBuiltin ? "另存为…" : "保存", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(ToneButtonStyle())
            .disabled(!model.selectedPresetIsBuiltin && !model.hasUnsavedPresetChanges)
            .help(model.selectedPresetIsBuiltin ? "内置预设不会被覆盖，将保存为新的自定义预设" : "保存当前自定义预设")

            Menu {
                Button("另存为…") { model.savePresetSheetPresented = true }
                Button("复制当前预设") { model.duplicateSelectedPreset() }
                Button("新建预设") { model.newPreset() }
                Divider()
                Button("导入预设…") { model.importPresetFromPanel() }
                Button("导出当前预设…") { model.exportSelectedPresetFromPanel() }
                Divider()
                Button("还原所选预设") { model.reloadSelectedPreset() }
                    .disabled(!model.hasUnsavedPresetChanges)
                Button("删除当前自定义预设", role: .destructive) { model.deleteSelectedCustomPreset() }
                    .disabled(model.selectedPresetIsBuiltin)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 16))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("预设管理")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.cornerRadius, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.72))
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }

    private var issueBanner: some View {
        let issues = model.validationIssues
        let errorCount = issues.count { $0.severity == .error }
        let tint: Color = errorCount > 0 ? AppTheme.danger : AppTheme.warning
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: errorCount > 0 ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(tint)
                Text(errorCount > 0 ? "\(errorCount) 个错误需要修正" : "\(issues.count) 条提示")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Spacer()
            }
            ForEach(issues.prefix(3)) { issue in
                HStack(alignment: .top, spacing: 6) {
                    Circle()
                        .fill(issue.severity == .error ? AppTheme.danger : AppTheme.warning)
                        .frame(width: 5, height: 5)
                        .padding(.top, 5)
                    Text(issue.message)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.primary.opacity(0.86))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if issues.count > 3 {
                Text("还有 \(issues.count - 3) 条，详见右侧命令预览。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(tint.opacity(0.28), lineWidth: 1)
        )
    }

    private var sectionRail: some View {
        ScrollView {
            VStack(spacing: 3) {
                ForEach(ParameterSection.allCases) { item in
                    Button {
                        section = item
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: item.icon)
                                .font(.system(size: 12.5, weight: .medium))
                                .frame(width: 18)
                            Text(item.title)
                                .font(.system(size: 12.5, weight: section == item ? .semibold : .regular))
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(section == item ? AppTheme.brand : .primary.opacity(0.82))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(section == item ? AppTheme.brand.opacity(0.14) : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(10)
        }
        .frame(width: 166)
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch section {
        case .output:
            OutputSectionView(model: model)
        case .video:
            VideoSectionView(model: model)
        case .frame:
            FrameSectionView(model: model)
        case .audio:
            AudioSectionView(model: model)
        case .filters:
            FilterSectionView(model: model)
        case .clip:
            ClipSectionView(model: model)
        case .advanced:
            AdvancedSectionView(model: model)
        }
    }
}

// MARK: - Output

private struct OutputSectionView: View {
    @Bindable var model: AppModel

    var body: some View {
        Card("输出容器与命名", systemImage: "shippingbox", subtitle: "容器格式决定输出扩展名；文件名模板支持占位符") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Text("容器格式")
                        .fieldLabel()
                    Picker("容器", selection: $model.preset.output.format) {
                        ForEach(OutputFormat.allCases) { format in
                            Text(format.displayName).tag(format)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 240)
                    Spacer()
                }

                HStack(spacing: 12) {
                    Text("输出位置")
                        .fieldLabel()
                    Picker("输出位置", selection: $model.preset.output.location) {
                        ForEach(OutputLocation.allCases) { location in
                            Text(location.displayName).tag(location)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 300)
                    Spacer()
                }

                if model.preset.output.location == .custom {
                    HStack(spacing: 8) {
                        Text("目录")
                            .fieldLabel()
                        TextField("选择输出目录", text: $model.preset.output.directory)
                            .textFieldStyle(.roundedBorder)
                        Button("选择…") {
                            if let directory = FileDialogs.openDirectory(title: "选择输出目录") {
                                model.preset.output.directory = directory.path
                            }
                        }
                    }
                }

                HStack(spacing: 12) {
                    Text("文件名模板")
                        .fieldLabel()
                    TextField("例如 {name}_encoded", text: $model.preset.output.filenameTemplate)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        tokenButton("{name}") { model.preset.output.filenameTemplate.append("{name}") }
                        tokenButton("{codec}") { model.preset.output.filenameTemplate.append("{codec}") }
                        tokenButton("{date}") { model.preset.output.filenameTemplate.append("{date}") }
                        tokenButton("{time}") { model.preset.output.filenameTemplate.append("{time}") }
                    }
                    Text("输出示例：\(previewFilename)")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("同名文件不会静默覆盖：默认自动追加 (2)、(3)；可在设置的队列页开启“覆盖同名文件”。")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.03)))

                DividerLine()

                Toggle("MP4 / MOV / M4A 启用 faststart（索引前置，便于网络播放）", isOn: $model.preset.output.fastStart)
                    .help("-movflags +faststart")
                Toggle("HEVC 输出添加 hvc1 标签（提升 QuickTime / Apple 播放器兼容性）", isOn: $model.preset.output.appleHEVCTag)
                    .help("-tag:v hvc1，仅对 MP4 / MOV 的 HEVC 输出生效")
                Toggle("移除输出中的字幕流（-sn）", isOn: $model.preset.output.removeSubtitles)
            }
        }

        Card("容器提示", systemImage: "info.circle", subtitle: "FFmpeg 仍会在实际运行时检查流兼容性") {
            VStack(alignment: .leading, spacing: 6) {
                tip("MP4 / MOV", "适合 H.264、HEVC、AV1、AAC、ALAC；ProRes 建议使用 MOV。")
                tip("Matroska (.mkv)", "几乎什么都能装，字幕与无损音频的推荐选择。")
                tip("WebM", "使用 VP9 / AV1 视频与 Opus 音频。")
                tip("纯音频容器", "M4A、MP3、FLAC、WAV、Opus 需要把视频编码器设为“禁用视频”。")
            }
        }
    }

    private var previewFilename: String {
        let input = model.preparedFiles.first?.url ?? URL(fileURLWithPath: "/tmp/示例视频.mp4")
        let stem = (try? OutputPlanner.renderedStem(
            template: model.preset.output.filenameTemplate,
            preset: model.preset,
            baseName: input.deletingPathExtension().lastPathComponent,
            date: Date()
        )) ?? "无效的文件名模板"
        return "\(stem).\(model.preset.output.format.fileExtension)"
    }

    private func tokenButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, design: .monospaced))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(AppTheme.brand.opacity(0.12), in: Capsule())
                .foregroundStyle(AppTheme.brand)
        }
        .buttonStyle(.plain)
        .help("插入占位符 \(title)")
    }

    private func tip(_ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .frame(width: 116, alignment: .leading)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Video

private struct VideoSectionView: View {
    @Bindable var model: AppModel

    private var codec: VideoCodec { model.preset.video.codec }

    private var codecBinding: Binding<VideoCodec> {
        Binding(get: { model.preset.video.codec }, set: { model.setVideoCodec($0) })
    }

    var body: some View {
        Card("视频编码器", systemImage: "film", subtitle: "VideoToolbox 使用 Apple 芯片硬件；软件编码器用于更高的压缩效率或特殊兼容性") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    Text("编码器")
                        .fieldLabel()
                        .padding(.top, 6)
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("视频编码器", selection: codecBinding) {
                            Section("Apple 硬件编码（VideoToolbox）") {
                                ForEach(VideoCodec.allCases.filter(\.isHardware)) { item in
                                    Text(codecLabel(item)).tag(item)
                                }
                            }
                            Section("软件编码") {
                                ForEach(VideoCodec.allCases.filter { !$0.isHardware && $0 != .copy && $0 != .disabled }) { item in
                                    Text(codecLabel(item)).tag(item)
                                }
                            }
                            Section("流控制") {
                                Text(VideoCodec.copy.displayName).tag(VideoCodec.copy)
                                Text(VideoCodec.disabled.displayName).tag(VideoCodec.disabled)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 420, alignment: .leading)

                        Text(codec.detail)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if codec == .copy || codec == .disabled {
                    streamOnlyNote
                } else {
                    DividerLine()
                    qualityControls
                    DividerLine()
                    encoderOptions
                    DividerLine()
                    Toggle("使用 VideoToolbox 硬件解码输入（-hwaccel videotoolbox）", isOn: $model.preset.video.hardwareDecode)
                        .help("先由硬件解码，再交给编码器。部分滤镜或异常输入需要软件解码，若失败请关闭。")
                        .disabled(codec == .copy || codec == .disabled)
                }
            }
        }
    }

    private var streamOnlyNote: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: codec == .copy ? "doc.on.doc" : "eye.slash")
                .foregroundStyle(AppTheme.brand)
                .padding(.top, 1)
            Text(codec == .copy
                 ? "视频流将原样复制，不能使用缩放、帧率、裁剪、滤镜或烧录字幕；剪辑只能按关键帧近似切分。"
                 : "不输出视频流。请选择一个纯音频容器（M4A、Opus、FLAC 等），并确保音频没有被禁用。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(AppTheme.brand.opacity(0.07)))
    }

    @ViewBuilder
    private var qualityControls: some View {
        if codec.supportsQuality || codec.supportsBitrate {
            VStack(alignment: .leading, spacing: 12) {
                if codec.supportsQuality && codec.supportsBitrate {
                    HStack(spacing: 12) {
                        Text("码率控制")
                            .fieldLabel()
                        Picker("码率控制", selection: $model.preset.video.rateControl) {
                            ForEach(VideoRateControl.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 250)
                        Spacer()
                    }
                }

                if model.preset.video.rateControl == .quality && codec.supportsQuality {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 12) {
                            Text("质量")
                                .fieldLabel()
                            Slider(
                                value: Binding(
                                    get: { Double(model.preset.video.quality) },
                                    set: { model.preset.video.quality = Int($0.rounded()) }
                                ),
                                in: Double(codec.qualityRange.lowerBound)...Double(codec.qualityRange.upperBound),
                                step: 1
                            )
                            .frame(maxWidth: 280)
                            TextField("", value: $model.preset.video.quality, format: .number)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 58)
                                .multilineTextAlignment(.trailing)
                            Stepper("", value: $model.preset.video.quality, in: codec.qualityRange)
                                .labelsHidden()
                        }
                        Text(codec.qualityLabel + (codec.isVideoToolbox ? "。硬件编码的 1–100 质量刻度与 x264/x265 的 CRF 不同。" : "。数值越低画质越好、文件越大。"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else if codec.supportsBitrate {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 12) {
                            Text("目标码率")
                                .fieldLabel()
                            TextField("例如 8M 或 6000k", text: $model.preset.video.bitrate)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(width: 150)
                            Text("示例：8M、12M、6000k；也支持 maxrate/bufsize 等高级参数写在“高级参数”中。")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        if codec.supportsTwoPass {
                            Toggle("启用两遍编码（第一遍只分析，不输出文件）", isOn: $model.preset.video.twoPass)
                                .help("两遍编码适合以目标码率精确控制体积；会消耗约两倍时间。")
                        }
                    }
                }
            }
        } else {
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                Text("\(codec.displayName) 不使用 CRF 或目标码率控件，质量由下方的配置或固定无损参数决定。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var encoderOptions: some View {
        VStack(alignment: .leading, spacing: 12) {
            if codec.supportsPreset {
                HStack(spacing: 12) {
                    Text(codec.presetLabel)
                        .fieldLabel()
                        .frame(width: 118, alignment: .leading)
                    Picker(codec.presetLabel, selection: $model.preset.video.preset) {
                        ForEach(codec.presetOptions, id: \.self) { option in
                            Text(presetLabel(option)).tag(option)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 250)
                    Spacer()
                }
            }

            if !codec.profileOptions.isEmpty {
                HStack(spacing: 12) {
                    Text("配置文件")
                        .fieldLabel()
                    Picker("配置文件", selection: $model.preset.video.profile) {
                        Text("自动").tag("")
                        ForEach(codec.profileOptions, id: \.self) { option in
                            Text(profileLabel(option, codec: codec)).tag(option)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 250)
                    Spacer()
                }
            }

            if !codec.pixelFormatOptions.isEmpty {
                HStack(spacing: 12) {
                    Text("像素格式")
                        .fieldLabel()
                    Picker("像素格式", selection: $model.preset.video.pixelFormat) {
                        Text("自动（由编码器决定）").tag("")
                        ForEach(codec.pixelFormatOptions, id: \.self) { option in
                            Text(option).tag(option)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 250)
                    Spacer()
                }
            }

            if codec.isVideoToolbox && codec != .proresVideoToolbox {
                HStack(spacing: 12) {
                    Text("编码取向")
                        .fieldLabel()
                    Picker("编码取向", selection: $model.preset.video.speedMode) {
                        ForEach(VideoSpeedMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 240)
                    Spacer()
                }
            }
            if codec.isVideoToolbox {
                Toggle("硬件不可用时允许回退到软件编码（-allow_sw 1）", isOn: $model.preset.video.allowSoftwareFallback)
                    .help("开启后，VideoToolbox 在硬件会话不可用时会回退到 Apple 软件实现（例如 ProRes 在部分 Mac 上需要此选项）。")
            }
        }
    }

    private func codecLabel(_ item: VideoCodec) -> String {
        if model.ffmpegReady, !model.capabilities.supports(item) {
            return "\(item.displayName)（当前 FFmpeg 未包含）"
        }
        return item.displayName
    }

    private func presetLabel(_ option: String) -> String {
        switch codec {
        case .libx264, .libx265:
            let names: [String: String] = [
                "ultrafast": "ultrafast · 极快", "superfast": "superfast", "veryfast": "veryfast",
                "faster": "faster", "fast": "fast", "medium": "medium · 均衡（默认）",
                "slow": "slow", "slower": "slower", "veryslow": "veryslow · 最慢", "placebo": "placebo · 极限",
            ]
            return names[option] ?? option
        case .libsvtav1:
            let names = ["0": "0 · 最慢最好", "2": "2", "4": "4", "6": "6 · 均衡（推荐）", "8": "8", "10": "10", "12": "12 · 最快"]
            return names[option] ?? option
        default:
            return option
        }
    }

    private func profileLabel(_ option: String, codec: VideoCodec) -> String {
        if codec == .proresVideoToolbox || codec == .proresKS {
            let names: [String: String] = [
                "proxy": "Proxy · 代理（最小）", "lt": "LT", "standard": "422 · 标准",
                "hq": "422 HQ · 高质量（推荐）", "4444": "4444", "4444xq": "4444 XQ",
            ]
            return names[option] ?? option
        }
        return option
    }
}

// MARK: - Frame

private struct FrameSectionView: View {
    @Bindable var model: AppModel

    var body: some View {
        Card("分辨率与帧率", systemImage: "rectangle.arrowtriangle.2.outward", subtitle: "保持比例时会自动取偶数尺寸，避免编码器报错") {
            VStack(alignment: .leading, spacing: 14) {
                Toggle("启用缩放", isOn: $model.preset.frame.scaleEnabled)
                    .font(.system(size: 12.5, weight: .semibold))

                if model.preset.frame.scaleEnabled {
                    HStack(spacing: 10) {
                        Text("宽 × 高")
                            .fieldLabel()
                        TextField("宽", value: $model.preset.frame.width, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 76)
                            .multilineTextAlignment(.trailing)
                        Text("×").foregroundStyle(.secondary)
                        TextField("高", value: $model.preset.frame.height, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 76)
                            .multilineTextAlignment(.trailing)
                        Menu("常用尺寸") {
                            Button("1920 × 1080 · 1080p") { setResolution(1920, 1080) }
                            Button("1280 × 720 · 720p") { setResolution(1280, 720) }
                            Button("2560 × 1440 · 1440p") { setResolution(2560, 1440) }
                            Button("3840 × 2160 · 4K") { setResolution(3840, 2160) }
                            Divider()
                            Button("1080 × 1920 · 竖屏 1080p") { setResolution(1080, 1920) }
                            Button("720 × 1280 · 竖屏 720p") { setResolution(720, 1280) }
                        }
                        .fixedSize()
                        Spacer()
                    }
                    HStack(spacing: 12) {
                        Text("缩放方式")
                            .fieldLabel()
                        Picker("缩放方式", selection: $model.preset.frame.scaleMode) {
                            ForEach(ScaleMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 320, alignment: .leading)
                        Spacer()
                    }
                }

                DividerLine()

                Toggle("启用帧率转换", isOn: $model.preset.frame.fpsEnabled)
                    .font(.system(size: 12.5, weight: .semibold))

                if model.preset.frame.fpsEnabled {
                    HStack(spacing: 10) {
                        Text("目标帧率")
                            .fieldLabel()
                        TextField("帧率", value: $model.preset.frame.fps, format: .number.precision(.fractionLength(0...3)))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 76)
                            .multilineTextAlignment(.trailing)
                        Text("fps").foregroundStyle(.secondary)
                        Menu("常用") {
                            Button("23.976") { model.preset.frame.fps = 23.976 }
                            Button("24") { model.preset.frame.fps = 24 }
                            Button("25") { model.preset.frame.fps = 25 }
                            Button("29.97") { model.preset.frame.fps = 29.97 }
                            Button("30") { model.preset.frame.fps = 30 }
                            Button("50") { model.preset.frame.fps = 50 }
                            Button("59.94") { model.preset.frame.fps = 59.94 }
                            Button("60") { model.preset.frame.fps = 60 }
                            Button("120") { model.preset.frame.fps = 120 }
                        }
                        .fixedSize()
                        Spacer()
                    }
                    Text("使用 fps 滤镜，位于缩放之后、旋转之前。")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
        }

        Card("旋转与翻转", systemImage: "rotate.right", subtitle: "相当于 transpose 1 / transpose 2 / hflip / vflip") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Text("旋转")
                        .fieldLabel()
                    Picker("旋转", selection: $model.preset.frame.rotation) {
                        ForEach(Rotation.allCases) { rotation in
                            Text(rotation.displayName).tag(rotation)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220)
                    Spacer()
                }
                HStack(spacing: 22) {
                    Toggle("水平翻转", isOn: $model.preset.frame.flipHorizontal)
                    Toggle("垂直翻转", isOn: $model.preset.frame.flipVertical)
                }
                .font(.system(size: 12.5))
            }
        }

        Card("画面裁剪", systemImage: "crop", subtitle: "输入源的物理像素坐标，从左上角开始；建议宽高为偶数") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("启用裁剪", isOn: $model.preset.frame.cropEnabled)
                    .font(.system(size: 12.5, weight: .semibold))
                if model.preset.frame.cropEnabled {
                    HStack(spacing: 10) {
                        fieldInt("宽", value: $model.preset.frame.cropWidth)
                        fieldInt("高", value: $model.preset.frame.cropHeight)
                        fieldInt("X", value: $model.preset.frame.cropX)
                        fieldInt("Y", value: $model.preset.frame.cropY)
                    }
                    Text("裁剪会在缩放之前执行；顺序：crop → scale → fps → 旋转/翻转。")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func setResolution(_ width: Int, _ height: Int) {
        model.preset.frame.scaleEnabled = true
        model.preset.frame.width = width
        model.preset.frame.height = height
    }

    private func fieldInt(_ label: String, value: Binding<Int>) -> some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .frame(width: 18, alignment: .trailing)
            TextField(label, value: value, format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 66)
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Audio

private struct AudioSectionView: View {
    @Bindable var model: AppModel

    private var codec: AudioCodec { model.preset.audio.codec }

    private var codecBinding: Binding<AudioCodec> {
        Binding(get: { model.preset.audio.codec }, set: { model.setAudioCodec($0) })
    }

    var body: some View {
        Card("音频编码", systemImage: "waveform", subtitle: "AudioToolbox AAC 在 Mac 上是低负载、高兼容的默认选择") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    Text("编码器")
                        .fieldLabel()
                        .padding(.top, 6)
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("音频编码器", selection: codecBinding) {
                            Section("有损 / 无损编码") {
                                ForEach(AudioCodec.allCases.filter { $0 != .copy && $0 != .disabled }) { item in
                                    Text(audioLabel(item)).tag(item)
                                }
                            }
                            Section("流控制") {
                                Text(AudioCodec.copy.displayName).tag(AudioCodec.copy)
                                Text(AudioCodec.disabled.displayName).tag(AudioCodec.disabled)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 400, alignment: .leading)

                        Text(codec.detail)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if codec.supportsBitrate {
                    DividerLine()
                    HStack(spacing: 12) {
                        Text("目标码率")
                            .fieldLabel()
                        Picker("音频码率", selection: bitrateBinding) {
                            ForEach(bitrateOptions, id: \.self) { option in
                                Text(option).tag(option)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 180)
                        Text("立体声常用 128k–256k；Opus 64k–160k 已经很实用。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }

                if codec == .copy {
                    Text("音频流原样复制；输出容器必须支持源音频编码，否则 FFmpeg 会报错。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                } else if codec == .disabled {
                    Text("不输出音频流。请确认视频编码器没有被禁用。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var bitrateOptions: [String] {
        var options = codec.bitrateOptions
        let current = model.preset.audio.bitrate
        if !current.isEmpty, !options.contains(current) {
            options.insert(current, at: 0)
        }
        return options
    }

    private var bitrateBinding: Binding<String> {
        Binding(get: { model.preset.audio.bitrate }, set: { model.preset.audio.bitrate = $0 })
    }

    private func audioLabel(_ item: AudioCodec) -> String {
        if model.ffmpegReady, !model.capabilities.supports(item) {
            return "\(item.displayName)（当前 FFmpeg 未包含）"
        }
        return item.displayName
    }
}

// MARK: - Filters & subtitles

private struct FilterSectionView: View {
    @Bindable var model: AppModel

    var body: some View {
        Card("降噪与锐化", systemImage: "camera.filters", subtitle: "CPU 滤镜，适用于大多数输入；作用顺序在裁剪、缩放、帧率和旋转之后") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Text("视频降噪")
                        .fieldLabel()
                    Picker("视频降噪", selection: $model.preset.filters.denoise) {
                        ForEach(DenoiseMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 280)
                    Spacer()
                }
                Text("使用 hqdn3d：轻度适合轻微噪点，中度适合老旧素材，强度可能损失细节。")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)

                DividerLine()

                Toggle("启用锐化（unsharp）", isOn: $model.preset.filters.sharpenEnabled)
                    .font(.system(size: 12.5, weight: .semibold))
                if model.preset.filters.sharpenEnabled {
                    HStack(spacing: 12) {
                        Text("锐化强度")
                            .fieldLabel()
                        Picker("锐化强度", selection: $model.preset.filters.sharpen) {
                            ForEach(SharpenStrength.allCases) { strength in
                                Text(strength.displayName).tag(strength)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 240)
                        Spacer()
                    }
                }
            }
        }

        Card("烧录字幕", systemImage: "captions.bubble", subtitle: "把外部字幕永久写入画面（需要 FFmpeg 编译了 libass）") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("启用字幕烧录", isOn: $model.preset.filters.burnSubtitles.enabled)
                    .font(.system(size: 12.5, weight: .semibold))
                if model.preset.filters.burnSubtitles.enabled {
                    HStack(spacing: 8) {
                        Text("字幕文件")
                            .fieldLabel()
                        TextField("SRT / ASS / SSA / VTT 文件路径", text: $model.preset.filters.burnSubtitles.filePath)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                        Button("选择…") {
                            if let url = FileDialogs.openFile(
                                title: "选择字幕文件",
                                message: "选择要烧录到画面中的字幕文件",
                                allowedExtensions: ["srt", "ass", "ssa", "vtt"]
                            ) {
                                model.preset.filters.burnSubtitles.filePath = url.path
                            }
                        }
                    }
                    Toggle("覆盖字幕样式（字体与字号）", isOn: $model.preset.filters.burnSubtitles.forceStyle)
                    if model.preset.filters.burnSubtitles.forceStyle {
                        HStack(spacing: 12) {
                            Text("字体")
                                .fieldLabel()
                            TextField("PingFang SC", text: $model.preset.filters.burnSubtitles.fontName)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 200)
                            Text("字号")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            TextField("24", value: $model.preset.filters.burnSubtitles.fontSize, format: .number)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 56)
                                .multilineTextAlignment(.trailing)
                            Stepper("", value: $model.preset.filters.burnSubtitles.fontSize, in: 8...200)
                                .labelsHidden()
                            Spacer()
                        }
                    }
                    Text("烧录字幕会触发视频重编码；使用“复制视频流”时不可用。字体名称需要系统已安装（例如 PingFang SC、Songti SC）。")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }

        Card("自定义视频滤镜", systemImage: "wand.and.rays", subtitle: "追加到 -vf 滤镜链末尾，多个滤镜用逗号分隔") {
            TextField("例如：eq=contrast=1.05:saturation=1.08", text: $model.preset.filters.extraVideoFilter)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
            Text("这里只填写 -vf 的值，不需要写 “-vf”。参数原样传给 FFmpeg，例如 zscale=t=linear:npl=100,tonemap=hable。")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Clip

private struct ClipSectionView: View {
    @Bindable var model: AppModel

    var body: some View {
        Card("剪辑区间", systemImage: "scissors", subtitle: "按时间裁剪输入；启用后 -ss 放在输入前，-t 作为输出时长") {
            VStack(alignment: .leading, spacing: 14) {
                Toggle("启用剪辑", isOn: $model.preset.clip.enabled)
                    .font(.system(size: 12.5, weight: .semibold))

                if model.preset.clip.enabled {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("起点")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            TextField("00:00:00.000", text: $model.preset.clip.start)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(width: 150)
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            Text("终点（留空表示到结尾）")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            TextField("例如 00:01:30.000", text: $model.preset.clip.end)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(width: 170)
                        }
                        Spacer()
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "clock")
                            .foregroundStyle(.secondary)
                        Text(summaryText)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.03)))
                } else {
                    Text("未启用剪辑时输出完整时长。开启后可填写 HH:MM:SS.mmm、MM:SS 或秒数。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var summaryText: String {
        guard let start = Timecode.parse(model.preset.clip.start) else {
            return "起点格式无效，请使用 HH:MM:SS.mmm 或秒数。"
        }
        let endText = model.preset.clip.end.trimmingCharacters(in: .whitespacesAndNewlines)
        if endText.isEmpty {
            return "从 \(Timecode.format(start)) 开始，直到片尾。"
        }
        guard let end = Timecode.parse(endText), end > start else {
            return "终点无效或早于起点。"
        }
        return "从 \(Timecode.format(start)) 到 \(Timecode.format(end))，时长 \(Timecode.format(end - start))。"
    }
}

// MARK: - Advanced

private struct AdvancedSectionView: View {
    @Bindable var model: AppModel

    var body: some View {
        Card("额外 FFmpeg 参数", systemImage: "terminal", subtitle: "追加在输出文件路径之前，适合 Mac 版界面没有覆盖到的高级选项") {
            VStack(alignment: .leading, spacing: 10) {
                TextField("例如：-map 0:s? -c:s mov_text 或 -maxrate 12M -bufsize 24M", text: $model.preset.filters.extraArguments, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(3...6)
                Text("参数按 POSIX 引号规则拆分（支持单引号、双引号和反斜杠），不会经过 shell，也不会执行命令替换或变量展开。如果与界面生成的参数重复，FFmpeg 通常采用最后出现的值。")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        Card("当前 FFmpeg", systemImage: "cpu", subtitle: "命令会使用当前检测到的二进制，队列任务会保存执行时的路径与参数快照") {
            VStack(alignment: .leading, spacing: 8) {
                InfoRow(label: "状态", value: model.ffmpegStatusText)
                InfoRow(label: "路径", value: model.installation?.ffmpegURL.path ?? "未找到", monospaced: true)
                InfoRow(label: "能力", value: model.capabilities.summaryText)
                if let probed = model.lastFFmpegProbeDate {
                    InfoRow(label: "检测时间", value: probed.formatted(date: .abbreviated, time: .standard))
                }
                if let notice = model.ffmpegNotice {
                    Text(notice)
                        .font(.system(size: 11.5))
                        .foregroundStyle(AppTheme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }

        Card("任务与恢复", systemImage: "arrow.clockwise.circle", subtitle: "macOS 版把任务进度、日志与进程信息写入应用支持目录") {
            VStack(alignment: .leading, spacing: 7) {
                textLine("任务加入队列时生成完整参数数组，不再依赖预设后续变化。")
                textLine("运行时 stdout 进度与 stderr 日志直接落盘，应用退出后仍可继续写入。")
                textLine("重新打开应用时自动识别仍在运行的 FFmpeg（PID、启动时间与可执行路径匹配），继续显示进度；已结束的进程会正确归档。")
                textLine("暂停 / 继续使用 SIGSTOP / SIGCONT，停止按 SIGINT → SIGTERM → SIGKILL 逐级升级。")
            }
        }
    }

    private func textLine(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(AppTheme.brand)
                .frame(width: 5, height: 5)
                .padding(.top, 5)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private extension Text {
    func fieldLabel() -> some View {
        self
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .frame(width: 92, alignment: .leading)
    }
}
