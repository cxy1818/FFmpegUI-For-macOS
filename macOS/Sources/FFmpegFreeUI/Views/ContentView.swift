import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 238)
                .frame(maxHeight: .infinity)

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(width: 1)
                .frame(maxHeight: .infinity)

            detailContent
                .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
                .clipped()

            if model.isInspectorPresented {
                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(width: 1)
                    .frame(maxHeight: .infinity)

                CommandPreviewView(model: model)
                    .frame(width: 390)
                    .frame(maxHeight: .infinity)
                    .clipped()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar { toolbarContent }
        .preferredColorScheme(model.settings.appearance.colorScheme)
        .sheet(item: $model.importReport) { report in
            ImportReportSheet(report: report)
        }
        .sheet(isPresented: $model.savePresetSheetPresented) {
            SavePresetSheet(model: model)
        }
        .alert(item: $model.alert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("好"))
            )
        }
        .onOpenURL { url in
            guard url.isFileURL else { return }
            model.addFiles([url])
            model.sidebarSelection = .prepare
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    sidebarSectionHeader("工作流")
                    ForEach(SidebarItem.workflow) { item in
                        sidebarButton(item)
                    }

                    sidebarSectionHeader("工具与扩展")
                        .padding(.top, 10)
                    ForEach(SidebarItem.utilities) { item in
                        sidebarButton(item)
                    }

                    sidebarSectionHeader("后续版本")
                        .padding(.top, 10)
                    deferredRow(title: "Agent 智能体", icon: "sparkles")
                }
                .padding(.horizontal, 10)
                .padding(.top, 12)
                .padding(.bottom, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)

            DividerLine()

            Button {
                openSettings()
            } label: {
                HStack(spacing: 10) {
                    StatusDot(color: sidebarFFmpegColor, pulsing: model.ffmpegStatus == .searching)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("FFmpeg")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(model.ffmpegStatusText)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "gearshape")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("打开设置并管理 FFmpeg")
        }
        .background(.regularMaterial)
    }

    private var sidebarFFmpegColor: Color {
        switch model.ffmpegStatus {
        case .ready: AppTheme.success
        case .searching: AppTheme.warning
        case .missing, .failed: AppTheme.danger
        }
    }

    private func sidebarSectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
    }

    private func sidebarButton(_ item: SidebarItem) -> some View {
        let selected = model.sidebarSelection == item
        return Button {
            model.sidebarSelection = item
        } label: {
            HStack(spacing: 9) {
                Image(systemName: item.icon)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                Text(item.title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if item == .queue {
                    let active = model.queue.activeCount
                    let queued = model.queue.queuedCount
                    if active > 0 {
                        Badge(text: "\(active)", color: AppTheme.brand)
                    } else if queued > 0 {
                        Badge(text: "\(queued)", color: .secondary)
                    }
                } else if item == .prepare, !model.preparedFiles.isEmpty {
                    Badge(text: "\(model.preparedFiles.count)", color: .secondary)
                }
            }
            .foregroundStyle(selected ? AppTheme.brand : Color.primary.opacity(0.82))
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? AppTheme.brand.opacity(0.14) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .help(item.subtitle)
    }

    private func deferredRow(title: String, icon: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 18)
            Text(title)
                .font(.system(size: 13))
            Spacer(minLength: 4)
            Text("规划中")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.tertiary)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .help("该模块将在后续版本移植")
    }

    // MARK: - Detail

    @ViewBuilder
    private var detailContent: some View {
        switch model.sidebarSelection {
        case .prepare:
            PrepareFilesView(model: model)
        case .parameters:
            ParameterPanelView(model: model)
        case .queue:
            QueueView(model: model)
        case .tools:
            ToolsView(model: model)
        case .performance:
            PerformanceView(model: model)
        case .extensions:
            ExtensionsView(model: model)
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button {
                model.addFiles(FileDialogs.openFiles(title: "添加媒体文件"))
            } label: {
                Label("添加文件", systemImage: "plus")
            }
            .help("添加媒体文件（也可以直接把文件拖进“准备文件”页）")

            Button {
                if let directory = FileDialogs.openDirectory(title: "添加整个文件夹", message: "递归添加文件夹内可识别的媒体文件") {
                    model.addFiles([directory])
                }
            } label: {
                Label("添加文件夹", systemImage: "folder.badge.plus")
            }
            .help("递归添加文件夹中的媒体文件")
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    model.isInspectorPresented.toggle()
                }
            } label: {
                Label("命令预览", systemImage: "sidebar.right")
            }
            .help(model.isInspectorPresented ? "隐藏命令预览" : "显示命令预览")

            Button {
                openSettings()
            } label: {
                Label("设置", systemImage: "gearshape")
            }
            .help("设置（⌘,）")
        }
    }
}

struct ImportReportSheet: View {
    let report: ImportReport
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(AppTheme.brand)
                Text(report.title)
                    .font(.system(size: 17, weight: .bold))
                Spacer()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(report.lines.enumerated()), id: \.offset) { index, line in
                        HStack(alignment: .top, spacing: 8) {
                            if report.lines.count > 1 {
                                Text("\(index + 1).")
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            Text(line)
                                .font(.system(size: 12.5))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(12)
            }
            .frame(minHeight: 140, maxHeight: 360)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
            )

            HStack {
                Spacer()
                Button("关闭") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(22)
        .frame(width: 560)
    }
}

struct SavePresetSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name: String = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(AppTheme.brand)
                Text("另存为预设")
                    .font(.system(size: 17, weight: .bold))
            }
            Text("内置预设不会被修改。保存后会创建一个可编辑的自定义预设，并设为当前预设。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("预设名称", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(save)
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 430)
        .onAppear {
            if name.isEmpty {
                name = model.selectedPresetIsBuiltin ? "\(model.preset.name) 副本" : model.preset.name
            }
            focused = true
        }
    }

    private func save() {
        if model.savePresetAs(name: name) {
            model.savePresetSheetPresented = false
            dismiss()
        }
    }
}
