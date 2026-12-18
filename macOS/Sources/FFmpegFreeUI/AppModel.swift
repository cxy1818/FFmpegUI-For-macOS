import Foundation
import Observation
import AppKit
import UniformTypeIdentifiers
import FFmpegFreeUICore

enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
    case prepare
    case parameters
    case queue
    case tools
    case performance
    case extensions

    var id: String { rawValue }

    var title: String {
        switch self {
        case .prepare: "准备文件"
        case .parameters: "参数面板"
        case .queue: "编码队列"
        case .tools: "集成工具"
        case .performance: "性能监控"
        case .extensions: "插件与远程"
        }
    }

    var icon: String {
        switch self {
        case .prepare: "tray.and.arrow.down"
        case .parameters: "slider.horizontal.3"
        case .queue: "list.bullet.rectangle"
        case .tools: "wrench.and.screwdriver"
        case .performance: "gauge.with.dots.needle.67percent"
        case .extensions: "puzzlepiece.extension"
        }
    }

    var subtitle: String {
        switch self {
        case .prepare: "添加素材并查看媒体信息"
        case .parameters: "配置编码参数与滤镜"
        case .queue: "执行、监控和恢复编码任务"
        case .tools: "合并、混流、抽流、比特率、质量评测与字幕"
        case .performance: "原生 CPU、内存与 Apple GPU 实时采样"
        case .extensions: "原生命令行插件与 UDP 远程调用"
        }
    }

    /// Primary workflow items shown in the first sidebar section.
    static let workflow: [SidebarItem] = [.prepare, .parameters, .queue, .tools]
    static let utilities: [SidebarItem] = [.performance, .extensions]
}

struct PreparedFile: Identifiable, Hashable {
    var id: String { url.path }
    var url: URL
    var info: MediaInfo?
    var isLoading: Bool
    var probeError: String?
}

enum FFmpegStatus: Equatable {
    case searching
    case ready
    case missing
    case failed(String)
}

struct CommandPreviewState {
    var inputURL: URL
    var outputURL: URL?
    var built: BuiltCommand?
    var errorText: String?
    var issues: [PresetIssue]
    var isPlaceholderInput: Bool
}

struct AppAlert: Identifiable {
    var id = UUID()
    var title: String
    var message: String
}

struct ImportReport: Identifiable {
    var id = UUID()
    var title: String
    var lines: [String]
}

@MainActor
@Observable
final class AppModel {
    var sidebarSelection: SidebarItem = .prepare
    var selectedToolTab: IntegrationToolTab = .merge
    var settings: AppSettings {
        didSet {
            guard oldValue != settings else { return }
            try? settingsStore.save(settings)
            syncQueueConfiguration()
            if oldValue.remoteEnabled != settings.remoteEnabled || oldValue.remotePort != settings.remotePort {
                syncRemoteControl()
            }
        }
    }

    private(set) var builtinPresets: [EncodingPreset] = BuiltinPresets.all
    private(set) var customPresets: [EncodingPreset] = []
    var selectedPresetID: UUID = BuiltinPresets.defaultPreset.id
    var preset: EncodingPreset = BuiltinPresets.defaultPreset

    var preparedFiles: [PreparedFile] = []

    private(set) var ffmpegCandidates: [FFmpegInstallation] = []
    private(set) var installation: FFmpegInstallation?
    private(set) var capabilities: FFmpegCapabilities = .empty
    private(set) var ffmpegStatus: FFmpegStatus = .searching
    private(set) var ffmpegNotice: String?
    private(set) var lastFFmpegProbeDate: Date?

    let queue: QueueCoordinator
    let paths: AppPaths
    @ObservationIgnored let settingsStore: SettingsStore
    @ObservationIgnored let presetStore: PresetStore
    @ObservationIgnored let remoteServer = RemoteControlServer()

    var isInspectorPresented: Bool = true
    var alert: AppAlert?
    var importReport: ImportReport?
    var savePresetSheetPresented: Bool = false
    var statusMessage: String = ""

    @ObservationIgnored private var probeGeneration = 0

    init(paths: AppPaths = AppPaths()) {
        self.paths = paths
        try? paths.ensureDirectories()

        let settingsStore = SettingsStore(fileURL: paths.settingsFile)
        self.settingsStore = settingsStore
        let loadedSettings = settingsStore.load()
        self.settings = loadedSettings

        let presetStore = PresetStore(fileURL: paths.presetsFile)
        self.presetStore = presetStore
        let loadedCustom = presetStore.loadCustomPresets()
        self.customPresets = loadedCustom

        let all = BuiltinPresets.all + loadedCustom
        let selected = all.first(where: { $0.id.uuidString == loadedSettings.selectedPresetID }) ?? BuiltinPresets.defaultPreset
        self.selectedPresetID = selected.id
        self.preset = selected

        let configuration = QueueConfiguration(
            concurrencyLimit: loadedSettings.normalizedConcurrency,
            autoStart: loadedSettings.autoStartQueue,
            overwriteExisting: loadedSettings.overwriteExisting,
            playSoundOnFinish: loadedSettings.playSoundOnFinish
        )
        self.queue = QueueCoordinator(paths: paths, configuration: configuration)

        queue.onTaskFinished = { [weak self] task in
            self?.handleTaskFinished(task)
        }
        remoteServer.onRequest = { [weak self] request, reply in
            self?.handleRemoteRequest(request, reply: reply)
        }

        Task { @MainActor [weak self] in
            await self?.refreshFFmpeg()
            self?.syncRemoteControl()
        }
    }

    // MARK: - Presets

    var allPresets: [EncodingPreset] {
        builtinPresets + customPresets
    }

    var selectedPresetIsBuiltin: Bool {
        allPresets.first(where: { $0.id == selectedPresetID })?.isBuiltin ?? true
    }

    var selectedPreset: EncodingPreset {
        allPresets.first(where: { $0.id == selectedPresetID }) ?? BuiltinPresets.defaultPreset
    }

    var hasUnsavedPresetChanges: Bool {
        preset != selectedPreset
    }

    func selectPreset(id: UUID) {
        guard let found = allPresets.first(where: { $0.id == id }) else { return }
        selectedPresetID = found.id
        preset = found
        settings.selectedPresetID = found.id.uuidString
    }

    func reloadSelectedPreset() {
        preset = selectedPreset
    }

    func saveSelectedCustomPreset() {
        guard !selectedPresetIsBuiltin else {
            savePresetSheetPresented = true
            return
        }
        var updated = preset
        updated.id = selectedPresetID
        updated.isBuiltin = false
        if updated.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            updated.summary = "自定义预设"
        }
        if let index = customPresets.firstIndex(where: { $0.id == selectedPresetID }) {
            customPresets[index] = updated
        } else {
            customPresets.append(updated)
        }
        preset = updated
        persistCustomPresets()
        statusMessage = "已保存预设“\(updated.name)”"
    }

    @discardableResult
    func savePresetAs(name rawName: String) -> Bool {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            alert = AppAlert(title: "预设名称不能为空", message: "请输入一个预设名称。")
            return false
        }
        var copy = preset
        if let existing = customPresets.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            copy.id = existing.id
            copy.isBuiltin = false
            copy.name = name
            if copy.summary.isEmpty { copy.summary = "自定义预设" }
            if let index = customPresets.firstIndex(where: { $0.id == existing.id }) {
                customPresets[index] = copy
            }
        } else {
            copy.id = UUID()
            copy.isBuiltin = false
            copy.name = name
            if copy.summary.isEmpty { copy.summary = "自定义预设" }
            customPresets.append(copy)
        }
        preset = copy
        selectedPresetID = copy.id
        settings.selectedPresetID = copy.id.uuidString
        persistCustomPresets()
        statusMessage = "已保存预设“\(name)”"
        return true
    }

    func deleteSelectedCustomPreset() {
        guard !selectedPresetIsBuiltin else { return }
        customPresets.removeAll { $0.id == selectedPresetID }
        persistCustomPresets()
        selectPreset(id: BuiltinPresets.defaultPreset.id)
        statusMessage = "已删除自定义预设"
    }

    func newPreset() {
        var base = BuiltinPresets.defaultPreset
        base.id = UUID()
        base.isBuiltin = false
        base.summary = "自定义预设"
        let existingNames = Set(customPresets.map(\.name))
        var index = 1
        var name = "自定义预设"
        while existingNames.contains(name) {
            index += 1
            name = "自定义预设 \(index)"
        }
        base.name = name
        customPresets.append(base)
        persistCustomPresets()
        preset = base
        selectedPresetID = base.id
        settings.selectedPresetID = base.id.uuidString
        statusMessage = "已新建预设“\(name)”"
    }

    func duplicateSelectedPreset() {
        var copy = preset
        copy.id = UUID()
        copy.isBuiltin = false
        copy.name = copy.name + " 副本"
        copy.summary = copy.summary.isEmpty ? "自定义预设" : copy.summary
        customPresets.append(copy)
        persistCustomPresets()
        preset = copy
        selectedPresetID = copy.id
        settings.selectedPresetID = copy.id.uuidString
        statusMessage = "已创建预设副本"
    }

    private func persistCustomPresets() {
        do {
            try presetStore.saveCustomPresets(customPresets)
        } catch {
            alert = AppAlert(title: "保存预设失败", message: error.localizedDescription)
        }
    }

    func importPresetFromPanel() {
        guard let url = FileDialogs.openFile(
            title: "导入预设",
            message: "支持 Mac 版导出的 .json 预设，也会尽力迁移 Windows 版 3FUI 预设",
            allowedExtensions: ["json"]
        ) else { return }
        importPreset(from: url)
    }

    func exportSelectedPresetFromPanel() {
        guard let url = FileDialogs.saveFile(
            title: "导出当前预设",
            defaultName: "\(preset.name).ffpreset.json",
            allowedTypes: [.json]
        ) else { return }
        exportPreset(preset, to: url)
    }

    func exportPreset(_ preset: EncodingPreset, to url: URL) {
        do {
            let data = try PresetTransfer.encode(preset)
            try data.write(to: url, options: .atomic)
            statusMessage = "已导出预设到 \(url.lastPathComponent)"
        } catch {
            alert = AppAlert(title: "导出失败", message: error.localizedDescription)
        }
    }

    func importPreset(from url: URL) {
        do {
            let data = try Data(contentsOf: url)
            var imported: EncodingPreset
            var warnings: [String] = []
            do {
                imported = try PresetTransfer.decode(data)
            } catch {
                let result = try WindowsPresetImporter.importPreset(data: data, filename: url.deletingPathExtension().lastPathComponent)
                imported = result.preset
                warnings = result.warnings
            }
            imported.id = UUID()
            imported.isBuiltin = false
            let baseName = imported.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "导入的预设" : imported.name
            var name = baseName
            var suffix = 2
            while customPresets.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                name = "\(baseName) (\(suffix))"
                suffix += 1
            }
            imported.name = name
            if warnings.isEmpty {
                warnings.append("已成功导入预设“\(name)”。")
            } else {
                warnings.insert("已导入为自定义预设“\(name)”，请检查以下兼容性说明：", at: 0)
            }
            customPresets.append(imported)
            persistCustomPresets()
            preset = imported
            selectedPresetID = imported.id
            settings.selectedPresetID = imported.id.uuidString
            importReport = ImportReport(title: "预设导入结果", lines: warnings)
        } catch {
            alert = AppAlert(title: "导入预设失败", message: error.localizedDescription)
        }
    }

    func setVideoCodec(_ codec: VideoCodec) {
        guard preset.video.codec != codec else { return }
        let keepHardwareDecode = preset.video.hardwareDecode
        preset.video = codec.defaultSettings
        preset.video.hardwareDecode = keepHardwareDecode && codec != .copy && codec != .disabled
    }

    func setAudioCodec(_ codec: AudioCodec) {
        guard preset.audio.codec != codec else { return }
        preset.audio.applyDefaults(for: codec)
    }

    // MARK: - FFmpeg

    var ffmpegReady: Bool {
        installation != nil && !capabilities.isEmpty
    }

    var ffprobeURL: URL? {
        if let url = installation?.ffprobeURL { return url }
        guard let ffmpeg = installation?.ffmpegURL else { return nil }
        let sibling = ffmpeg.deletingLastPathComponent().appendingPathComponent("ffprobe")
        return FileManager.default.isExecutableFile(atPath: sibling.path) ? sibling : nil
    }

    var ffmpegShortVersion: String {
        if capabilities.version.isEmpty {
            return installation?.ffmpegURL.path ?? "未找到 FFmpeg"
        }
        let parts = capabilities.version.split(separator: " ")
        if parts.count >= 3 {
            return "FFmpeg \(parts[2])"
        }
        return capabilities.version
    }

    var ffmpegStatusText: String {
        switch ffmpegStatus {
        case .searching: return "正在检测 FFmpeg…"
        case .ready:
            let source = installation?.source.displayName ?? ""
            return "\(ffmpegShortVersion) · \(source)"
        case .missing: return "未找到 FFmpeg"
        case .failed(let message): return "FFmpeg 不可用：\(message)"
        }
    }

    func refreshFFmpeg() async {
        probeGeneration += 1
        let generation = probeGeneration
        ffmpegStatus = .searching
        let customPath = settings.customFFmpegPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates = FFmpegLocator.candidates(customPath: customPath.isEmpty ? nil : customPath)
        ffmpegCandidates = candidates

        guard let chosen = candidates.first else {
            installation = nil
            capabilities = .empty
            ffmpegStatus = .missing
            ffmpegNotice = customPath.isEmpty ? nil : "自定义路径不可用，且系统里也没有找到 FFmpeg。"
            return
        }

        var notice: String?
        if !customPath.isEmpty, chosen.source != .custom {
            notice = "自定义 FFmpeg 路径不可用，已回退到 \(chosen.source.displayName)：\(chosen.ffmpegURL.path)"
        }

        do {
            let probed = try await FFmpegProbe.probe(ffmpegURL: chosen.ffmpegURL)
            guard generation == probeGeneration else { return }
            installation = chosen
            capabilities = probed
            lastFFmpegProbeDate = Date()
            ffmpegNotice = notice
            ffmpegStatus = .ready
            reprobeUnresolvedFiles()
        } catch {
            guard generation == probeGeneration else { return }
            installation = chosen
            capabilities = .empty
            ffmpegNotice = notice
            ffmpegStatus = .failed(error.localizedDescription)
        }
    }

    func updateCustomFFmpegPath(_ path: String) {
        settings.customFFmpegPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { @MainActor [weak self] in
            await self?.refreshFFmpeg()
        }
    }

    // MARK: - Prepared files

    private static let mediaExtensions: Set<String> = [
        "mp4", "m4v", "mov", "qt", "mkv", "webm", "avi", "flv", "f4v", "wmv", "asf", "ts", "m2ts", "mts", "mpg", "mpeg", "vob", "3gp", "3g2", "ogv", "mxf", "dv", "y4m",
        "mp3", "m4a", "m4b", "aac", "flac", "wav", "wave", "ogg", "oga", "opus", "wma", "aiff", "aif", "alac", "mka", "ac3", "eac3", "dts", "amr", "mid", "midi",
        "srt", "ass", "ssa", "vtt", "sup", "sub", "idx",
    ]

    func addFiles(_ urls: [URL]) {
        let fileManager = FileManager.default
        var collected: [URL] = []
        for url in urls {
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                if let enumerator = fileManager.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                ) {
                    for case let child as URL in enumerator {
                        guard (try? child.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                        if Self.mediaExtensions.contains(child.pathExtension.lowercased()) {
                            collected.append(child)
                        }
                    }
                }
            } else {
                collected.append(url)
            }
        }

        var added = 0
        for url in collected {
            let standardized = url.standardizedFileURL
            guard !preparedFiles.contains(where: { $0.url.path == standardized.path }) else { continue }
            preparedFiles.append(PreparedFile(url: standardized, info: nil, isLoading: true, probeError: nil))
            added += 1
            probeFile(at: standardized)
        }
        if added > 0 {
            statusMessage = "已添加 \(added) 个文件"
        }
    }

    func removePreparedFile(_ file: PreparedFile) {
        preparedFiles.removeAll { $0.url.path == file.url.path }
    }

    func clearPreparedFiles() {
        preparedFiles.removeAll()
    }

    private func probeFile(at url: URL) {
        guard let ffprobe = ffprobeURL else {
            updatePrepared(url: url, info: nil, error: "ffprobe 不可用")
            return
        }
        Task { @MainActor [weak self] in
            do {
                let info = try await FFprobeService.probe(ffprobeURL: ffprobe, inputURL: url)
                self?.updatePrepared(url: url, info: info, error: nil)
            } catch {
                self?.updatePrepared(url: url, info: nil, error: error.localizedDescription)
            }
        }
    }

    private func updatePrepared(url: URL, info: MediaInfo?, error: String?) {
        guard let index = preparedFiles.firstIndex(where: { $0.url.path == url.path }) else { return }
        preparedFiles[index].info = info
        preparedFiles[index].probeError = error
        preparedFiles[index].isLoading = false
    }

    private func reprobeUnresolvedFiles() {
        for index in preparedFiles.indices where preparedFiles[index].info == nil {
            preparedFiles[index].isLoading = true
            preparedFiles[index].probeError = nil
            probeFile(at: preparedFiles[index].url)
        }
    }

    func enqueuePreparedFiles() {
        guard let binary = installation?.ffmpegURL, ffmpegReady else {
            alert = AppAlert(title: "尚未找到可用的 FFmpeg", message: "请先在设置里配置 FFmpeg；打包版应自带内置 FFmpeg。")
            return
        }
        guard !preparedFiles.isEmpty else {
            alert = AppAlert(title: "还没有待处理文件", message: "请先在“准备文件”页添加视频或音频文件。")
            return
        }
        if let error = validationIssues.first(where: { $0.severity == .error }) {
            alert = AppAlert(
                title: "当前预设存在错误",
                message: "\(error.message)\n\n请先到“参数面板”修正后再加入队列。"
            )
            return
        }
        var successCount = 0
        var failures: [String] = []
        for file in preparedFiles {
            do {
                try queue.enqueue(
                    inputURL: file.url,
                    preset: preset,
                    binaryURL: binary,
                    mediaDuration: file.info?.duration
                )
                successCount += 1
            } catch {
                failures.append("\(file.url.lastPathComponent)：\((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)")
            }
        }
        if successCount > 0 {
            statusMessage = "已按“\(preset.name)”加入 \(successCount) 个任务"
            sidebarSelection = .queue
        }
        if !failures.isEmpty {
            importReport = ImportReport(
                title: successCount > 0 ? "部分文件未能加入队列" : "加入队列失败",
                lines: failures
            )
        }
    }

    // MARK: - Command preview

    var validationIssues: [PresetIssue] {
        PresetValidator.validate(preset: preset, capabilities: ffmpegReady ? capabilities : nil)
    }

    var commandPreview: CommandPreviewState {
        let issues = validationIssues
        let placeholder = FileManager.default.temporaryDirectory.appendingPathComponent("示例视频.mp4")
        let inputURL = preparedFiles.first?.url ?? placeholder
        let isPlaceholder = preparedFiles.isEmpty

        do {
            let outputURL = try OutputPlanner.outputURL(for: preset, inputURL: inputURL)
            let built = try CommandBuilder.build(preset: preset, inputURL: inputURL, outputURL: outputURL)
            return CommandPreviewState(
                inputURL: inputURL,
                outputURL: outputURL,
                built: built,
                errorText: nil,
                issues: issues,
                isPlaceholderInput: isPlaceholder
            )
        } catch {
            return CommandPreviewState(
                inputURL: inputURL,
                outputURL: nil,
                built: nil,
                errorText: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription,
                issues: issues,
                isPlaceholderInput: isPlaceholder
            )
        }
    }

    // MARK: - Queue integration

    private func syncQueueConfiguration() {
        queue.configuration = QueueConfiguration(
            concurrencyLimit: settings.normalizedConcurrency,
            autoStart: settings.autoStartQueue,
            overwriteExisting: settings.overwriteExisting,
            playSoundOnFinish: settings.playSoundOnFinish
        )
    }

    private func handleTaskFinished(_ task: EncodingTask) {
        guard settings.playSoundOnFinish else { return }
        switch task.status {
        case .completed:
            NSSound(named: NSSound.Name("Glass"))?.play()
            NSApp.requestUserAttention(.informationalRequest)
        case .failed:
            NSSound(named: NSSound.Name("Basso"))?.play()
            NSApp.requestUserAttention(.criticalRequest)
        default:
            break
        }
    }

    // MARK: - Whisper / remote / native modules

    var whisperFilterAvailable: Bool {
        ffmpegReady && capabilities.filters.contains("whisper")
    }

    var whisperCLIURL: URL? {
        WhisperBuilder.whisperCLIURL(customPath: settings.whisperCLIPath)
    }

    func updateWhisperCLIPath(_ path: String) {
        settings.whisperCLIPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func syncRemoteControl() {
        if settings.remoteEnabled {
            remoteServer.start(port: settings.normalizedRemotePort)
        } else {
            remoteServer.stop()
        }
    }

    func handleRemoteRequest(_ request: RemoteRequest, reply: @escaping (String) -> Void) {
        guard ffmpegReady, let binary = installation?.ffmpegURL else {
            reply("ERROR: FFmpeg is not ready")
            return
        }
        switch request {
        case .test:
            reply("OK: FFmpegFreeUI macOS remote control ready")
        case .preset(let inputPath, let presetPath, let inPoint, let outPoint):
            do {
                let inputURL = URL(fileURLWithPath: (inputPath as NSString).expandingTildeInPath).standardizedFileURL
                guard FileManager.default.fileExists(atPath: inputURL.path) else {
                    throw RemoteHandlingError.invalid("输入文件不存在：\(inputPath)")
                }
                var preset = try loadRemotePreset(path: presetPath)
                if let inPoint {
                    guard let seconds = Timecode.parse(inPoint) else {
                        throw RemoteHandlingError.invalid("入点时间格式无效：\(inPoint)")
                    }
                    preset.clip.enabled = true
                    preset.clip.start = Timecode.format(seconds)
                }
                if let outPoint {
                    guard let seconds = Timecode.parse(outPoint) else {
                        throw RemoteHandlingError.invalid("出点时间格式无效：\(outPoint)")
                    }
                    preset.clip.enabled = true
                    preset.clip.end = Timecode.format(seconds)
                }
                if preset.clip.enabled, let start = Timecode.parse(preset.clip.start), let end = Timecode.parse(preset.clip.end), end <= start {
                    throw RemoteHandlingError.invalid("出点必须晚于入点")
                }
                if let issue = PresetValidator.validate(preset: preset, capabilities: capabilities).first(where: { $0.severity == .error }) {
                    throw RemoteHandlingError.invalid(issue.message)
                }
                let id = try queue.enqueue(inputURL: inputURL, preset: preset, binaryURL: binary, mediaDuration: nil)
                statusMessage = "远程任务已加入队列：\(inputURL.lastPathComponent)"
                reply("OK: queued encode task \(id.uuidString)")
            } catch {
                reply("ERROR: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)")
            }
        case .rawFFmpeg(let arguments, let inputPath, let outputPath):
            guard let outputPath else {
                reply("ERROR: raw command has no output path")
                return
            }
            let outputURL = URL(fileURLWithPath: (outputPath as NSString).expandingTildeInPath).standardizedFileURL
            let resolvedInput = inputPath.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath).standardizedFileURL.path } ?? ""
            let step = TaskStep(title: "远程 FFmpeg 命令", arguments: arguments, isNullOutput: false, writesOutput: true)
            let name = "远程任务 · " + (inputPath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? outputURL.lastPathComponent)
            let id = queue.enqueueCustom(
                name: name,
                kind: .remote,
                inputPath: resolvedInput,
                outputPath: outputURL.path,
                presetName: "远程 FFmpeg 命令行",
                steps: [step],
                binaryPath: binary,
                expectedDuration: nil
            )
            statusMessage = "远程任务已加入队列：\(name)"
            reply("OK: queued remote task \(id.uuidString)")
        }
    }

    private func loadRemotePreset(path rawPath: String) throws -> EncodingPreset {
        let url = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath).standardizedFileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw RemoteHandlingError.invalid("预设文件不存在：\(rawPath)")
        }
        let data = try Data(contentsOf: url)
        do {
            var preset = try PresetTransfer.decode(data)
            preset.id = UUID()
            preset.isBuiltin = false
            return preset
        } catch {
            let result = try WindowsPresetImporter.importPreset(data: data, filename: url.deletingPathExtension().lastPathComponent)
            var preset = result.preset
            preset.id = UUID()
            preset.isBuiltin = false
            return preset
        }
    }

    func openSettings() {
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openInDefaultApp(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func copyToPasteboard(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        statusMessage = "已复制到剪贴板"
    }
}


enum RemoteHandlingError: LocalizedError {
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .invalid(let message): message
        }
    }
}
