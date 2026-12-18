import SwiftUI
import AppKit
import FFmpegFreeUICore

struct QueueView: View {
    @Bindable var model: AppModel
    @State private var selectedTaskID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(
                title: "编码队列",
                subtitle: "并发、暂停、恢复与崩溃后重新连接均由任务内核处理",
                systemImage: "list.bullet.rectangle"
            )
            .padding(.horizontal, AppTheme.pagePadding)
            .padding(.top, 20)
            .padding(.bottom, 10)

            queueControls
                .padding(.horizontal, AppTheme.pagePadding)
                .padding(.bottom, 10)

            statsBar
                .padding(.horizontal, AppTheme.pagePadding)
                .padding(.bottom, 12)

            if model.queue.tasks.isEmpty {
                EmptyStateView(
                    systemImage: "tray",
                    title: "队列还是空的",
                    message: "在“准备文件”页添加素材并点击“按当前预设加入队列”，或者在“集成工具”里把合并、混流、抽流任务加入队列。"
                ) {
                    Button {
                        model.sidebarSelection = .prepare
                    } label: {
                        Label("去准备文件", systemImage: "tray.and.arrow.down")
                    }
                    .buttonStyle(ToneButtonStyle())
                }
            } else {
                HSplitView {
                    taskList
                        .frame(minWidth: 290, idealWidth: 370, maxWidth: 440)
                    detailPane
                        .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear { ensureSelection() }
        .onChange(of: model.queue.tasks.map(\.id)) { _, _ in
            ensureSelection()
        }
    }

    private var queueControls: some View {
        HStack(spacing: 8) {
            Button {
                model.queue.startAll()
            } label: {
                Label("开始全部", systemImage: "play.fill")
            }
            .buttonStyle(ToneButtonStyle())
            .disabled(model.queue.queuedCount == 0)

            Button {
                model.queue.pauseAll()
            } label: {
                Label("暂停全部", systemImage: "pause.fill")
            }
            .disabled(model.queue.runningCount == 0)

            Button {
                model.queue.resumeAll()
            } label: {
                Label("继续全部", systemImage: "play.circle")
            }
            .disabled(!model.queue.tasks.contains { $0.status == .paused })

            Button {
                model.queue.stopAll()
            } label: {
                Label("停止全部", systemImage: "stop.fill")
            }
            .disabled(!model.queue.hasActiveTasks)

            Spacer(minLength: 4)

            Button(role: .destructive) {
                model.queue.clearFinished()
            } label: {
                Label("清除已完成", systemImage: "trash")
            }
            .disabled(model.queue.finishedCount == 0)
        }
    }

    private var statsBar: some View {
        HStack(spacing: 10) {
            QueueStat(label: "运行中", value: "\(model.queue.runningCount)", color: AppTheme.brand, icon: "bolt.fill")
            QueueStat(label: "等待", value: "\(model.queue.queuedCount)", color: .secondary, icon: "clock")
            QueueStat(label: "已完成", value: "\(model.queue.tasks.count { $0.status == .completed })", color: AppTheme.success, icon: "checkmark.circle.fill")
            QueueStat(label: "失败 / 停止", value: "\(model.queue.tasks.count { $0.status == .failed || $0.status == .stopped })", color: AppTheme.danger, icon: "exclamationmark.triangle.fill")
            HStack(spacing: 6) {
                Image(systemName: "square.stack.3d.up")
                    .foregroundStyle(.secondary)
                Text("并发上限 \(model.settings.normalizedConcurrency)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                if model.settings.autoStartQueue {
                    Badge(text: "自动开始", color: AppTheme.brand)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
            Spacer(minLength: 0)
        }
    }

    private var taskList: some View {
        List(selection: $selectedTaskID) {
            ForEach(model.queue.tasks) { task in
                QueueTaskRow(task: task)
                    .tag(task.id as UUID?)
                    .contextMenu {
                        taskMenu(for: task)
                    }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private func taskMenu(for task: EncodingTask) -> some View {
        if task.status == .queued {
            Button("开始") { model.queue.start(taskID: task.id) }
        }
        if task.status == .running {
            Button("暂停") { model.queue.pause(taskID: task.id) }
        }
        if task.status == .paused {
            Button("继续") { model.queue.resume(taskID: task.id) }
        }
        if task.status.isActive {
            Button("停止") { model.queue.stop(taskID: task.id) }
        }
        if task.status.isFinished {
            Button("重置为等待中") { model.queue.reset(taskID: task.id) }
            Button("重试") { model.queue.retry(taskID: task.id) }
        }
        Divider()
        Button("在 Finder 中显示输出") {
            model.revealInFinder(URL(fileURLWithPath: task.outputPath))
        }
        .disabled(!FileManager.default.fileExists(atPath: task.outputPath))
        if !task.status.isActive {
            Divider()
            Button("移除任务", role: .destructive) { model.queue.remove(taskID: task.id) }
        }
    }

    @ViewBuilder
    private var detailPane: some View {
        if let id = selectedTaskID, let task = model.queue.task(withID: id) {
            TaskDetailView(model: model, task: task)
        } else {
            EmptyStateView(
                systemImage: "sidebar.left",
                title: "选择一个任务",
                message: "在左侧选择任务可查看实时进度、完整命令与 FFmpeg 日志。"
            )
        }
    }

    private func ensureSelection() {
        if let id = selectedTaskID, model.queue.tasks.contains(where: { $0.id == id }) {
            return
        }
        if let active = model.queue.tasks.first(where: { $0.status.isActive }) {
            selectedTaskID = active.id
        } else {
            selectedTaskID = model.queue.tasks.first?.id
        }
    }
}

private struct QueueStat: View {
    let label: String
    let value: String
    let color: Color
    let icon: String

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(label)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(minWidth: 88, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

private struct QueueTaskRow: View {
    let task: EncodingTask

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: statusIcon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(statusColor)
                    .frame(width: 16)
                Text(task.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Text(statusText)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(statusColor)
            }

            HStack(spacing: 8) {
                if task.status.isActive {
                    if task.progress.progressKnown || task.expectedDuration != nil {
                        ProgressView(value: min(max(task.progress.fraction, 0), 1))
                            .progressViewStyle(.linear)
                            .tint(statusColor)
                    } else {
                        ProgressView()
                            .progressViewStyle(.linear)
                            .tint(statusColor)
                    }
                } else if task.status == .completed {
                    ProgressView(value: 1)
                        .progressViewStyle(.linear)
                        .tint(AppTheme.success)
                } else {
                    ProgressView(value: 0)
                        .progressViewStyle(.linear)
                        .tint(.secondary.opacity(0.4))
                }
                Text(percentText)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 38, alignment: .trailing)
            }

            HStack(spacing: 6) {
                Text(task.presetName)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if task.status.isActive {
                    Text("\(task.speedText) · 剩余 \(task.etaText)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                } else if task.kind != .encode {
                    Badge(text: task.kind.displayName, color: .secondary)
                }
            }
        }
        .padding(.vertical, 5)
    }

    private var statusColor: Color {
        switch task.status {
        case .running: AppTheme.brand
        case .paused: AppTheme.warning
        case .completed: AppTheme.success
        case .failed: AppTheme.danger
        case .stopped: .secondary
        case .queued: .secondary
        }
    }

    private var statusIcon: String {
        switch task.status {
        case .running: "bolt.fill"
        case .paused: "pause.circle.fill"
        case .completed: "checkmark.circle.fill"
        case .failed: "xmark.octagon.fill"
        case .stopped: "stop.circle.fill"
        case .queued: "clock"
        }
    }

    private var statusText: String {
        switch task.status {
        case .running:
            task.currentStepTitle.isEmpty ? "编码中" : task.currentStepTitle
        case .paused: "已暂停"
        case .completed: "已完成"
        case .failed: "失败"
        case .stopped: "已停止"
        case .queued: "等待中"
        }
    }

    private var percentText: String {
        switch task.status {
        case .completed: "100%"
        case .queued: "—"
        case .failed, .stopped: String(format: "%.0f%%", task.progress.fraction * 100)
        default:
            task.progress.progressKnown || task.expectedDuration != nil
                ? String(format: "%.0f%%", task.progress.fraction * 100)
                : "…"
        }
    }
}

private struct TaskDetailView: View {
    @Bindable var model: AppModel
    let task: EncodingTask

    @State private var autoScroll = true
    @State private var logFilter: LogFilter = .all
    @State private var showCommand = false

    enum LogFilter: String, CaseIterable, Identifiable {
        case all
        case errors
        case system

        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "全部"
            case .errors: "错误"
            case .system: "系统"
            }
        }
    }

    private var logs: [LogLine] {
        let all = model.queue.logsByTask[task.id] ?? []
        switch logFilter {
        case .all:
            return all
        case .errors:
            return all.filter { $0.stream == .stderr && $0.looksLikeError }
        case .system:
            return all.filter { $0.stream == .system }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    progressCard
                    if !task.errorMessage.isEmpty {
                        errorCard
                    }
                    commandCard
                }
                .padding(16)
            }
            .frame(maxHeight: 440)

            DividerLine()

            logSection
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(task.name)
                            .font(.system(size: 16, weight: .bold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Badge(text: task.status.displayName, color: statusColor)
                        Badge(text: task.kind.displayName, color: .secondary)
                    }
                    Text(task.outputPath)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 8)
            }

            HStack(spacing: 8) {
                if task.status == .queued {
                    Button {
                        model.queue.start(taskID: task.id)
                    } label: {
                        Label("开始", systemImage: "play.fill")
                    }
                    .buttonStyle(ToneButtonStyle())
                }
                if task.status == .running {
                    Button {
                        model.queue.pause(taskID: task.id)
                    } label: {
                        Label("暂停", systemImage: "pause.fill")
                    }
                }
                if task.status == .paused {
                    Button {
                        model.queue.resume(taskID: task.id)
                    } label: {
                        Label("继续", systemImage: "play.fill")
                    }
                    .buttonStyle(ToneButtonStyle())
                }
                if task.status.isActive {
                    Button(role: .destructive) {
                        model.queue.stop(taskID: task.id)
                    } label: {
                        Label("停止", systemImage: "stop.fill")
                    }
                }
                if task.status.isFinished {
                    Button {
                        model.queue.retry(taskID: task.id)
                    } label: {
                        Label("重试", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(ToneButtonStyle())
                    Button {
                        model.queue.reset(taskID: task.id)
                    } label: {
                        Label("重置", systemImage: "arrow.uturn.backward")
                    }
                    Button(role: .destructive) {
                        model.queue.remove(taskID: task.id)
                    } label: {
                        Label("移除", systemImage: "trash")
                    }
                }
                Spacer(minLength: 4)
                if FileManager.default.fileExists(atPath: task.outputPath) {
                    Button {
                        model.revealInFinder(URL(fileURLWithPath: task.outputPath))
                    } label: {
                        Label("在 Finder 中显示", systemImage: "folder")
                    }
                }
            }
        }
    }

    private var statusColor: Color {
        switch task.status {
        case .running: AppTheme.brand
        case .paused: AppTheme.warning
        case .completed: AppTheme.success
        case .failed: AppTheme.danger
        case .stopped: .secondary
        case .queued: .secondary
        }
    }

    // MARK: Progress

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(progressHeadline)
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Text(percentText)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(statusColor)
            }

            if task.progress.progressKnown || task.status == .completed {
                ProgressView(value: min(max(task.progress.fraction, 0), 1))
                    .progressViewStyle(.linear)
                    .tint(statusColor)
            } else if task.status == .running {
                ProgressView()
                    .progressViewStyle(.linear)
            } else {
                ProgressView(value: 0)
                    .progressViewStyle(.linear)
            }

            LazyVGrid(columns: [GridItem(.flexible(minimum: 90), spacing: 10), GridItem(.flexible(minimum: 90), spacing: 10), GridItem(.flexible(minimum: 90), spacing: 10)], alignment: .leading, spacing: 9) {
                MetricTile(label: "速度", value: task.status == .running || task.status == .paused ? task.speedText : "--")
                MetricTile(label: "剩余时间", value: task.etaText)
                MetricTile(label: "已用时间", value: Timecode.compact(task.elapsedSeconds))
                MetricTile(label: "已处理时长", value: Timecode.compact(task.progress.outTime))
                MetricTile(label: "总时长（估计）", value: Timecode.compact(task.expectedDuration))
                MetricTile(label: "帧数", value: task.progress.frame.map(String.init) ?? "--")
                MetricTile(label: "帧率", value: task.progress.fps.map { String(format: "%.2f fps", $0) } ?? "--")
                MetricTile(label: "当前码率", value: task.progress.bitrate ?? "--")
                MetricTile(label: "输出大小", value: outputSizeText)
            }

            HStack(spacing: 12) {
                InspectorLabel(title: "预设", value: task.presetName)
                InspectorLabel(title: "输入", value: URL(fileURLWithPath: task.inputPath).lastPathComponent)
                InspectorLabel(title: "阶段", value: "\(min(task.progress.stepIndex + 1, task.steps.count)) / \(task.steps.count) · \(task.currentStepTitle)")
            }
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.68))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private var progressHeadline: String {
        switch task.status {
        case .queued: "等待开始"
        case .running: task.currentStepTitle
        case .paused: "已暂停（进程保持挂起）"
        case .completed: "编码完成"
        case .stopped: "已停止"
        case .failed: "执行失败"
        }
    }

    private var percentText: String {
        switch task.status {
        case .completed: "100%"
        case .queued: "—"
        default:
            (task.progress.progressKnown || task.expectedDuration != nil)
                ? String(format: "%.1f%%", task.progress.fraction * 100)
                : "…"
        }
    }

    private var outputSizeText: String {
        if let size = task.progress.totalSize, size > 0 {
            return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: task.outputPath),
           let size = attrs[.size] as? NSNumber, size.int64Value > 0 {
            return ByteCountFormatter.string(fromByteCount: size.int64Value, countStyle: .file)
        }
        return "--"
    }

    private var errorCard: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(task.status == .failed ? AppTheme.danger : AppTheme.warning)
            VStack(alignment: .leading, spacing: 4) {
                Text(task.status == .failed ? "失败信息" : "提示")
                    .font(.system(size: 12, weight: .semibold))
                Text(task.errorMessage)
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((task.status == .failed ? AppTheme.danger : AppTheme.warning).opacity(0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder((task.status == .failed ? AppTheme.danger : AppTheme.warning).opacity(0.24), lineWidth: 1)
        )
    }

    private var commandCard: some View {
        DisclosureGroup(isExpanded: $showCommand) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(task.steps.enumerated()), id: \.element.id) { index, step in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(task.steps.count > 1 ? "第 \(index + 1) 遍" : "命令") · \(step.title)")
                            .font(.system(size: 11.5, weight: .semibold))
                        ScrollView(.horizontal, showsIndicators: false) {
                            Text(step.displayCommandLine())
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(9)
                        }
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(nsColor: .textBackgroundColor).opacity(0.86)))
                    }
                }
                HStack(spacing: 8) {
                    Button {
                        model.copyToPasteboard(task.steps.map { $0.displayCommandLine() }.joined(separator: "\n\n"))
                    } label: {
                        Label("复制命令", systemImage: "doc.on.doc")
                    }
                    .controlSize(.small)
                    InfoRow(label: "FFmpeg", value: task.binaryPath, monospaced: true)
                }
            }
            .padding(.top, 8)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "terminal")
                    .foregroundStyle(AppTheme.brand)
                Text("查看执行命令")
                    .font(.system(size: 12, weight: .semibold))
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55))
        )
    }

    // MARK: Logs

    private var logSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "doc.plaintext")
                    .foregroundStyle(.secondary)
                Text("FFmpeg 日志")
                    .font(.system(size: 12, weight: .semibold))
                Text("\(logs.count)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                Spacer()
                Picker("日志筛选", selection: $logFilter) {
                    ForEach(LogFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 190)
                Toggle("自动滚动", isOn: $autoScroll)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)

            if logs.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "text.alignleft")
                        .font(.system(size: 22))
                        .foregroundStyle(.tertiary)
                    Text(task.status == .queued ? "任务开始后，FFmpeg 的日志会实时显示在这里。" : "暂无符合条件的日志。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LogTextView(lines: Array(logs.suffix(1200)), autoScroll: autoScroll)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .textBackgroundColor).opacity(0.55))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct MetricTile: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct LogTextView: NSViewRepresentable {
    let lines: [LogLine]
    let autoScroll: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 10, height: 9)
        textView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 2
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isRichText = true
        textView.usesFindBar = true
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        let signature = "\(lines.count)|\(lines.first?.id.uuidString ?? "")|\(lines.last?.id.uuidString ?? "")"
        guard context.coordinator.lastSignature != signature else { return }
        context.coordinator.lastSignature = signature

        let output = NSMutableAttributedString()
        let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        for line in lines {
            let color: NSColor
            if line.stream == .system {
                color = .systemTeal
            } else if line.looksLikeError {
                color = .systemRed
            } else {
                color = .labelColor
            }
            let prefix = line.stream == .system ? "▸ " : ""
            output.append(NSAttributedString(
                string: prefix + line.text + "\n",
                attributes: [.font: font, .foregroundColor: color]
            ))
        }
        textView.textStorage?.setAttributedString(output)
        if autoScroll {
            textView.scrollToEndOfDocument(nil)
        }
    }

    final class Coordinator {
        var lastSignature = ""
    }
}
