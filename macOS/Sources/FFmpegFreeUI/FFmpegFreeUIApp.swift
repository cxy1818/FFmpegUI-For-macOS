import SwiftUI

@main
struct FFmpegFreeUIApp: App {
    @State private var model: AppModel

    init() {
        Diagnostics.runIfRequested()
        _model = State(initialValue: AppModel())
    }

    var body: some Scene {
        Window("FFmpegFreeUI", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 1180, idealWidth: 1480, maxWidth: .infinity, minHeight: 720, idealHeight: 900, maxHeight: .infinity)
        }
        .defaultSize(width: 1440, height: 860)
        .windowToolbarStyle(.unified)
        .commands {
            AppCommands(model: model)
        }

        Settings {
            SettingsView(model: model)
                .frame(width: 680, height: 540)
        }
    }
}

struct AppCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("添加媒体文件…") {
                model.addFiles(FileDialogs.openFiles(title: "添加媒体文件"))
            }
            .keyboardShortcut("o", modifiers: .command)

            Button("添加文件夹…") {
                if let directory = FileDialogs.openDirectory(title: "添加整个文件夹", message: "递归添加文件夹内可识别的媒体文件") {
                    model.addFiles([directory])
                }
            }
            .keyboardShortcut("o", modifiers: [.command, .shift])

            Divider()

            Button("将准备文件加入队列") {
                model.enqueuePreparedFiles()
            }
            .keyboardShortcut(.return, modifiers: [.command])
            .disabled(model.preparedFiles.isEmpty)
        }

        CommandMenu("工作区") {
            Button("准备文件") { model.sidebarSelection = .prepare }
                .keyboardShortcut("1", modifiers: .command)
            Button("参数面板") { model.sidebarSelection = .parameters }
                .keyboardShortcut("2", modifiers: .command)
            Button("编码队列") { model.sidebarSelection = .queue }
                .keyboardShortcut("3", modifiers: .command)
            Button("集成工具") { model.sidebarSelection = .tools }
                .keyboardShortcut("4", modifiers: .command)
            Button("性能监控") { model.sidebarSelection = .performance }
                .keyboardShortcut("5", modifiers: .command)
            Button("插件与远程") { model.sidebarSelection = .extensions }
                .keyboardShortcut("6", modifiers: .command)

            Menu("集成工具") {
                Button("合并") { model.selectedToolTab = .merge; model.sidebarSelection = .tools }
                    .keyboardShortcut("1", modifiers: [.command, .option])
                Button("混流") { model.selectedToolTab = .mux; model.sidebarSelection = .tools }
                    .keyboardShortcut("2", modifiers: [.command, .option])
                Button("抽流") { model.selectedToolTab = .extract; model.sidebarSelection = .tools }
                    .keyboardShortcut("3", modifiers: [.command, .option])
                Button("比特率可视化") { model.selectedToolTab = .bitrate; model.sidebarSelection = .tools }
                    .keyboardShortcut("4", modifiers: [.command, .option])
                Button("质量评测") { model.selectedToolTab = .quality; model.sidebarSelection = .tools }
                    .keyboardShortcut("5", modifiers: [.command, .option])
                Button("Whisper 字幕") { model.selectedToolTab = .whisper; model.sidebarSelection = .tools }
                    .keyboardShortcut("6", modifiers: [.command, .option])
            }

            Divider()

            Button("开始全部任务") { model.queue.startAll() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model.queue.queuedCount == 0)
            Button("暂停全部") { model.queue.pauseAll() }
                .disabled(model.queue.runningCount == 0)
            Button("继续全部") { model.queue.resumeAll() }
                .disabled(!model.queue.tasks.contains { $0.status == .paused })
            Button("停止全部") { model.queue.stopAll() }
                .disabled(!model.queue.hasActiveTasks)

            Divider()

            Button("导入预设…") { model.importPresetFromPanel() }
            Button("导出当前预设…") { model.exportSelectedPresetFromPanel() }
        }

        CommandGroup(after: .toolbar) {
            Button("显示 / 隐藏命令预览") {
                model.isInspectorPresented.toggle()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
        }
    }
}
