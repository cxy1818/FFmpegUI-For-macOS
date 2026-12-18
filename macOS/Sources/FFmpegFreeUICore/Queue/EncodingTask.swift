import Foundation

public enum TaskStatus: String, Codable, CaseIterable, Sendable {
    case queued
    case running
    case paused
    case completed
    case stopped
    case failed

    public var displayName: String {
        switch self {
        case .queued: "等待中"
        case .running: "编码中"
        case .paused: "已暂停"
        case .completed: "已完成"
        case .stopped: "已停止"
        case .failed: "失败"
        }
    }

    public var isActive: Bool {
        self == .running || self == .paused
    }

    public var isFinished: Bool {
        self == .completed || self == .stopped || self == .failed
    }
}

public struct TaskProgress: Codable, Hashable, Sendable {
    public var fraction: Double = 0
    public var stepIndex: Int = 0
    public var stepCount: Int = 1
    public var stepFraction: Double = 0
    public var frame: Int?
    public var fps: Double?
    public var bitrate: String?
    public var speed: Double?
    public var outTime: Double?
    public var etaSeconds: Double?
    public var totalSize: Int64?
    public var progressKnown: Bool = false

    public init() {}

    public init(stepIndex: Int, stepCount: Int, progressKnown: Bool = false) {
        self.fraction = stepCount > 0 ? Double(stepIndex) / Double(stepCount) : 0
        self.stepIndex = stepIndex
        self.stepCount = max(stepCount, 1)
        self.progressKnown = progressKnown
    }

    public var overallFraction: Double {
        guard stepCount > 0 else { return 0 }
        let clampedStep = min(max(stepFraction, 0), 1)
        return min(max((Double(stepIndex) + clampedStep) / Double(stepCount), 0), 1)
    }
}

public struct RunningRecord: Codable, Hashable, Sendable {
    public var pid: Int32
    public var stepIndex: Int
    public var binaryPath: String
    public var processStartTime: UInt64?
    public var stdoutStepOffset: UInt64
    public var sessionID: UUID
    public var startedAt: Date

    public init(
        pid: Int32,
        stepIndex: Int,
        binaryPath: String,
        processStartTime: UInt64?,
        stdoutStepOffset: UInt64,
        sessionID: UUID,
        startedAt: Date
    ) {
        self.pid = pid
        self.stepIndex = stepIndex
        self.binaryPath = binaryPath
        self.processStartTime = processStartTime
        self.stdoutStepOffset = stdoutStepOffset
        self.sessionID = sessionID
        self.startedAt = startedAt
    }
}

public struct EncodingTask: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var inputPath: String
    public var outputPath: String
    public var presetName: String
    public var preset: EncodingPreset?
    public var steps: [TaskStep]
    public var binaryPath: String
    public var status: TaskStatus
    public var progress: TaskProgress
    public var errorMessage: String
    public var createdAt: Date
    public var startedAt: Date?
    public var finishedAt: Date?
    public var elapsedSeconds: Double
    public var expectedDuration: Double?
    public var running: RunningRecord?
    public var kind: TaskKind

    public init(
        id: UUID = UUID(),
        name: String,
        inputPath: String,
        outputPath: String,
        presetName: String,
        preset: EncodingPreset? = nil,
        steps: [TaskStep],
        binaryPath: String,
        status: TaskStatus = .queued,
        progress: TaskProgress = .init(),
        errorMessage: String = "",
        createdAt: Date = Date(),
        startedAt: Date? = nil,
        finishedAt: Date? = nil,
        elapsedSeconds: Double = 0,
        expectedDuration: Double? = nil,
        running: RunningRecord? = nil,
        kind: TaskKind = .encode
    ) {
        self.id = id
        self.name = name
        self.inputPath = inputPath
        self.outputPath = outputPath
        self.presetName = presetName
        self.preset = preset
        self.steps = steps
        self.binaryPath = binaryPath
        self.status = status
        self.progress = progress
        self.errorMessage = errorMessage
        self.createdAt = createdAt
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.elapsedSeconds = elapsedSeconds
        self.expectedDuration = expectedDuration
        self.running = running
        self.kind = kind
    }

    public var canRemove: Bool { !status.isActive }
    public var canReset: Bool { status.isFinished }

    public var summarySubtitle: String {
        if status == .failed, !errorMessage.isEmpty { return errorMessage }
        return "\(presetName) · \(URL(fileURLWithPath: inputPath).lastPathComponent)"
    }

    public var currentStepTitle: String {
        guard steps.indices.contains(progress.stepIndex) else { return steps.first?.title ?? "" }
        return steps[progress.stepIndex].title
    }

    public var speedText: String {
        guard let speed = progress.speed, speed > 0 else { return "--" }
        return String(format: "%.2fx", speed)
    }

    public var etaText: String {
        if status == .completed { return "00:00" }
        guard let eta = progress.etaSeconds, eta.isFinite, eta >= 0 else { return "--:--" }
        return Timecode.compact(eta)
    }
}

public enum TaskKind: String, Codable, Sendable {
    case encode
    case merge
    case mux
    case extract
    case plugin
    case remote
    case whisper

    public var displayName: String {
        switch self {
        case .encode: "编码"
        case .merge: "合并"
        case .mux: "混流"
        case .extract: "抽流"
        case .plugin: "插件"
        case .remote: "远程"
        case .whisper: "字幕"
        }
    }
}

public struct QueueSnapshot: Codable, Sendable {
    public var schema: Int
    public var tasks: [EncodingTask]

    public init(schema: Int = 1, tasks: [EncodingTask]) {
        self.schema = schema
        self.tasks = tasks
    }
}

public final class QueueStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() -> [EncodingTask] {
        guard let snapshot = try? AtomicJSON.read(QueueSnapshot.self, from: fileURL) else {
            return []
        }
        return snapshot.tasks
    }

    public func save(_ tasks: [EncodingTask]) throws {
        try AtomicJSON.write(QueueSnapshot(tasks: tasks), to: fileURL)
    }
}

public struct QueueConfiguration: Hashable, Sendable {
    public var concurrencyLimit: Int = 2
    public var autoStart: Bool = false
    public var overwriteExisting: Bool = false
    public var playSoundOnFinish: Bool = true

    public init(concurrencyLimit: Int = 2, autoStart: Bool = false, overwriteExisting: Bool = false, playSoundOnFinish: Bool = true) {
        self.concurrencyLimit = concurrencyLimit
        self.autoStart = autoStart
        self.overwriteExisting = overwriteExisting
        self.playSoundOnFinish = playSoundOnFinish
    }

    public var normalizedConcurrency: Int { min(max(concurrencyLimit, 1), 8) }
}
