import SwiftUI
import FFmpegFreeUICore

private struct BitrateToolFile: Identifiable {
    let id = UUID()
    let url: URL
    var info: MediaInfo?
    var streams: [BitrateStream] = []
    var selectedStreams: Set<Int> = []
    var isLoading = false
    var error: String?
}

struct BitrateToolView: View {
    @Bindable var model: AppModel
    @State private var files: [BitrateToolFile] = []
    @State private var bucketSeconds: Double = 0.5
    @State private var series: [BitrateSeries] = []
    @State private var running = false
    @State private var errorMessages: [String] = []
    @State private var progressText = ""

    private let palette: [Color] = [
        Color(red: 0.24, green: 0.78, blue: 0.68), .orange, .blue, .purple, .pink, .yellow, .red, .mint, .indigo,
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            inputCard
            chartCard
            if !series.isEmpty {
                statsCard
            }
        }
    }

    // MARK: - Input

    private var inputCard: some View {
        Card("文件与媒体流", systemImage: "chart.xyaxis.line", subtitle: "使用 ffprobe 读取每个数据包的真实大小，再按固定时间区间聚合为码率曲线；可同时叠加多个文件或流") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Button {
                        addFiles(FileDialogs.openFiles(title: "添加要分析码率的文件"))
                    } label: {
                        Label("添加文件", systemImage: "plus")
                    }
                    .disabled(running)
                    if !files.isEmpty {
                        Button(role: .destructive) {
                            files.removeAll()
                            series.removeAll()
                            errorMessages.removeAll()
                        } label: {
                            Label("清空文件", systemImage: "trash")
                        }
                        .disabled(running)
                    }
                    Spacer()
                    if running {
                        ProgressView().controlSize(.small)
                        Text(progressText.isEmpty ? "正在分析…" : progressText)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }

                if files.isEmpty {
                    Text("添加 MP4、MKV、MOV 等文件后，勾选视频或音频流，点击“开始分析”。曲线越高表示该时间段码率越高；可用于观察 VBR 波动、场景切换与峰值。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.03)))
                } else {
                    VStack(spacing: 8) {
                        ForEach(Array(files.enumerated()), id: \.element.id) { index, file in
                            fileRow(index: index, file: file)
                        }
                    }
                }

                if !errorMessages.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(errorMessages.enumerated()), id: \.offset) { _, message in
                            Text(message)
                                .font(.system(size: 11.5))
                                .foregroundStyle(AppTheme.danger)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                HStack(spacing: 10) {
                    Spacer()
                    Button {
                        startAnalysis()
                    } label: {
                        Label(running ? "正在分析…" : "开始分析", systemImage: "play.fill")
                    }
                    .buttonStyle(ToneButtonStyle())
                    .disabled(running || model.ffprobeURL == nil || !hasSelectedStreams)
                    if !series.isEmpty {
                        Button {
                            series.removeAll()
                            errorMessages.removeAll()
                        } label: {
                            Label("清除结果", systemImage: "xmark.circle")
                        }
                        .disabled(running)
                    }
                }
            }
        }
    }

    private func fileRow(index: Int, file: BitrateToolFile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 9) {
                Image(systemName: "film")
                    .foregroundStyle(AppTheme.brand)
                VStack(alignment: .leading, spacing: 2) {
                    Text(file.url.lastPathComponent)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(file.url.deletingLastPathComponent().path)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                if file.isLoading {
                    ProgressView().controlSize(.small)
                } else if let info = file.info {
                    Badge(text: info.primarySummary, color: .secondary)
                }
                Button(role: .destructive) {
                    files.removeAll { $0.id == file.id }
                    series.removeAll { $0.id.hasPrefix(file.id.uuidString) }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .disabled(running)
                .help("移除文件")
            }

            if let error = file.error {
                Text(error)
                    .font(.system(size: 11.5))
                    .foregroundStyle(AppTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !file.isLoading && !file.streams.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(file.streams) { stream in
                        Toggle(isOn: Binding(
                            get: { file.selectedStreams.contains(stream.index) },
                            set: { isOn in
                                guard let idx = files.firstIndex(where: { $0.id == file.id }) else { return }
                                if isOn { files[idx].selectedStreams.insert(stream.index) }
                                else { files[idx].selectedStreams.remove(stream.index) }
                            }
                        )) {
                            HStack(spacing: 7) {
                                Image(systemName: stream.codecType == "video" ? "film" : "waveform")
                                    .font(.system(size: 11))
                                    .foregroundStyle(stream.codecType == "video" ? AppTheme.brand : Color.purple)
                                Text(stream.displayName)
                                    .font(.system(size: 12))
                                if let frames = stream.frameCount, stream.codecType == "video" {
                                    Text("\(frames) 帧")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .toggleStyle(.checkbox)
                        .disabled(running)
                    }
                }
                .padding(.leading, 27)
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
    }

    // MARK: - Chart

    private var chartCard: some View {
        Card("码率曲线", systemImage: "waveform.path.ecg", subtitle: "Y 轴为区间平均码率；X 轴为媒体时间", trailing: AnyView(bucketPicker)) {
            VStack(alignment: .leading, spacing: 12) {
                if series.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "chart.xyaxis.line")
                            .font(.system(size: 26))
                            .foregroundStyle(.tertiary)
                        Text(running ? "正在读取数据包…" : "分析完成后，这里会显示码率随时间变化的曲线。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 260)
                } else {
                    BitrateChartView(series: series, height: 300)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 7) {
                        ForEach(series) { item in
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(item.color)
                                    .frame(width: 9, height: 9)
                                Text(item.name)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text("采样 \(formatBucket(item.analysis.bucketSeconds))")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private var bucketPicker: some View {
        Picker("采样间隔", selection: $bucketSeconds) {
            ForEach(BitrateAnalyzer.bucketOptions, id: \.self) { option in
                Text(formatBucket(option)).tag(option)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .frame(width: 120)
        .disabled(running)
        .onChange(of: bucketSeconds) { _, _ in
            series.removeAll()
            errorMessages.removeAll()
        }
        .help("每个数据点覆盖的时间区间；改变后需要重新分析")
    }

    private var statsCard: some View {
        Card("统计结果", systemImage: "tablecells", subtitle: "平均值按所有时间区间（含静默区间）计算；总数据量来自实际数据包大小") {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("流").frame(maxWidth: .infinity, alignment: .leading)
                    Text("平均").frame(width: 92, alignment: .trailing)
                    Text("最低").frame(width: 92, alignment: .trailing)
                    Text("最高").frame(width: 92, alignment: .trailing)
                    Text("时长").frame(width: 60, alignment: .trailing)
                    Text("数据包").frame(width: 66, alignment: .trailing)
                    Text("总大小").frame(width: 76, alignment: .trailing)
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.vertical, 7)

                DividerLine()

                ForEach(series) { item in
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Circle().fill(item.color).frame(width: 7, height: 7)
                            Text(item.name)
                                .font(.system(size: 11.5))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(ChartFormat.bitrate(kbps: item.analysis.averageKbps))
                            .frame(width: 92, alignment: .trailing)
                        Text(ChartFormat.bitrate(kbps: item.analysis.minimumKbps))
                            .frame(width: 92, alignment: .trailing)
                        Text(ChartFormat.bitrate(kbps: item.analysis.maximumKbps))
                            .frame(width: 92, alignment: .trailing)
                        Text(Timecode.compact(item.analysis.durationSeconds))
                            .frame(width: 60, alignment: .trailing)
                        Text("\(item.analysis.packetCount)")
                            .frame(width: 66, alignment: .trailing)
                        Text(ChartFormat.bytes(item.analysis.totalBytes))
                            .frame(width: 76, alignment: .trailing)
                    }
                    .font(.system(size: 11.5, design: .monospaced))
                    .monospacedDigit()
                    .padding(.vertical, 7)
                    if item.id != series.last?.id {
                        DividerLine()
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private var hasSelectedStreams: Bool {
        files.contains { !$0.selectedStreams.isEmpty }
    }

    private func formatBucket(_ value: Double) -> String {
        if value < 1 {
            return value == 0.25 ? "0.25 秒" : String(format: "%.1f 秒", value)
        }
        if value == 1 { return "每秒" }
        return String(format: "%.0f 秒", value)
    }

    private func addFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let existing = Set(files.map(\.url.path))
        var newFiles: [BitrateToolFile] = []
        for url in urls {
            let standard = url.standardizedFileURL
            guard !existing.contains(standard.path), !newFiles.contains(where: { $0.url.path == standard.path }) else { continue }
            var file = BitrateToolFile(url: standard, isLoading: true)
            file.isLoading = true
            newFiles.append(file)
        }
        guard !newFiles.isEmpty else { return }
        let addedIDs = newFiles.map(\.id)
        files.append(contentsOf: newFiles)
        for (url, id) in zip(newFiles.map(\.url), addedIDs) {
            probe(url: url, id: id)
        }
    }

    private func probe(url: URL, id: UUID) {
        guard let ffprobe = model.ffprobeURL else {
            updateFile(id: id) { file in
                file.isLoading = false
                file.error = "ffprobe 不可用，请检查 FFmpeg。"
            }
            return
        }
        Task { @MainActor in
            do {
                let info = try await FFprobeService.probe(ffprobeURL: ffprobe, inputURL: url)
                let streams = BitrateAnalyzer.streams(from: info)
                updateFile(id: id) { file in
                    file.info = info
                    file.streams = streams
                    file.selectedStreams = Set(streams.map(\.index))
                    file.isLoading = false
                    file.error = streams.isEmpty ? "没有视频或音频流可分析。" : nil
                }
            } catch {
                updateFile(id: id) { file in
                    file.isLoading = false
                    file.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
    }

    private func updateFile(id: UUID, _ body: (inout BitrateToolFile) -> Void) {
        guard let index = files.firstIndex(where: { $0.id == id }) else { return }
        body(&files[index])
    }

    private func startAnalysis() {
        guard let ffprobe = model.ffprobeURL else {
            errorMessages = ["ffprobe 不可用，请检查 FFmpeg。"]
            return
        }
        let snapshot = files
        let bucket = bucketSeconds
        running = true
        series.removeAll()
        errorMessages.removeAll()
        progressText = "正在读取数据包…"

        Task { @MainActor in
            var collected: [BitrateSeries] = []
            var errors: [String] = []
            for file in snapshot {
                for stream in file.streams where file.selectedStreams.contains(stream.index) {
                    progressText = "正在分析 \(file.url.lastPathComponent) · \(stream.shortName)…"
                    do {
                        let analysis = try await BitrateAnalyzer.analyze(ffprobeURL: ffprobe, inputURL: file.url, stream: stream, bucketSeconds: bucket)
                        let color = palette[collected.count % palette.count]
                        let name = "\(file.url.lastPathComponent) · \(stream.shortName)"
                        let item = BitrateSeries(
                            id: "\(file.id.uuidString)-\(stream.index)-\(bucket)",
                            name: name,
                            color: color,
                            analysis: analysis
                        )
                        collected.append(item)
                        series = collected
                    } catch {
                        errors.append("\(file.url.lastPathComponent) · \(stream.shortName)：\((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)")
                    }
                }
            }
            errorMessages = errors
            progressText = ""
            running = false
        }
    }
}
