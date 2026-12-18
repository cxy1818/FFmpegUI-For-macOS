import SwiftUI
import FFmpegFreeUICore

struct PrepareFilesView: View {
    @Bindable var model: AppModel
    @Environment(\.openSettings) private var openSettings
    @State private var isDropTargeted = false
    @State private var infoFile: PreparedFile?

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(
                title: "准备文件",
                subtitle: "添加视频、音频或文件夹；媒体信息由 ffprobe 在后台读取",
                systemImage: "tray.and.arrow.down"
            ) {
                HStack(spacing: 8) {
                    Button {
                        model.addFiles(FileDialogs.openFiles(title: "添加媒体文件"))
                    } label: {
                        Label("添加文件", systemImage: "plus")
                    }
                    Button {
                        if let directory = FileDialogs.openDirectory(title: "添加整个文件夹", message: "递归添加文件夹内可识别的媒体文件") {
                            model.addFiles([directory])
                        }
                    } label: {
                        Label("添加文件夹", systemImage: "folder.badge.plus")
                    }
                    if !model.preparedFiles.isEmpty {
                        Button(role: .destructive) {
                            model.clearPreparedFiles()
                        } label: {
                            Label("清空", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(.horizontal, AppTheme.pagePadding)
            .padding(.top, 20)
            .padding(.bottom, 14)

            if model.preparedFiles.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    presetStrip
                        .padding(.horizontal, AppTheme.pagePadding)
                        .padding(.bottom, 12)
                    fileList
                }
            }
        }
        .overlay {
            if isDropTargeted {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(AppTheme.brand.opacity(0.10))
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(AppTheme.brand, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    VStack(spacing: 8) {
                        Image(systemName: "arrow.down.doc.fill")
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundStyle(AppTheme.brand)
                        Text("松开鼠标添加文件或文件夹")
                            .font(.system(size: 15, weight: .semibold))
                    }
                }
                .padding(16)
                .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let fileURLs = urls.filter(\.isFileURL)
            guard !fileURLs.isEmpty else { return false }
            model.addFiles(fileURLs)
            return true
        } isTargeted: { targeted in
            withAnimation(.easeInOut(duration: 0.12)) {
                isDropTargeted = targeted
            }
        }
        .sheet(item: $infoFile) { file in
            MediaInfoSheet(file: file)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 0) {
            EmptyStateView(
                systemImage: "film.stack",
                title: "把媒体文件拖到这里",
                message: "支持 MP4、MOV、MKV、WebM、MP3、FLAC 等常见音视频格式，也可以一次拖入整个文件夹。添加后可以在参数面板里调整输出，再按当前预设加入队列。"
            ) {
                Button {
                    model.addFiles(FileDialogs.openFiles(title: "添加媒体文件"))
                } label: {
                    Label("选择文件…", systemImage: "plus")
                }
                .buttonStyle(ToneButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.025))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
        )
        .padding(.horizontal, AppTheme.pagePadding)
        .padding(.bottom, AppTheme.pagePadding)
    }

    private var totalSize: Int64 {
        model.preparedFiles.compactMap(\.info?.size).reduce(0, +)
    }

    private var presetStrip: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(AppTheme.brand.opacity(0.14))
                    .frame(width: 38, height: 38)
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.brand)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(model.preset.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                    Badge(text: model.preset.video.codec.displayName, color: AppTheme.brand)
                    if totalSize > 0 {
                        Badge(text: ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file), color: .secondary)
                    }
                }
                Text(model.preset.summary.isEmpty ? "自定义预设" : model.preset.summary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            if !model.ffmpegReady {
                Button {
                    openSettings()
                } label: {
                    Label("先配置 FFmpeg", systemImage: "exclamationmark.triangle.fill")
                }
                .buttonStyle(ToneButtonStyle(color: AppTheme.warning))
            } else {
                Button {
                    model.enqueuePreparedFiles()
                } label: {
                    Label("按当前预设加入队列", systemImage: "plus.rectangle.on.rectangle")
                }
                .buttonStyle(ToneButtonStyle())
                .help("为每个文件生成一个编码任务（⌘↩）")
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.cornerRadius, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.72))
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }

    private var fileList: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(model.preparedFiles) { file in
                    PreparedFileRow(
                        file: file,
                        onInfo: { infoFile = file },
                        onRemove: { model.removePreparedFile(file) },
                        onReveal: { model.revealInFinder(file.url) }
                    )
                }
            }
            .padding(.horizontal, AppTheme.pagePadding)
            .padding(.bottom, AppTheme.pagePadding)
        }
    }
}

struct PreparedFileRow: View {
    let file: PreparedFile
    let onInfo: () -> Void
    let onRemove: () -> Void
    let onReveal: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(iconColor.opacity(0.14))
                    .frame(width: 38, height: 38)
                Image(systemName: iconName)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(iconColor)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(file.url.lastPathComponent)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let info = file.info, !info.primarySummary.isEmpty {
                        Badge(text: info.primarySummary, color: .secondary)
                    }
                    if let format = file.info?.formatName, !format.isEmpty {
                        Text(format.split(separator: ",").first.map(String.init) ?? format)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }
                Text(file.url.deletingLastPathComponent().path)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let error = file.probeError, !file.isLoading {
                    Text("ffprobe：\(error)")
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.warning)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 8)

            if file.isLoading {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 18, height: 18)
            } else if file.info != nil {
                Button(action: onInfo) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 14))
                }
                .buttonStyle(.borderless)
                .help("查看媒体流信息")
            }

            Button(action: onReveal) {
                Image(systemName: "folder")
                    .font(.system(size: 13.5))
            }
            .buttonStyle(.borderless)
            .help("在 Finder 中显示")

            Button(role: .destructive, action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("从列表移除")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.62))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .contextMenu {
            Button("查看媒体信息", action: onInfo)
                .disabled(file.info == nil)
            Button("在 Finder 中显示", action: onReveal)
            Divider()
            Button("移除", role: .destructive, action: onRemove)
        }
    }

    private var iconName: String {
        if let info = file.info {
            if info.videoStream != nil { return "film" }
            if info.audioStream != nil { return "waveform" }
            return "doc"
        }
        return "film"
    }

    private var iconColor: Color {
        if let info = file.info {
            if info.videoStream != nil { return AppTheme.brand }
            if info.audioStream != nil { return .purple }
            return .secondary
        }
        return .secondary
    }
}

struct MediaInfoSheet: View {
    let file: PreparedFile
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(AppTheme.brand)
                VStack(alignment: .leading, spacing: 2) {
                    Text(file.url.lastPathComponent)
                        .font(.system(size: 16, weight: .bold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(file.url.deletingLastPathComponent().path)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
            }

            if let info = file.info {
                VStack(spacing: 8) {
                    InfoRow(label: "容器", value: info.formatName ?? "未知")
                    InfoRow(label: "时长", value: Timecode.format(info.duration ?? 0))
                    if let size = info.size {
                        InfoRow(label: "文件大小", value: ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                    }
                    if let bitRate = info.bitRate {
                        InfoRow(label: "总码率", value: ByteCountFormatter.string(fromByteCount: bitRate, countStyle: .file) + "/s")
                    }
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.035))
                )

                Text("媒体流（\(info.streams.count)）")
                    .font(.system(size: 13, weight: .semibold))

                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(info.streams) { stream in
                            HStack(alignment: .top, spacing: 10) {
                                Text("#\(stream.index)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 28, alignment: .leading)
                                Badge(text: stream.kindDisplayName, color: badgeColor(for: stream))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(stream.detailText)
                                        .font(.system(size: 12))
                                        .textSelection(.enabled)
                                    if let title = stream.title, !title.isEmpty {
                                        Text(title)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.primary.opacity(0.03))
                            )
                        }
                    }
                }
                .frame(maxHeight: 280)
            } else {
                Text(file.probeError ?? "暂无媒体信息")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("关闭") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(22)
        .frame(width: 600)
    }

    private func badgeColor(for stream: MediaStream) -> Color {
        if stream.isVideo { return AppTheme.brand }
        if stream.isAudio { return .purple }
        return .orange
    }
}
