import SwiftUI
import FFmpegFreeUICore

enum IntegrationToolTab: String, CaseIterable, Identifiable {
    case merge
    case mux
    case extract
    case bitrate
    case quality
    case whisper

    var id: String { rawValue }

    var title: String {
        switch self {
        case .merge: "合并"
        case .mux: "混流"
        case .extract: "抽流"
        case .bitrate: "比特率可视化"
        case .quality: "质量评测"
        case .whisper: "Whisper 字幕"
        }
    }

    var subtitle: String {
        switch self {
        case .merge: "顺序拼接多个同规格文件"
        case .mux: "把视频、音频与字幕封装到一起"
        case .extract: "无损提取视频、音频或字幕流"
        case .bitrate: "用 ffprobe 数据包分析码率随时间的变化"
        case .quality: "PSNR / SSIM / VMAF 逐帧对比参考视频"
        case .whisper: "通过 FFmpeg whisper 滤镜或 whisper.cpp 生成字幕"
        }
    }

    var icon: String {
        switch self {
        case .merge: "arrow.triangle.merge"
        case .mux: "square.stack.3d.up"
        case .extract: "arrow.up.right.square"
        case .bitrate: "chart.xyaxis.line"
        case .quality: "checkmark.seal"
        case .whisper: "captions.bubble"
        }
    }
}

struct ToolsView: View {
    @Bindable var model: AppModel

    private var tab: IntegrationToolTab { model.selectedToolTab }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(
                title: "集成工具",
                subtitle: "不重新编码的快速工具；生成的任务会进入同一个编码队列并支持暂停、日志与恢复",
                systemImage: "wrench.and.screwdriver"
            )
            .padding(.horizontal, AppTheme.pagePadding)
            .padding(.top, 20)
            .padding(.bottom, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(IntegrationToolTab.allCases) { item in
                        Button {
                            model.selectedToolTab = item
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 12, weight: .medium))
                                Text(item.title)
                                    .font(.system(size: 12.5, weight: tab == item ? .semibold : .medium))
                            }
                            .foregroundStyle(tab == item ? AppTheme.brand : .primary.opacity(0.80))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(tab == item ? AppTheme.brand.opacity(0.14) : Color.primary.opacity(0.045))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(tab == item ? AppTheme.brand.opacity(0.30) : Color.primary.opacity(0.06), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.title)
                        .help(item.subtitle)
                    }
                }
                .padding(.horizontal, AppTheme.pagePadding)
                .padding(.vertical, 2)
            }
            .padding(.bottom, 10)

            if !model.ffmpegReady {
                HStack(spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(AppTheme.warning)
                    Text("需要先在设置中找到可用的 FFmpeg 才能把工具任务加入队列。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(12)
                .background(AppTheme.warning.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, AppTheme.pagePadding)
                .padding(.bottom, 10)
            }

            ScrollView {
                Group {
                    switch tab {
                    case .merge:
                        MergeToolView(model: model)
                    case .mux:
                        MuxToolView(model: model)
                    case .extract:
                        ExtractToolView(model: model)
                    case .bitrate:
                        BitrateToolView(model: model)
                    case .quality:
                        QualityToolView(model: model)
                    case .whisper:
                        WhisperToolView(model: model)
                    }
                }
                .padding(.horizontal, AppTheme.pagePadding)
                .padding(.bottom, AppTheme.pagePadding)
            }
        }
    }
}

// MARK: - Merge

private struct MergeToolView: View {
    @Bindable var model: AppModel
    @State private var files: [URL] = []
    @State private var outputPath: String = ""
    @State private var format: OutputFormat = .mp4

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card("输入文件（按顺序拼接）", systemImage: "list.number", subtitle: "使用 concat demuxer 流复制，不重新编码；要求各文件编码、分辨率、帧率与时间基一致") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Button {
                            let urls = FileDialogs.openFiles(title: "添加要合并的文件")
                            for url in urls where !files.contains(url.standardizedFileURL) {
                                files.append(url.standardizedFileURL)
                            }
                            refreshDefaultOutput()
                        } label: {
                            Label("添加文件", systemImage: "plus")
                        }
                        Button {
                            if let dir = FileDialogs.openDirectory(title: "添加文件夹", message: "把文件夹内的媒体文件按名称顺序加入") {
                                let urls = expand(dir)
                                for url in urls where !files.contains(url) {
                                    files.append(url)
                                }
                                refreshDefaultOutput()
                            }
                        } label: {
                            Label("添加文件夹", systemImage: "folder.badge.plus")
                        }
                        Spacer()
                        Text("\(files.count) 个文件")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        if !files.isEmpty {
                            Button(role: .destructive) {
                                files.removeAll()
                                outputPath = ""
                            } label: {
                                Label("清空", systemImage: "trash")
                            }
                        }
                    }

                    if files.isEmpty {
                        emptyDropHint("还没有待合并文件。添加两个或更多同规格文件，顺序就是最终拼接顺序。")
                    } else {
                        VStack(spacing: 7) {
                            ForEach(Array(files.enumerated()), id: \.element) { index, url in
                                HStack(spacing: 10) {
                                    Text("\(index + 1)")
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(AppTheme.brand)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(url.lastPathComponent)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Text(url.deletingLastPathComponent().path)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer(minLength: 4)
                                    Button {
                                        move(index, by: -1)
                                    } label: {
                                        Image(systemName: "arrow.up")
                                    }
                                    .buttonStyle(.borderless)
                                    .disabled(index == 0)
                                    .help("上移")
                                    Button {
                                        move(index, by: 1)
                                    } label: {
                                        Image(systemName: "arrow.down")
                                    }
                                    .buttonStyle(.borderless)
                                    .disabled(index == files.count - 1)
                                    .help("下移")
                                    Button(role: .destructive) {
                                        files.remove(at: index)
                                        refreshDefaultOutput()
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.borderless)
                                    .help("移除")
                                }
                                .cardSurface()
                            }
                        }
                    }
                }
            }

            Card("输出", systemImage: "arrow.down.doc", subtitle: "合并结果将作为一个队列任务执行") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Text("容器格式")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 74, alignment: .leading)
                        Picker("容器格式", selection: $format) {
                            Text("MP4 · .mp4").tag(OutputFormat.mp4)
                            Text("QuickTime MOV · .mov").tag(OutputFormat.mov)
                            Text("Matroska · .mkv").tag(OutputFormat.matroska)
                        }
                        .labelsHidden()
                        .frame(maxWidth: 220)
                        .onChange(of: format) { _, _ in
                            refreshDefaultOutput(force: true)
                        }
                    }
                    HStack(spacing: 8) {
                        Text("输出文件")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 74, alignment: .leading)
                        TextField("选择输出文件位置", text: $outputPath)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                        Button("选择…") {
                            let name = files.first.map { $0.deletingPathExtension().lastPathComponent + "_merged.\(format.fileExtension)" } ?? "merged.\(format.fileExtension)"
                            if let url = FileDialogs.saveFile(title: "保存合并文件", defaultName: name) {
                                outputPath = normalizedOutput(url, format: format).path
                            }
                        }
                    }
                    HStack {
                        Spacer()
                        Button {
                            enqueue()
                        } label: {
                            Label("加入队列", systemImage: "plus.rectangle.on.rectangle")
                        }
                        .buttonStyle(ToneButtonStyle())
                        .disabled(files.count < 2 || !model.ffmpegReady)
                    }
                    Text("如果文件参数不一致导致流复制失败，请先用参数面板统一转码为相同规格，再进行合并。")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func emptyDropHint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.03)))
    }

    private func expand(_ directory: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var result: [URL] = []
        for case let url as URL in enumerator {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            let ext = url.pathExtension.lowercased()
            if ["mp4", "mov", "mkv", "webm", "ts", "m4v", "avi", "flv"].contains(ext) {
                result.append(url.standardizedFileURL)
            }
        }
        return result.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private func move(_ index: Int, by offset: Int) {
        let target = index + offset
        guard files.indices.contains(index), files.indices.contains(target) else { return }
        files.swapAt(index, target)
    }

    private func refreshDefaultOutput(force: Bool = false) {
        guard let first = files.first else {
            outputPath = ""
            return
        }
        if !force, !outputPath.isEmpty { return }
        let stem = first.deletingPathExtension().lastPathComponent
        if force, !outputPath.isEmpty {
            let currentStem = URL(fileURLWithPath: outputPath).deletingPathExtension().lastPathComponent
            let dir = URL(fileURLWithPath: outputPath).deletingLastPathComponent()
            outputPath = dir.appendingPathComponent("\(currentStem).\(format.fileExtension)").path
        } else {
            outputPath = first.deletingLastPathComponent().appendingPathComponent("\(stem)_merged.\(format.fileExtension)").path
        }
    }

    private func normalizedOutput(_ url: URL, format: OutputFormat) -> URL {
        if url.pathExtension.lowercased() == format.fileExtension { return url }
        return url.deletingPathExtension().appendingPathExtension(format.fileExtension)
    }

    private func enqueue() {
        guard let binary = model.installation?.ffmpegURL, model.ffmpegReady else {
            model.alert = AppAlert(title: "FFmpeg 不可用", message: "请先在设置中配置 FFmpeg。")
            return
        }
        guard !outputPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            model.alert = AppAlert(title: "请选择输出文件", message: "合并工具需要输出文件位置。")
            return
        }
        do {
            let rawOutput = URL(fileURLWithPath: outputPath)
            let output = normalizedOutput(rawOutput, format: format)
            outputPath = output.path
            let listURL = model.paths.toolsDirectory.appendingPathComponent("concat-\(UUID().uuidString).txt")
            let step = try IntegrationBuilder.merge(inputs: files, outputURL: output, listURL: listURL, format: format)
            _ = model.queue.enqueueCustom(
                name: "合并 · \(files.first?.lastPathComponent ?? "多个文件") 等 \(files.count) 个",
                kind: .merge,
                inputPath: files[0].path,
                outputPath: output.path,
                presetName: "无损合并",
                steps: [step],
                binaryPath: binary
            )
            model.statusMessage = "合并任务已加入队列"
            model.sidebarSelection = .queue
        } catch {
            model.alert = AppAlert(title: "无法创建合并任务", message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }
}

// MARK: - Mux

private struct MuxToolView: View {
    @Bindable var model: AppModel
    @State private var baseFile: URL?
    @State private var extraFiles: [URL] = []
    @State private var outputPath: String = ""
    @State private var format: OutputFormat = .matroska

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card("主视频文件", systemImage: "film", subtitle: "只从主文件取视频流；主文件与附加文件中的音频、字幕都会被映射") {
                HStack(spacing: 10) {
                    if let base = baseFile {
                        Image(systemName: "film.fill")
                            .foregroundStyle(AppTheme.brand)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(base.lastPathComponent)
                                .font(.system(size: 12.5, weight: .semibold))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(base.deletingLastPathComponent().path)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button("更换…") { chooseBase() }
                        Button(role: .destructive) {
                            baseFile = nil
                            outputPath = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                    } else {
                        Text("还没有选择主视频文件")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("选择主视频…") { chooseBase() }
                    }
                }
                .cardSurface()
            }

            Card("附加音频 / 字幕文件", systemImage: "waveform.badge.plus", subtitle: "每个附加文件作为独立输入，保留其中的音频与字幕流") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Button {
                            for url in FileDialogs.openFiles(title: "添加音频或字幕文件") {
                                let standard = url.standardizedFileURL
                                if standard != baseFile, !extraFiles.contains(standard) {
                                    extraFiles.append(standard)
                                }
                            }
                        } label: {
                            Label("添加音频 / 字幕", systemImage: "plus")
                        }
                        Spacer()
                        Text("\(extraFiles.count) 个附加文件")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    if extraFiles.isEmpty {
                        Text("没有附加文件时，混流等同于把主文件重新封装到所选容器，并保留主文件的音频与字幕。")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.03)))
                    } else {
                        VStack(spacing: 7) {
                            ForEach(extraFiles, id: \.self) { url in
                                HStack(spacing: 10) {
                                    Image(systemName: iconNameFor(url))
                                        .foregroundStyle(iconColorFor(url))
                                        .frame(width: 18)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(url.lastPathComponent)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Text(url.deletingLastPathComponent().path)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                    Button(role: .destructive) {
                                        extraFiles.removeAll { $0 == url }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .cardSurface()
                            }
                        }
                    }
                }
            }

            Card("输出", systemImage: "arrow.down.doc", subtitle: "字幕与复杂音频建议使用 MKV；MP4 / MOV 需要编码兼容") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Text("容器格式")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 74, alignment: .leading)
                        Picker("容器格式", selection: $format) {
                            Text("Matroska · .mkv").tag(OutputFormat.matroska)
                            Text("MP4 · .mp4").tag(OutputFormat.mp4)
                            Text("QuickTime MOV · .mov").tag(OutputFormat.mov)
                        }
                        .labelsHidden()
                        .frame(maxWidth: 220)
                        .onChange(of: format) { _, _ in refreshDefaultOutput(force: true) }
                    }
                    HStack(spacing: 8) {
                        Text("输出文件")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 74, alignment: .leading)
                        TextField("选择输出文件位置", text: $outputPath)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                        Button("选择…") {
                            let stem = baseFile?.deletingPathExtension().lastPathComponent ?? "output"
                            if let url = FileDialogs.saveFile(title: "保存混流文件", defaultName: "\(stem)_mux.\(format.fileExtension)") {
                                outputPath = normalizedOutput(url, format: format).path
                            }
                        }
                    }
                    HStack {
                        Spacer()
                        Button {
                            enqueue()
                        } label: {
                            Label("加入队列", systemImage: "plus.rectangle.on.rectangle")
                        }
                        .buttonStyle(ToneButtonStyle())
                        .disabled(baseFile == nil || !model.ffmpegReady)
                    }
                    Text("混流只复制已有码流。如果字幕是 PGS 等图形字幕，MP4 通常无法容纳，请选择 MKV。")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func chooseBase() {
        if let url = FileDialogs.openFile(title: "选择主视频文件", message: "选择包含目标视频流的文件") {
            baseFile = url.standardizedFileURL
            refreshDefaultOutput(force: true)
        }
    }

    private func iconNameFor(_ url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        if ["srt", "ass", "ssa", "vtt", "sup", "sub"].contains(ext) { return "captions.bubble" }
        return "waveform"
    }

    private func iconColorFor(_ url: URL) -> Color {
        let ext = url.pathExtension.lowercased()
        if ["srt", "ass", "ssa", "vtt", "sup", "sub"].contains(ext) { return .orange }
        return .purple
    }

    private func refreshDefaultOutput(force: Bool) {
        guard let baseFile else {
            outputPath = ""
            return
        }
        if !force, !outputPath.isEmpty { return }
        let dir = outputPath.isEmpty ? baseFile.deletingLastPathComponent() : URL(fileURLWithPath: outputPath).deletingLastPathComponent()
        let currentStem = outputPath.isEmpty ? baseFile.deletingPathExtension().lastPathComponent + "_mux" : URL(fileURLWithPath: outputPath).deletingPathExtension().lastPathComponent
        outputPath = dir.appendingPathComponent("\(currentStem).\(format.fileExtension)").path
    }

    private func normalizedOutput(_ url: URL, format: OutputFormat) -> URL {
        if url.pathExtension.lowercased() == format.fileExtension { return url }
        return url.deletingPathExtension().appendingPathExtension(format.fileExtension)
    }

    private func enqueue() {
        guard let binary = model.installation?.ffmpegURL, model.ffmpegReady else {
            model.alert = AppAlert(title: "FFmpeg 不可用", message: "请先在设置中配置 FFmpeg。")
            return
        }
        guard let baseFile else { return }
        guard !outputPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            model.alert = AppAlert(title: "请选择输出文件", message: "混流工具需要输出文件位置。")
            return
        }
        do {
            let output = normalizedOutput(URL(fileURLWithPath: outputPath), format: format)
            outputPath = output.path
            let step = try IntegrationBuilder.mux(base: baseFile, extras: extraFiles, outputURL: output, format: format)
            _ = model.queue.enqueueCustom(
                name: "混流 · \(baseFile.lastPathComponent)" + (extraFiles.isEmpty ? "" : " + \(extraFiles.count) 个文件"),
                kind: .mux,
                inputPath: baseFile.path,
                outputPath: output.path,
                presetName: "混流封装",
                steps: [step],
                binaryPath: binary
            )
            model.statusMessage = "混流任务已加入队列"
            model.sidebarSelection = .queue
        } catch {
            model.alert = AppAlert(title: "无法创建混流任务", message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }
}

// MARK: - Extract

private struct ExtractToolView: View {
    @Bindable var model: AppModel
    @State private var file: URL?
    @State private var info: MediaInfo?
    @State private var isLoading = false
    @State private var selectedStreams: Set<Int> = []
    @State private var outputDirectory: String = ""
    @State private var probeError: String?

    private var selectableStreams: [MediaStream] {
        (info?.streams ?? []).filter { $0.isVideo || $0.isAudio || $0.isSubtitle }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card("输入文件与媒体流", systemImage: "list.bullet.indent", subtitle: "选择要提取的流；每条流会生成一个独立任务，统一放进编码队列") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        if let selectedFile = file {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(selectedFile.lastPathComponent)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text(selectedFile.path)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            if let loadedInfo = info {
                                Badge(text: loadedInfo.primarySummary, color: .secondary)
                            }
                            Button("更换…") { chooseFile() }
                        } else {
                            Text("还没有选择要抽流的文件")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("选择文件…") { chooseFile() }
                        }
                    }
                    .cardSurface()

                    if isLoading {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("正在用 ffprobe 读取媒体流…")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    } else if let failure = probeError {
                        Text(failure)
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if info != nil {
                        HStack(spacing: 8) {
                            Text("选择流")
                                .font(.system(size: 12, weight: .semibold))
                            Button("全选") { selectedStreams = Set(selectableStreams.map(\.index)) }
                                .controlSize(.small)
                            Button("仅音频") { selectedStreams = Set(selectableStreams.filter(\.isAudio).map(\.index)) }
                                .controlSize(.small)
                            Button("仅字幕") { selectedStreams = Set(selectableStreams.filter(\.isSubtitle).map(\.index)) }
                                .controlSize(.small)
                            Button("清空") { selectedStreams.removeAll() }
                                .controlSize(.small)
                            Spacer()
                            Text("已选 \(selectedStreams.count) / \(selectableStreams.count)")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }

                        VStack(spacing: 7) {
                            ForEach(selectableStreams) { stream in
                                Toggle(isOn: Binding(
                                    get: { selectedStreams.contains(stream.index) },
                                    set: { isOn in
                                        if isOn { selectedStreams.insert(stream.index) } else { selectedStreams.remove(stream.index) }
                                    }
                                )) {
                                    HStack(spacing: 9) {
                                        Text("#\(stream.index)")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(.tertiary)
                                            .frame(width: 28, alignment: .leading)
                                        Badge(text: stream.kindDisplayName, color: stream.isVideo ? AppTheme.brand : (stream.isAudio ? .purple : .orange))
                                        Text(stream.detailText)
                                            .font(.system(size: 12))
                                            .lineLimit(2)
                                            .fixedSize(horizontal: false, vertical: true)
                                        Spacer(minLength: 0)
                                        Text(extractionExtension(for: stream))
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .toggleStyle(.checkbox)
                                .cardSurface()
                            }
                        }

                        DividerLine()

                        HStack(spacing: 8) {
                            Text("输出目录")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(width: 66, alignment: .leading)
                            TextField("选择抽流输出目录", text: $outputDirectory)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                            Button("选择…") {
                                if let dir = FileDialogs.openDirectory(title: "选择抽流输出目录") {
                                    outputDirectory = dir.path
                                }
                            }
                        }

                        HStack {
                            Text("文件命名：<原文件名>.<v1/a1/s1>.<扩展名>；视频 → MKV，AAC/ALAC 音频 → M4A，MP3 → MP3，其余音频 → MKA，字幕 → MKS。")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button {
                                enqueue()
                            } label: {
                                Label("抽取所选流（\(selectedStreams.count)）", systemImage: "plus.rectangle.on.rectangle")
                            }
                            .buttonStyle(ToneButtonStyle())
                            .disabled(selectedStreams.isEmpty || !model.ffmpegReady || outputDirectory.isEmpty)
                        }
                    }
                }
            }
        }
    }

    private func chooseFile() {
        guard let url = FileDialogs.openFile(title: "选择要抽流的文件", message: "选择视频或音频文件") else { return }
        let standard = url.standardizedFileURL
        file = standard
        info = nil
        probeError = nil
        selectedStreams = []
        outputDirectory = standard.deletingLastPathComponent().path
        guard let ffprobe = model.ffprobeURL else {
            probeError = "ffprobe 不可用，请检查 FFmpeg 安装。"
            return
        }
        isLoading = true
        Task { @MainActor in
            do {
                let probed = try await FFprobeService.probe(ffprobeURL: ffprobe, inputURL: standard)
                guard file == standard else { return }
                info = probed
                // Default to audio and subtitle streams; video extraction is one click away.
                selectedStreams = Set(probed.streams.filter { $0.isAudio || $0.isSubtitle }.map(\.index))
                if selectedStreams.isEmpty {
                    selectedStreams = Set(probed.streams.filter(\.isVideo).map(\.index))
                }
                isLoading = false
            } catch {
                guard file == standard else { return }
                probeError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                isLoading = false
            }
        }
    }

    private func extractionExtension(for stream: MediaStream) -> String {
        switch stream.codecType {
        case "video": return ".mkv"
        case "subtitle": return ".mks"
        case "audio":
            switch stream.codecName.lowercased() {
            case "aac", "alac": return ".m4a"
            case "mp3": return ".mp3"
            default: return ".mka"
            }
        default: return ""
        }
    }

    private func enqueue() {
        guard let binary = model.installation?.ffmpegURL, model.ffmpegReady else {
            model.alert = AppAlert(title: "FFmpeg 不可用", message: "请先在设置中配置 FFmpeg。")
            return
        }
        guard let file, let info else { return }
        let directory = URL(fileURLWithPath: (outputDirectory as NSString).expandingTildeInPath, isDirectory: true)
        do {
            let plans = try IntegrationBuilder.extractPlans(
                inputURL: file,
                info: info,
                selectedStreamIDs: selectedStreams,
                outputDirectory: directory
            )
            guard !plans.isEmpty else {
                model.alert = AppAlert(title: "没有可抽取的流", message: "请至少选择一条视频、音频或字幕流。")
                return
            }
            for plan in plans {
                _ = model.queue.enqueueCustom(
                    name: "抽流 · \(file.lastPathComponent) · \(plan.displayName)",
                    kind: .extract,
                    inputPath: file.path,
                    outputPath: plan.outputURL.path,
                    presetName: "抽流",
                    steps: [plan.step],
                    binaryPath: binary
                )
            }
            model.statusMessage = "已加入 \(plans.count) 个抽流任务"
            model.sidebarSelection = .queue
        } catch {
            model.alert = AppAlert(title: "无法创建抽流任务", message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }
}
