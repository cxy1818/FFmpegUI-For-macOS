import Foundation
import Observation

public enum LogStream: String, Codable, Sendable {
    case stderr
    case system

    public var displayName: String {
        switch self {
        case .stderr: "FFmpeg"
        case .system: "系统"
        }
    }
}

public struct LogLine: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var date: Date
    public var stream: LogStream
    public var text: String

    public init(id: UUID = UUID(), date: Date = Date(), stream: LogStream, text: String) {
        self.id = id
        self.date = date
        self.stream = stream
        self.text = text
    }

    public var looksLikeError: Bool {
        let lower = text.lowercased()
        return lower.contains("error") || lower.contains("invalid") || lower.contains("failed") || lower.contains("no such file") || lower.contains("unable to")
    }
}

@MainActor
final class TaskRuntime {
    let taskID: UUID
    var process: Process?
    var recovered: Bool
    var pid: Int32
    var stepIndex: Int
    var stdoutHandle: FileHandle?
    var stderrHandle: FileHandle?
    var stdoutOffset: UInt64
    var stderrOffset: UInt64
    var stdoutDecoder = IncrementalLineDecoder()
    var stderrDecoder = IncrementalLineDecoder()
    var parser = FFmpegProgressParser()
    var stopRequested = false
    var stopRequestedAt: Date?
    var stopEscalation = 0
    var loopTask: Task<Void, Never>?
    var baseElapsed: Double = 0
    var stepStartedAt: Date = Date()
    var lastPersist = Date.distantPast
    var finished = false

    init(taskID: UUID, pid: Int32 = 0, stepIndex: Int = 0, recovered: Bool = false, stdoutOffset: UInt64 = 0, stderrOffset: UInt64 = 0) {
        self.taskID = taskID
        self.pid = pid
        self.stepIndex = stepIndex
        self.recovered = recovered
        self.stdoutOffset = stdoutOffset
        self.stderrOffset = stderrOffset
    }
}

@MainActor
@Observable
public final class QueueCoordinator {
    public private(set) var tasks: [EncodingTask] = []
    public private(set) var logsByTask: [UUID: [LogLine]] = [:]
    public private(set) var lastPersistenceError: String?

    public var configuration: QueueConfiguration {
        didSet {
            guard oldValue != configuration else { return }
            if configuration.autoStart {
                schedule()
            }
        }
    }

    @ObservationIgnored public var onTaskFinished: ((EncodingTask) -> Void)?
    @ObservationIgnored private let paths: AppPaths
    @ObservationIgnored private let store: QueueStore
    @ObservationIgnored private let sessionID = UUID()
    @ObservationIgnored private var runtimes: [UUID: TaskRuntime] = [:]
    @ObservationIgnored private var lastSavedAt = Date.distantPast
    @ObservationIgnored private let maxLogLines = 2500

    public init(paths: AppPaths, configuration: QueueConfiguration = QueueConfiguration()) {
        self.paths = paths
        self.store = QueueStore(fileURL: paths.queueFile)
        self.configuration = configuration
        try? paths.ensureDirectories()
        self.tasks = store.load()
        recoverPersistedTasks()
    }

    // MARK: - Public Queue API

    @discardableResult
    public func enqueue(
        inputURL: URL,
        preset: EncodingPreset,
        binaryURL: URL,
        mediaDuration: Double? = nil
    ) throws -> UUID {
        let taskID = UUID()
        let preferred = try OutputPlanner.outputURL(for: preset, inputURL: inputURL)
        let outputURL = OutputPlanner.availableOutputURL(
            preferred: preferred,
            overwrite: configuration.overwriteExisting
        )
        let passDirectory = paths.passLogDirectory(taskID: taskID)
        let built = try CommandBuilder.build(
            preset: preset,
            inputURL: inputURL,
            outputURL: outputURL,
            capabilities: nil,
            passLogDirectory: passDirectory
        )
        let expected = expectedDuration(for: preset.clip, mediaDuration: mediaDuration)
        let task = EncodingTask(
            id: taskID,
            name: inputURL.lastPathComponent,
            inputPath: inputURL.path,
            outputPath: built.outputURL.path,
            presetName: preset.name,
            preset: preset,
            steps: built.steps,
            binaryPath: binaryURL.path,
            expectedDuration: expected,
            kind: .encode
        )
        tasks.append(task)
        persist(force: true)
        if configuration.autoStart { schedule() }
        return taskID
    }

    @discardableResult
    public func enqueueCustom(
        name: String,
        kind: TaskKind,
        inputPath: String,
        outputPath: String,
        presetName: String,
        steps: [TaskStep],
        binaryPath: URL,
        expectedDuration: Double? = nil
    ) -> UUID {
        let task = EncodingTask(
            name: name,
            inputPath: inputPath,
            outputPath: outputPath,
            presetName: presetName,
            steps: steps,
            binaryPath: binaryPath.path,
            expectedDuration: expectedDuration,
            kind: kind
        )
        tasks.append(task)
        persist(force: true)
        if configuration.autoStart { schedule() }
        return task.id
    }

    public func startAll() {
        schedule(force: true)
    }

    public func start(taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        guard tasks[index].status == .queued else { return }
        guard runtimes[taskID] == nil else { return }

        do {
            try paths.ensureDirectories()
            let stdoutURL = paths.stdoutLogURL(taskID: taskID)
            let stderrURL = paths.stderrLogURL(taskID: taskID)
            try Data().write(to: stdoutURL, options: .atomic)
            try Data().write(to: stderrURL, options: .atomic)
            let passLogDirectory = paths.passLogDirectory(taskID: taskID)
            try? FileManager.default.removeItem(at: passLogDirectory)
            try FileManager.default.createDirectory(at: passLogDirectory, withIntermediateDirectories: true)

            var task = tasks[index]
            let now = Date()
            task.status = .running
            task.progress = TaskProgress(stepIndex: 0, stepCount: task.steps.count, progressKnown: task.expectedDuration != nil)
            task.errorMessage = ""
            task.startedAt = now
            task.finishedAt = nil
            task.elapsedSeconds = 0
            task.running = nil
            tasks[index] = task

            let runtime = TaskRuntime(taskID: taskID, stepIndex: 0, recovered: false, stdoutOffset: 0, stderrOffset: 0)
            runtime.baseElapsed = 0
            runtime.stepStartedAt = now
            runtimes[taskID] = runtime

            logsByTask[taskID] = []
            appendSystemLog(taskID: taskID, text: "开始任务：\(task.name)")
            appendSystemLineOnly(taskID: taskID, text: "预设：\(task.presetName)")
            appendSystemLineOnly(taskID: taskID, text: "执行命令：\(task.steps.first?.displayCommand ?? "")")

            try launchStep(taskID: taskID, runtime: runtime, stepIndex: 0)
            startMonitor(taskID: taskID)
            persist(force: true)
        } catch {
            let message = friendlyError(error)
            closeRuntime(taskID: taskID)
            markFinished(taskID: taskID, status: .failed, message: message)
        }
    }

    public func pause(taskID: UUID) {
        guard let task = task(withID: taskID), task.status == .running, let runtime = runtimes[taskID] else { return }
        guard ProcessIdentity.send(SIGSTOP, to: runtime.pid) else { return }
        if let index = tasks.firstIndex(where: { $0.id == taskID }) {
            tasks[index].status = .paused
            appendSystemLog(taskID: taskID, text: "已暂停")
            persist(force: true)
        }
    }

    public func resume(taskID: UUID) {
        guard let task = task(withID: taskID), task.status == .paused, let runtime = runtimes[taskID] else { return }
        guard ProcessIdentity.send(SIGCONT, to: runtime.pid) else { return }
        if let index = tasks.firstIndex(where: { $0.id == taskID }) {
            tasks[index].status = .running
            appendSystemLog(taskID: taskID, text: "继续编码")
            persist(force: true)
        }
    }

    public func stop(taskID: UUID) {
        guard let task = task(withID: taskID), task.status.isActive, let runtime = runtimes[taskID] else { return }
        runtime.stopRequested = true
        runtime.stopRequestedAt = Date()
        runtime.stopEscalation = 0
        if task.status == .paused {
            ProcessIdentity.send(SIGCONT, to: runtime.pid)
            if let index = tasks.firstIndex(where: { $0.id == taskID }) {
                tasks[index].status = .running
            }
        }
        ProcessIdentity.send(SIGINT, to: runtime.pid)
        appendSystemLog(taskID: taskID, text: "正在停止任务（先发送 SIGINT，超时后升级为 SIGTERM / SIGKILL）…")
        persist(force: true)
    }

    public func pauseAll() {
        for task in tasks where task.status == .running { pause(taskID: task.id) }
    }

    public func resumeAll() {
        for task in tasks where task.status == .paused { resume(taskID: task.id) }
    }

    public func stopAll() {
        for task in tasks where task.status.isActive { stop(taskID: task.id) }
    }

    public func reset(taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        guard tasks[index].status.isFinished else { return }
        tasks[index].status = .queued
        tasks[index].progress = TaskProgress(stepIndex: 0, stepCount: tasks[index].steps.count, progressKnown: tasks[index].expectedDuration != nil)
        tasks[index].errorMessage = ""
        tasks[index].startedAt = nil
        tasks[index].finishedAt = nil
        tasks[index].elapsedSeconds = 0
        tasks[index].running = nil
        persist(force: true)
        if configuration.autoStart { schedule() }
    }

    public func retry(taskID: UUID) {
        reset(taskID: taskID)
        start(taskID: taskID)
    }

    public func remove(taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        guard !tasks[index].status.isActive else { return }
        runtimes[taskID]?.loopTask?.cancel()
        runtimes.removeValue(forKey: taskID)
        tasks.remove(at: index)
        logsByTask.removeValue(forKey: taskID)
        try? FileManager.default.removeItem(at: paths.stdoutLogURL(taskID: taskID))
        try? FileManager.default.removeItem(at: paths.stderrLogURL(taskID: taskID))
        try? FileManager.default.removeItem(at: paths.passLogDirectory(taskID: taskID))
        persist(force: true)
    }

    public func clearFinished() {
        let ids = tasks.filter { $0.status.isFinished }.map(\.id)
        for id in ids { remove(taskID: id) }
    }

    public func task(withID id: UUID) -> EncodingTask? {
        tasks.first(where: { $0.id == id })
    }

    public var activeCount: Int {
        tasks.count { $0.status == .running || $0.status == .paused }
    }

    public var runningCount: Int {
        tasks.count { $0.status == .running }
    }

    public var queuedCount: Int {
        tasks.count { $0.status == .queued }
    }

    public var finishedCount: Int {
        tasks.count { $0.status.isFinished }
    }

    public var hasActiveTasks: Bool {
        tasks.contains { $0.status.isActive }
    }

    // MARK: - Scheduling

    private func schedule(force: Bool = false) {
        guard force || configuration.autoStart else { return }
        let limit = configuration.normalizedConcurrency
        var active = tasks.count { $0.status == .running || $0.status == .paused }
        guard active < limit else { return }
        let queued = tasks
            .filter { $0.status == .queued }
            .sorted { $0.createdAt < $1.createdAt }
        for task in queued {
            guard active < limit else { break }
            guard self.task(withID: task.id)?.status == .queued else { continue }
            start(taskID: task.id)
            active = tasks.count { $0.status == .running || $0.status == .paused }
        }
    }

    // MARK: - Step launch

    private func launchStep(taskID: UUID, runtime: TaskRuntime, stepIndex: Int) throws {
        guard let taskIndex = tasks.firstIndex(where: { $0.id == taskID }) else {
            throw QueueInternalError.taskMissing
        }
        let task = tasks[taskIndex]
        guard task.steps.indices.contains(stepIndex) else {
            throw QueueInternalError.stepMissing
        }
        let step = task.steps[stepIndex]
        let outputURL = URL(fileURLWithPath: task.outputPath)
        try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: paths.passLogDirectory(taskID: taskID), withIntermediateDirectories: true)

        let stdoutURL = paths.stdoutLogURL(taskID: taskID)
        let stderrURL = paths.stderrLogURL(taskID: taskID)
        if !FileManager.default.fileExists(atPath: stdoutURL.path) { FileManager.default.createFile(atPath: stdoutURL.path, contents: nil) }
        if !FileManager.default.fileExists(atPath: stderrURL.path) { FileManager.default.createFile(atPath: stderrURL.path, contents: nil) }

        let stdoutWrite = try FileHandle(forWritingTo: stdoutURL)
        try stdoutWrite.seekToEnd()
        let stdoutStartRow = try stdoutWrite.offset()
        let stderrWrite = try FileHandle(forWritingTo: stderrURL)
        try stderrWrite.seekToEnd()
        let stderrStartRow = try stderrWrite.offset()

        let process = Process()
        let stepExecutablePath = step.executablePath ?? task.binaryPath
        process.executableURL = URL(fileURLWithPath: stepExecutablePath)
        process.arguments = step.arguments
        process.currentDirectoryURL = outputURL.deletingLastPathComponent()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdoutWrite
        process.standardError = stderrWrite

        do {
            try process.run()
        } catch {
            try? stdoutWrite.close()
            try? stderrWrite.close()
            throw error
        }
        try? stdoutWrite.close()
        try? stderrWrite.close()

        runtime.stdoutHandle?.closeFile()
        runtime.stderrHandle?.closeFile()
        runtime.process = process
        runtime.pid = process.processIdentifier
        runtime.recovered = false
        runtime.stepIndex = stepIndex
        runtime.parser = FFmpegProgressParser()
        runtime.stdoutDecoder = IncrementalLineDecoder()
        runtime.stderrDecoder = IncrementalLineDecoder()
        runtime.stdoutOffset = stdoutStartRow
        runtime.stderrOffset = stderrStartRow
        runtime.stdoutHandle = try? FileHandle(forReadingFrom: stdoutURL)
        runtime.stderrHandle = try? FileHandle(forReadingFrom: stderrURL)
        if stepIndex > 0 {
            runtime.stepStartedAt = Date()
        }

        let pid = process.processIdentifier
        let startTime = ProcessIdentity.startTimeMicroseconds(pid: pid)
        let record = RunningRecord(
            pid: pid,
            stepIndex: stepIndex,
            binaryPath: stepExecutablePath,
            processStartTime: startTime,
            stdoutStepOffset: stdoutStartRow,
            sessionID: sessionID,
            startedAt: task.startedAt ?? Date()
        )
        var updated = tasks[taskIndex]
        updated.running = record
        updated.status = .running
        updated.progress.stepIndex = stepIndex
        updated.progress.stepCount = task.steps.count
        updated.progress.stepFraction = 0
        updated.progress.fraction = Double(stepIndex) / Double(max(task.steps.count, 1))
        tasks[taskIndex] = updated
        persist(force: true)
    }

    // MARK: - Monitor

    private func startMonitor(taskID: UUID) {
        guard let runtime = runtimes[taskID] else { return }
        runtime.loopTask = Task { @MainActor [weak self] in
            await self?.monitorLoop(taskID: taskID)
        }
    }

    private func monitorLoop(taskID: UUID) async {
        while !Task.isCancelled {
            guard let runtime = runtimes[taskID] else { return }
            pollRuntime(runtime)

            var exited = false
            var recoveredExit = false
            if let process = runtime.process {
                if !process.isRunning {
                    exited = true
                }
            } else {
                if let task = task(withID: taskID), let record = task.running {
                    if !ProcessIdentity.matches(record: record) {
                        exited = true
                        recoveredExit = true
                    }
                } else {
                    exited = true
                    recoveredExit = true
                }
            }

            if exited {
                let shouldKeepMonitoring = await handleStepExit(taskID: taskID, recoveredExit: recoveredExit)
                if shouldKeepMonitoring { continue }
                return
            }

            if runtime.stopRequested, let requestedAt = runtime.stopRequestedAt {
                let elapsed = Date().timeIntervalSince(requestedAt)
                if elapsed > 4, runtime.stopEscalation < 2 {
                    ProcessIdentity.send(SIGKILL, to: runtime.pid)
                    runtime.stopEscalation = 2
                } else if elapsed > 2, runtime.stopEscalation < 1 {
                    ProcessIdentity.send(SIGTERM, to: runtime.pid)
                    runtime.stopEscalation = 1
                }
            }

            if let index = tasks.firstIndex(where: { $0.id == taskID }) {
                tasks[index].elapsedSeconds = runtime.baseElapsed + Date().timeIntervalSince(runtime.stepStartedAt)
            }
            if Date().timeIntervalSince(runtime.lastPersist) >= 2 {
                runtime.lastPersist = Date()
                persist(force: true)
            }

            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    private func pollRuntime(_ runtime: TaskRuntime) {
        let taskID = runtime.taskID
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }

        let stdoutData = readAppendedData(from: runtime.stdoutHandle, offset: &runtime.stdoutOffset)
        if !stdoutData.isEmpty {
            for line in runtime.stdoutDecoder.append(stdoutData) {
                if let snapshot = runtime.parser.consume(line: line) {
                    applyProgress(snapshot, taskIndex: index, runtime: runtime)
                }
            }
        }

        let stderrData = readAppendedData(from: runtime.stderrHandle, offset: &runtime.stderrOffset)
        if !stderrData.isEmpty {
            let lines = runtime.stderrDecoder.append(stderrData)
            if !lines.isEmpty {
                appendFFmpegLogs(taskID: taskID, lines: lines)
            }
        }
    }

    private func applyProgress(_ snapshot: FFmpegProgress, taskIndex: Int, runtime: TaskRuntime) {
        var task = tasks[taskIndex]
        task.progress.frame = snapshot.frame
        task.progress.fps = snapshot.fps
        task.progress.bitrate = snapshot.bitrate
        task.progress.speed = snapshot.speed
        task.progress.totalSize = snapshot.totalSize
        task.progress.outTime = snapshot.outTime
        task.progress.progressKnown = true

        if let outTime = snapshot.outTime, let duration = task.expectedDuration, duration > 0 {
            let stepFraction = min(max(outTime / duration, 0), 1)
            task.progress.stepFraction = stepFraction
            if let speed = snapshot.speed, speed > 0 {
                task.progress.etaSeconds = max(duration - outTime, 0) / speed
            } else {
                task.progress.etaSeconds = nil
            }
        } else {
            task.progress.stepFraction = 0
            task.progress.etaSeconds = nil
        }
        task.progress.fraction = task.progress.overallFraction
        tasks[taskIndex] = task
    }

    /// Returns true when a follow-up step was launched and this runtime needs monitoring to continue.
    private func handleStepExit(taskID: UUID, recoveredExit: Bool) async -> Bool {
        guard let runtime = runtimes[taskID], let index = tasks.firstIndex(where: { $0.id == taskID }) else { return false }
        // One final drain after exit to capture the last stderr lines and progress=end.
        pollRuntime(runtime)
        if let tail = runtime.stdoutDecoder.flush(), !tail.isEmpty, let snapshot = runtime.parser.consume(line: tail) {
            applyProgress(snapshot, taskIndex: index, runtime: runtime)
        }
        if let tail = runtime.stderrDecoder.flush(), !tail.isEmpty {
            appendFFmpegLogs(taskID: taskID, lines: [tail])
        }

        let task = tasks[index]
        let stepIndex = runtime.stepIndex
        guard task.steps.indices.contains(stepIndex) else {
            finish(taskID: taskID, status: .failed, message: "任务步骤数据不完整。", runtime: runtime)
            return false
        }
        let step = task.steps[stepIndex]

        if runtime.stopRequested {
            finish(taskID: taskID, status: .stopped, message: "", runtime: runtime)
            return false
        }

        let succeeded: Bool
        if recoveredExit {
            succeeded = runtime.parser.sawEnd
        } else if let process = runtime.process {
            succeeded = process.terminationStatus == 0
        } else {
            succeeded = runtime.parser.sawEnd
        }

        if succeeded {
            if stepIndex + 1 < task.steps.count {
                runtime.baseElapsed += Date().timeIntervalSince(runtime.stepStartedAt)
                runtime.stepStartedAt = Date()
                appendSystemLog(taskID: taskID, text: "进入下一阶段：\(task.steps[stepIndex + 1].title)")
                do {
                    try launchStep(taskID: taskID, runtime: runtime, stepIndex: stepIndex + 1)
                } catch {
                    finish(taskID: taskID, status: .failed, message: friendlyError(error), runtime: runtime)
                    return false
                }
                if let updatedIndex = tasks.firstIndex(where: { $0.id == taskID }) {
                    tasks[updatedIndex].progress.stepFraction = 0
                    tasks[updatedIndex].progress.etaSeconds = nil
                    tasks[updatedIndex].elapsedSeconds = runtime.baseElapsed
                }
                persist(force: true)
                return true
            }

            let outputExists: Bool
            if step.isNullOutput || !step.writesOutput {
                outputExists = true
            } else {
                outputExists = FileManager.default.fileExists(atPath: task.outputPath)
            }
            if outputExists {
                if let updatedIndex = tasks.firstIndex(where: { $0.id == taskID }) {
                    tasks[updatedIndex].progress.stepFraction = 1
                    tasks[updatedIndex].progress.etaSeconds = 0
                    tasks[updatedIndex].progress.fraction = 1
                }
                finish(taskID: taskID, status: .completed, message: "", runtime: runtime)
                return false
            } else {
                finish(taskID: taskID, status: .failed, message: "FFmpeg 报告成功，但没有找到输出文件：\(task.outputPath)", runtime: runtime)
                return false
            }
        } else {
            let message: String
            if recoveredExit {
                message = "FFmpeg 进程已退出，但未检测到正常结束标记。任务可能被中断或异常终止。"
            } else if let process = runtime.process {
                message = summarizeFailure(taskID: taskID, exitCode: process.terminationStatus)
            } else {
                message = "FFmpeg 异常退出。"
            }
            finish(taskID: taskID, status: .failed, message: message, runtime: runtime)
            return false
        }
    }

    private func finish(taskID: UUID, status: TaskStatus, message: String, runtime: TaskRuntime?) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else {
            closeRuntime(taskID: taskID)
            return
        }
        let now = Date()
        if let runtime {
            tasks[index].elapsedSeconds = runtime.baseElapsed + now.timeIntervalSince(runtime.stepStartedAt)
        }
        tasks[index].status = status
        tasks[index].finishedAt = now
        tasks[index].errorMessage = message
        tasks[index].running = nil
        if status == .completed {
            tasks[index].progress.fraction = 1
            tasks[index].progress.etaSeconds = 0
            tasks[index].progress.progressKnown = true
        }
        closeRuntime(taskID: taskID)
        switch status {
        case .completed:
            appendSystemLog(taskID: taskID, text: "任务完成")
        case .stopped:
            appendSystemLog(taskID: taskID, text: "任务已停止，未完成的输出文件已保留。")
        case .failed:
            appendSystemLog(taskID: taskID, text: "任务失败：\(message)")
        default:
            break
        }
        persist(force: true)
        let finishedTask = tasks[index]
        onTaskFinished?(finishedTask)
        if configuration.autoStart {
            schedule()
        }
    }

    private func markFinished(taskID: UUID, status: TaskStatus, message: String) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].status = status
        tasks[index].finishedAt = Date()
        tasks[index].errorMessage = message
        tasks[index].running = nil
        closeRuntime(taskID: taskID)
        appendSystemLog(taskID: taskID, text: "任务失败：\(message)")
        persist(force: true)
        onTaskFinished?(tasks[index])
    }

    private func closeRuntime(taskID: UUID) {
        if let runtime = runtimes.removeValue(forKey: taskID) {
            runtime.finished = true
            runtime.loopTask?.cancel()
            runtime.stdoutHandle?.closeFile()
            runtime.stderrHandle?.closeFile()
            runtime.stdoutHandle = nil
            runtime.stderrHandle = nil
            runtime.process = nil
        }
    }

    // MARK: - Recovery

    private func recoverPersistedTasks() {
        var changed = false
        for index in tasks.indices {
            let task = tasks[index]
            guard task.status.isActive else { continue }
            guard let record = task.running else {
                tasks[index].status = .failed
                tasks[index].finishedAt = Date()
                tasks[index].errorMessage = "应用上次退出时任务没有保存运行记录，已标记为失败；可重置后重试。"
                changed = true
                continue
            }

            let stdoutURL = paths.stdoutLogURL(taskID: task.id)
            let stderrURL = paths.stderrLogURL(taskID: task.id)

            if ProcessIdentity.matches(record: record) {
                let runtime = TaskRuntime(
                    taskID: task.id,
                    pid: record.pid,
                    stepIndex: record.stepIndex,
                    recovered: true,
                    stdoutOffset: record.stdoutStepOffset,
                    stderrOffset: 0
                )
                runtime.baseElapsed = task.elapsedSeconds
                runtime.stepStartedAt = Date()
                if task.status == .paused {
                    // Keep status paused; the process remains stopped until the user resumes it.
                }
                runtime.stdoutHandle = try? FileHandle(forReadingFrom: stdoutURL)
                runtime.stderrHandle = try? FileHandle(forReadingFrom: stderrURL)

                // Preload existing FFmpeg diagnostics into the in-memory log view.
                let stderrData = (try? Data(contentsOf: stderrURL)) ?? Data()
                var decoder = IncrementalLineDecoder()
                var lines = decoder.append(stderrData)
                if let tail = decoder.flush(), !tail.isEmpty { lines.append(tail) }
                let capped = Array(lines.suffix(1500))
                var entries = capped.map { LogLine(stream: .stderr, text: $0) }
                entries.append(LogLine(stream: .system, text: "已重新连接到仍在运行的 FFmpeg 进程（PID \(record.pid)）"))
                logsByTask[task.id] = entries
                runtime.stderrOffset = UInt64(stderrData.count)

                runtimes[task.id] = runtime
                startMonitor(taskID: task.id)
            } else {
                // Process is gone. Decide whether it completed cleanly before the app returned.
                let stdoutData = (try? Data(contentsOf: stdoutURL)) ?? Data()
                let tailData: Data
                if record.stdoutStepOffset <= UInt64(stdoutData.count) {
                    tailData = stdoutData.subdata(in: Int(record.stdoutStepOffset)..<stdoutData.count)
                } else {
                    tailData = Data()
                }
                var decoder = IncrementalLineDecoder()
                var parser = FFmpegProgressParser()
                for line in decoder.append(tailData) {
                    _ = parser.consume(line: line)
                }
                if let tail = decoder.flush(), !tail.isEmpty {
                    _ = parser.consume(line: tail)
                }
                let isLastStep = record.stepIndex == task.steps.count - 1
                let stepWritesOutput = task.steps.indices.contains(record.stepIndex) ? task.steps[record.stepIndex].writesOutput : true
                let outputExists = !stepWritesOutput || FileManager.default.fileExists(atPath: task.outputPath)

                if isLastStep && parser.sawEnd && outputExists {
                    tasks[index].status = .completed
                    tasks[index].finishedAt = Date()
                    tasks[index].running = nil
                    tasks[index].progress.fraction = 1
                    tasks[index].progress.stepFraction = 1
                    tasks[index].errorMessage = ""
                    logsByTask[task.id] = [LogLine(stream: .system, text: "应用重启后确认：任务在后台已正常完成。")]
                } else {
                    tasks[index].status = .failed
                    tasks[index].finishedAt = Date()
                    tasks[index].running = nil
                    tasks[index].errorMessage = "应用退出后 FFmpeg 进程已结束，任务未正常完成；可重置后重试。"
                    logsByTask[task.id] = [LogLine(stream: .system, text: tasks[index].errorMessage)]
                }
                changed = true
            }
        }
        if changed { persist(force: true) }
    }

    // MARK: - File helpers

    private func readAppendedData(from handle: FileHandle?, offset: inout UInt64) -> Data {
        guard let handle else { return Data() }
        do {
            let end = try handle.seekToEnd()
            if end < offset { offset = 0 }
            guard end > offset else {
                return Data()
            }
            try handle.seek(toOffset: offset)
            let length = Int(end - offset)
            guard let data = try handle.read(upToCount: length), !data.isEmpty else { return Data() }
            offset += UInt64(data.count)
            return data
        } catch {
            return Data()
        }
    }

    private func appendFFmpegLogs(taskID: UUID, lines: [String]) {
        guard !lines.isEmpty else { return }
        var current = logsByTask[taskID] ?? []
        let now = Date()
        for line in lines {
            let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            current.append(LogLine(date: now, stream: .stderr, text: text))
        }
        if current.count > maxLogLines {
            current.removeFirst(current.count - maxLogLines)
        }
        logsByTask[taskID] = current
    }

    private func appendSystemLog(taskID: UUID, text: String) {
        var current = logsByTask[taskID] ?? []
        current.append(LogLine(stream: .system, text: text))
        if current.count > maxLogLines {
            current.removeFirst(current.count - maxLogLines)
        }
        logsByTask[taskID] = current
    }

    private func appendSystemLineOnly(taskID: UUID, text: String) {
        appendSystemLog(taskID: taskID, text: text)
    }

    // MARK: - Persistence and helpers

    private func persist(force: Bool) {
        let now = Date()
        if !force, now.timeIntervalSince(lastSavedAt) < 2 { return }
        lastSavedAt = now
        do {
            try store.save(tasks)
            lastPersistenceError = nil
        } catch {
            lastPersistenceError = error.localizedDescription
        }
    }

    private func expectedDuration(for clip: ClipSettings, mediaDuration: Double?) -> Double? {
        guard clip.enabled else { return mediaDuration }
        let start = Timecode.parse(clip.start) ?? 0
        let endText = clip.end.trimmingCharacters(in: .whitespacesAndNewlines)
        if let end = Timecode.parse(endText), end > start {
            return end - start
        }
        if let mediaDuration, mediaDuration > start {
            return mediaDuration - start
        }
        return nil
    }

    private func summarizeFailure(taskID: UUID, exitCode: Int32) -> String {
        let recent = (logsByTask[taskID] ?? [])
            .filter { $0.stream == .stderr && !$0.text.isEmpty }
            .suffix(8)
            .map(\.text)
            .joined(separator: "\n")
        if recent.isEmpty {
            return "FFmpeg 退出码 \(exitCode)"
        }
        return "FFmpeg 退出码 \(exitCode)：\n" + recent
    }

    private func friendlyError(_ error: Error) -> String {
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return description
        }
        return error.localizedDescription
    }
}

enum QueueInternalError: LocalizedError {
    case taskMissing
    case stepMissing

    var errorDescription: String? {
        switch self {
        case .taskMissing: "找不到队列任务"
        case .stepMissing: "找不到编码步骤"
        }
    }
}
