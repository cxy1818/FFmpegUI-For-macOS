import SwiftUI
import FFmpegFreeUICore

private struct QualityFileResult: Identifiable {
    let id = UUID()
    let file: URL
    var metrics: [QualityMetric: QualityResult] = [:]
    var errors: [QualityMetric: String] = [:]
    var runningMetric: QualityMetric?
    var finished = false
}

private struct QualityDetail: Equatable {
    var file: URL
    var metric: QualityMetric
    var result: QualityResult

    static func == (lhs: QualityDetail, rhs: QualityDetail) -> Bool {
        lhs.file == rhs.file && lhs.metric == rhs.metric && lhs.result == rhs.result
    }
}

struct QualityToolView: View {
    @Bindable var model: AppModel
    @State private var referencePath = ""
    @State private var referenceInfo: MediaInfo?
    @State private var referenceMessage: String?
    @State private var comparisonFiles: [URL] = []
    @State private var options = QualityOptions()
    @State private var results: [QualityFileResult] = []
    @State private var detail: QualityDetail?
    @State private var isRunning = false
    @State private var progressText = ""
    @State private var errorMessage: String?

    private let metricOrder: [QualityMetric] = [.psnr, .ssim, .vmaf]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            referenceCard
            comparisonCard
            optionsCard
            if !results.isEmpty {
                resultsCard
            }
            if let detail {
                detailCard(detail)
            }
        }
    }

    // MARK: - Reference

    private var referenceCard: some View {
        Card("参考视频（原始高质量版本）", systemImage: "star.circle", subtitle: "所有对比文件都会缩放到参考视频的分辨率与帧同步后逐帧比较") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    TextField("选择参考视频文件", text: $referencePath)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                        .disabled(isRunning)
                        .onSubmit { referencePathChanged() }
                    Button("选择…") {
                        if let url = FileDialogs.openFile(title: "选择参考视频", message: "选择未压缩或高质量的原始视频") {
                            referencePath = url.path
                            referencePathChanged()
                        }
                    }
                    .disabled(isRunning)
                }
                HStack(spacing: 8) {
                    if let info = referenceInfo {
                        Badge(text: info.primarySummary, color: AppTheme.brand, systemImage: "checkmark.circle")
                        if let width = info.videoStream?.width, let height = info.videoStream?.height {
                            Text("参考分辨率 \(width)×\(height) · 自动模型：\(height >= 2160 ? "vmaf_4k_v0.6.1" : "vmaf_v0.6.1")")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    } else if let referenceMessage {
                        Text(referenceMessage)
                            .font(.system(size: 11.5))
                            .foregroundStyle(AppTheme.warning)
                    } else if !referencePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button("读取参考视频信息") { referencePathChanged() }
                            .controlSize(.small)
                    } else {
                        Text("推荐用无损或视觉无损的母版作为参考；参考视频分辨率决定缩放目标和 VMAF 自动模型。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - Comparisons

    private var comparisonCard: some View {
        Card("对比视频（一次可评测多个）", systemImage: "rectangle.on.rectangle", subtitle: "每个文件按所选指标依次与参考视频比较；编码器输出或不同版本的压制结果都可以放进来") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Button {
                        let urls = FileDialogs.openFiles(title: "添加对比视频")
                        for url in urls {
                            let standard = url.standardizedFileURL
                            if standard.path != URL(fileURLWithPath: referencePath).standardizedFileURL.path,
                               !comparisonFiles.contains(standard) {
                                comparisonFiles.append(standard)
                            }
                        }
                    } label: {
                        Label("添加对比视频", systemImage: "plus")
                    }
                    .disabled(isRunning)
                    Button {
                        let referenceURL = URL(fileURLWithPath: (referencePath as NSString).expandingTildeInPath).standardizedFileURL
                        for file in model.preparedFiles.map(\.url) where file.path != referenceURL.path && !comparisonFiles.contains(file) {
                            comparisonFiles.append(file)
                        }
                    } label: {
                        Label("使用准备文件", systemImage: "tray.and.arrow.down")
                    }
                    .disabled(isRunning || model.preparedFiles.isEmpty)
                    Spacer()
                    if !comparisonFiles.isEmpty {
                        Text("\(comparisonFiles.count) 个对比文件")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Button(role: .destructive) {
                            comparisonFiles.removeAll()
                            results.removeAll()
                            detail = nil
                        } label: {
                            Label("清空", systemImage: "trash")
                        }
                        .disabled(isRunning)
                    }
                }

                if comparisonFiles.isEmpty {
                    Text("还没有对比视频。可以点击“添加对比视频”，或把“准备文件”页中已经添加的文件一键带过来。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.03)))
                } else {
                    VStack(spacing: 7) {
                        ForEach(comparisonFiles, id: \.self) { file in
                            HStack(spacing: 9) {
                                Image(systemName: "film")
                                    .foregroundStyle(AppTheme.brand)
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(file.lastPathComponent)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Text(file.deletingLastPathComponent().path)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                if isRunning, let index = comparisonFiles.firstIndex(of: file), results.indices.contains(index), !results[index].finished {
                                    if let runningMetric = results[index].runningMetric {
                                        ProgressView().controlSize(.small)
                                        Text("正在评测 \(runningMetric.displayName)…")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Badge(text: "等待中", color: .secondary)
                                    }
                                }
                                Button(role: .destructive) {
                                    comparisonFiles.removeAll { $0 == file }
                                    if let idx = results.firstIndex(where: { $0.file == file }) {
                                        results.remove(at: idx)
                                    }
                                    if detail?.file == file { detail = nil }
                                } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                }
                                .buttonStyle(.borderless)
                                .disabled(isRunning)
                                .help("移除")
                            }
                            .cardSurface()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Options

    private var optionsCard: some View {
        Card("评测指标与参数", systemImage: "slider.horizontal.3", subtitle: "PSNR / SSIM 使用 FFmpeg 内置滤镜；VMAF 需要 FFmpeg 包含 libvmaf") {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(metricOrder) { metric in
                        metricToggle(metric)
                    }
                    Spacer(minLength: 0)
                }

                if !model.ffmpegReady {
                    Text("尚未找到可用的 FFmpeg，无法执行评测。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(AppTheme.warning)
                } else {
                    let missing = metricOrder.filter { options.metrics.contains($0) && !model.capabilities.filters.contains($0.filterName) }
                    if !missing.isEmpty {
                        Text("当前 FFmpeg 缺少滤镜：" + missing.map { "\($0.displayName) (\($0.filterName))" }.joined(separator: "、") + "。请取消勾选或更换 FFmpeg。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(AppTheme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if options.metrics.contains(.vmaf) {
                    DividerLine()
                    HStack(spacing: 12) {
                        Text("VMAF 模型")
                            .fieldLabelSmall()
                        Picker("VMAF 模型", selection: $options.vmafModel) {
                            ForEach(VMAFModelChoice.allCases) { choice in
                                Text(choice.displayName).tag(choice)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 280, alignment: .leading)
                        Spacer()
                    }
                    if options.vmafModel == .custom {
                        HStack(spacing: 8) {
                            Text("模型 JSON")
                                .fieldLabelSmall()
                            TextField("选择 libvmaf 的 .json 模型文件", text: $options.customModelPath)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                            Button("选择…") {
                                if let url = FileDialogs.openFile(title: "选择 VMAF JSON 模型", message: "选择 libvmaf 兼容的 JSON 模型", allowedExtensions: ["json"]) {
                                    options.customModelPath = url.path
                                }
                            }
                        }
                    }
                    HStack(spacing: 16) {
                        HStack(spacing: 8) {
                            Text("汇总方式")
                                .fieldLabelSmall()
                            Picker("汇总方式", selection: $options.pool) {
                                ForEach(VMAFPool.allCases) { pool in
                                    Text(pool.displayName).tag(pool)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 190)
                        }
                        HStack(spacing: 8) {
                            Text("子采样")
                                .fieldLabelSmall()
                            Picker("子采样", selection: $options.subsample) {
                                Text("全部帧（最准确）").tag(0)
                                Text("每 2 帧取 1").tag(2)
                                Text("每 5 帧取 1").tag(5)
                                Text("每 10 帧取 1").tag(10)
                                Text("每 20 帧取 1").tag(20)
                            }
                            .labelsHidden()
                            .frame(width: 150)
                        }
                    }
                    Text("VMAF 默认按参考分辨率自动选择模型；模型值越大越好（满分 100）。子采样可显著加速长视频评测。")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                DividerLine()

                HStack(spacing: 14) {
                    HStack(spacing: 7) {
                        Text("开始时间")
                            .fieldLabelSmall()
                        TextField("留空从头开始", text: $options.startTime)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 130)
                    }
                    HStack(spacing: 7) {
                        Text("评测时长")
                            .fieldLabelSmall()
                        TextField("留空到片尾", text: $options.duration)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 130)
                    }
                    Spacer()
                }
                Toggle("优先使用 VideoToolbox 硬件解码（-hwaccel videotoolbox）", isOn: $options.preferHardwareDecode)
                    .font(.system(size: 12))
                    .help("评测两端都会先硬件解码；若失败或结果异常请关闭，使用软件解码。")

                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 11.5))
                        .foregroundStyle(AppTheme.danger)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 10) {
                    if isRunning {
                        ProgressView().controlSize(.small)
                        Text(progressText.isEmpty ? "正在评测…" : progressText)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    if !results.isEmpty {
                        Button {
                            results.removeAll()
                            detail = nil
                            errorMessage = nil
                        } label: {
                            Label("清除结果", systemImage: "xmark.circle")
                        }
                        .disabled(isRunning)
                    }
                    Button {
                        startEvaluation()
                    } label: {
                        Label(isRunning ? "正在评测…" : "开始评测", systemImage: "play.fill")
                    }
                    .buttonStyle(ToneButtonStyle())
                    .disabled(isRunning || comparisonFiles.isEmpty || referencePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || options.metrics.isEmpty)
                }
            }
        }
    }

    private func metricToggle(_ metric: QualityMetric) -> some View {
        let available = model.ffmpegReady ? model.capabilities.filters.contains(metric.filterName) : true
        let isOn = Binding<Bool>(
            get: { options.metrics.contains(metric) },
            set: { newValue in
                if newValue { options.metrics.insert(metric) } else { options.metrics.remove(metric) }
            }
        )
        return Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(metric.displayName)
                        .font(.system(size: 12.5, weight: .semibold))
                    if !available {
                        Badge(text: "缺少滤镜", color: AppTheme.danger)
                    }
                }
                Text(metric.subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.checkbox)
        .frame(maxWidth: 220, alignment: .leading)
        .disabled(isRunning)
    }

    // MARK: - Results

    private var resultsCard: some View {
        Card("评测结果", systemImage: "tablecells", subtitle: "点击任意指标单元格查看逐帧曲线与完整命令") {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("对比文件").frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(metricOrder) { metric in
                        Text(metric.displayName)
                            .frame(width: 122, alignment: .center)
                    }
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.vertical, 7)

                DividerLine()

                ForEach(results) { row in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.file.lastPathComponent)
                                    .font(.system(size: 12, weight: .semibold))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                if row.errors.isEmpty {
                                    Text("\(row.metrics.count) 项完成")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            ForEach(metricOrder) { metric in
                                resultCell(row: row, metric: metric)
                                    .frame(width: 122)
                            }
                        }
                        ForEach(metricOrder) { metric in
                            if let error = row.errors[metric] {
                                Text("\(metric.displayName)：\(error)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(AppTheme.danger)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.leading, 2)
                            }
                        }
                    }
                    .padding(.vertical, 8)
                    if row.id != results.last?.id {
                        DividerLine()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func resultCell(row: QualityFileResult, metric: QualityMetric) -> some View {
        if let result = row.metrics[metric] {
            let isSelected = detail?.file == row.file && detail?.metric == metric
            Button {
                detail = QualityDetail(file: row.file, metric: metric, result: result)
            } label: {
                Text(ChartFormat.metricValue(result.value, metric: metric))
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Color.black.opacity(0.86) : metricColor(metric))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(minWidth: 100)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? metricColor(metric).opacity(0.85) : metricColor(metric).opacity(0.11))
                    )
            }
            .buttonStyle(.plain)
            .help("点击查看 \(metric.displayName) 逐帧曲线")
        } else if row.runningMetric == metric {
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                Text("评测中").font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        } else if row.errors[metric] != nil {
            Image(systemName: "xmark.octagon.fill")
                .foregroundStyle(AppTheme.danger)
                .help("该项评测失败，详见下方错误信息")
        } else {
            Text("—")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.tertiary)
        }
    }

    private func detailCard(_ detail: QualityDetail) -> some View {
        let result = detail.result
        return Card("\(detail.file.lastPathComponent) · \(detail.metric.displayName) 逐帧结果", systemImage: "chart.xyaxis.line", subtitle: "共 \(result.frameCount) 帧 · 汇总口径取决于统计方式") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    metricSummaryTile("当前值", ChartFormat.metricValue(result.value, metric: detail.metric), color: metricColor(detail.metric))
                    metricSummaryTile("平均", ChartFormat.metricValue(result.pooledMean, metric: detail.metric))
                    metricSummaryTile("调和平均", ChartFormat.metricValue(result.pooledHarmonicMean, metric: detail.metric))
                    metricSummaryTile("最低帧", ChartFormat.metricValue(result.pooledMin, metric: detail.metric))
                    Spacer(minLength: 0)
                }
                MetricLineChart(
                    values: result.perFrame,
                    color: metricColor(detail.metric),
                    height: 170,
                    pinnedMax: detail.metric == .ssim ? 1.0 : (detail.metric == .vmaf ? 100.16 : nil),
                    pinnedMin: detail.metric == .ssim ? 0.0 : (detail.metric == .vmaf ? 0.0 : nil)
                )
                DisclosureGroup("查看完整命令") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(result.commandDisplay)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(9)
                    }
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(nsColor: .textBackgroundColor).opacity(0.86)))
                    .padding(.top, 6)
                    Button {
                        model.copyToPasteboard(result.commandDisplay)
                    } label: {
                        Label("复制命令", systemImage: "doc.on.doc")
                    }
                    .controlSize(.small)
                }
                .font(.system(size: 12, weight: .semibold))
            }
        }
    }

    private func metricSummaryTile(_ title: String, _ value: String, color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.035)))
    }

    private func metricColor(_ metric: QualityMetric) -> Color {
        switch metric {
        case .psnr: AppTheme.brand
        case .ssim: .blue
        case .vmaf: .orange
        }
    }

    // MARK: - Actions

    private func referencePathChanged() {
        let path = (referencePath as NSString).expandingTildeInPath.trimmingCharacters(in: .whitespacesAndNewlines)
        referenceInfo = nil
        referenceMessage = nil
        results.removeAll()
        detail = nil
        guard !path.isEmpty else { return }
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            referenceMessage = "找不到参考视频：\(path)"
            return
        }
        guard let ffprobe = model.ffprobeURL else {
            referenceMessage = "ffprobe 不可用，请检查 FFmpeg。"
            return
        }
        Task { @MainActor in
            do {
                let info = try await FFprobeService.probe(ffprobeURL: ffprobe, inputURL: url)
                guard referencePath.trimmingCharacters(in: .whitespacesAndNewlines) == path || referencePath == url.path || (referencePath as NSString).expandingTildeInPath == path else { return }
                guard info.videoStream?.width != nil, info.videoStream?.height != nil else {
                    referenceMessage = "该文件没有可用的视频流。"
                    return
                }
                referenceInfo = info
            } catch {
                referenceMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func startEvaluation() {
        guard let ffmpeg = model.installation?.ffmpegURL, model.ffmpegReady else {
            errorMessage = "FFmpeg 不可用，请先检查设置。"
            return
        }
        guard let ffprobe = model.ffprobeURL else {
            errorMessage = "ffprobe 不可用，请先检查 FFmpeg。"
            return
        }
        let referenceURL = URL(fileURLWithPath: (referencePath as NSString).expandingTildeInPath).standardizedFileURL
        guard FileManager.default.fileExists(atPath: referenceURL.path) else {
            errorMessage = "找不到参考视频：\(referenceURL.path)"
            return
        }
        let selectedMetrics = metricOrder.filter { options.metrics.contains($0) }
        guard !selectedMetrics.isEmpty else {
            errorMessage = "请至少选择一个评测指标。"
            return
        }
        if let missing = selectedMetrics.first(where: { !model.capabilities.filters.contains($0.filterName) }) {
            let message = "当前 FFmpeg 不包含 \(missing.displayName) 需要的 \(missing.filterName) 滤镜。"
            errorMessage = message
            model.alert = AppAlert(title: "缺少评测滤镜", message: message)
            return
        }
        let files = comparisonFiles
        let currentOptions = options
        let workDirectory = model.paths.caches.appendingPathComponent("quality", isDirectory: true)
        errorMessage = nil
        detail = nil
        isRunning = true
        results = files.map { QualityFileResult(file: $0) }
        progressText = "正在读取参考视频…"

        Task { @MainActor in
            do {
                let refInfo: MediaInfo
                if let existing = referenceInfo {
                    refInfo = existing
                } else {
                    refInfo = try await FFprobeService.probe(ffprobeURL: ffprobe, inputURL: referenceURL)
                    referenceInfo = refInfo
                }
                guard refInfo.videoStream?.width != nil, refInfo.videoStream?.height != nil else {
                    throw QualityAnalyzerError.missingReferenceVideo
                }
                for fileIndex in results.indices {
                    let file = results[fileIndex].file
                    for metric in selectedMetrics {
                        if Task.isCancelled { break }
                        results[fileIndex].runningMetric = metric
                        progressText = "\(file.lastPathComponent) · \(metric.displayName)（\(fileIndex + 1)/\(results.count)）"
                        do {
                            let result = try await QualityAnalyzer.run(
                                ffmpegURL: ffmpeg,
                                referenceURL: referenceURL,
                                distortedURL: file,
                                metric: metric,
                                referenceInfo: refInfo,
                                options: currentOptions,
                                workDirectory: workDirectory
                            )
                            results[fileIndex].metrics[metric] = result
                        } catch {
                            results[fileIndex].errors[metric] = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                        }
                    }
                    results[fileIndex].runningMetric = nil
                    results[fileIndex].finished = true
                }
                isRunning = false
                progressText = ""
            } catch {
                isRunning = false
                progressText = ""
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                for index in results.indices {
                    results[index].runningMetric = nil
                    results[index].finished = true
                }
            }
        }
    }
}

private extension Text {
    func fieldLabelSmall() -> some View {
        self
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .frame(width: 74, alignment: .leading)
    }
}
