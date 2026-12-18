import XCTest
@testable import FFmpegFreeUICore

@MainActor
final class QueueCoordinatorTests: XCTestCase {
    private var temporaryDirectories: [URL] = []

    override func tearDown() async throws {
        for directory in temporaryDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        temporaryDirectories.removeAll()
        try await super.tearDown()
    }

    // MARK: - Helpers

    private func makeTemporaryDirectory(_ name: String = "queue") throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ffmpegfreeui-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        temporaryDirectories.append(directory)
        return directory
    }

    private func makePaths() throws -> AppPaths {
        let paths = AppPaths(baseDirectory: try makeTemporaryDirectory("paths"))
        try paths.ensureDirectories()
        return paths
    }

    private func makeExecutableScript(_ name: String, _ content: String, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try content.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    private func makeInput(in directory: URL, name: String = "input.mp4") throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data("fake media".utf8).write(to: url)
        return url
    }

    private static let successfulScript = """
    #!/bin/sh
    for last do :; done
    case "$last" in
      /dev/null|"") ;;
      *) printf 'fake-output' > "$last" ;;
    esac
    i=0
    while [ $i -lt 4 ]; do
      us=$(( (i + 1) * 1000000 ))
      if [ $us -gt 5000000 ]; then us=5000000; fi
      printf 'frame=%s\\nfps=30.0\\nbitrate=2000.0kbits/s\\ntotal_size=1000\\nout_time_us=%s\\nspeed=2.0x\\nprogress=continue\\n' "$i" "$us"
      i=$((i + 1))
      sleep 0.12
    done
    printf 'diagnostic line from fake ffmpeg\\n' >&2
    printf 'frame=10\\nfps=30.0\\nbitrate=2000.0kbits/s\\ntotal_size=5000\\nout_time_us=5000000\\nspeed=2.0x\\nprogress=end\\n'
    exit 0
    """

    private static let slowScript = """
    #!/bin/sh
    for last do :; done
    case "$last" in
      /dev/null|"") ;;
      *) printf 'fake-output' > "$last" ;;
    esac
    i=0
    while [ $i -lt 14 ]; do
      us=$(( (i + 1) * 400000 ))
      if [ $us -gt 5000000 ]; then us=5000000; fi
      printf 'frame=%s\\nfps=30.0\\nbitrate=2000.0kbits/s\\ntotal_size=1000\\nout_time_us=%s\\nspeed=2.0x\\nprogress=continue\\n' "$i" "$us"
      i=$((i + 1))
      sleep 0.15
    done
    printf 'frame=40\\nfps=30.0\\nbitrate=2000.0kbits/s\\ntotal_size=5000\\nout_time_us=5000000\\nspeed=2.0x\\nprogress=end\\n'
    exit 0
    """

    private static let blockingScript = """
    #!/bin/sh
    trap 'exit 130' INT TERM
    printf 'frame=1\\nfps=30.0\\nbitrate=1000.0kbits/s\\ntotal_size=100\\nout_time_us=500000\\nspeed=1.0x\\nprogress=continue\\n'
    sleep 30 &
    wait $!
    """

    private static let reattachScript = """
    #!/bin/sh
    for last do :; done
    printf 'frame=1\\nfps=30.0\\nbitrate=1000.0kbits/s\\ntotal_size=100\\nout_time_us=1000000\\nspeed=2.0x\\nprogress=continue\\n'
    sleep 0.5
    printf 'frame=2\\nfps=30.0\\nbitrate=1000.0kbits/s\\ntotal_size=200\\nout_time_us=3000000\\nspeed=2.0x\\nprogress=continue\\n'
    sleep 0.3
    case "$last" in
      /dev/null|"") ;;
      *) printf 'fake-output' > "$last" ;;
    esac
    printf 'frame=4\\nfps=30.0\\nbitrate=1000.0kbits/s\\ntotal_size=500\\nout_time_us=5000000\\nspeed=2.0x\\nprogress=end\\n'
    exit 0
    """

    private func waitUntil(timeout: TimeInterval = 8, _ condition: @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    // MARK: - Tests

    func testEnqueueStartAndComplete() async throws {
        let paths = try makePaths()
        let work = try makeTemporaryDirectory("work")
        let binary = try makeExecutableScript("ffmpeg", Self.successfulScript, in: work)
        let input = try makeInput(in: work)
        let queue = QueueCoordinator(paths: paths)
        var finishedStatus: TaskStatus?
        queue.onTaskFinished = { finishedStatus = $0.status }

        let taskID = try queue.enqueue(inputURL: input, preset: BuiltinPresets.hevcHardware, binaryURL: binary, mediaDuration: 5)
        XCTAssertEqual(queue.tasks.count, 1)
        XCTAssertEqual(queue.tasks[0].status, .queued)
        XCTAssertEqual(queue.queuedCount, 1)
        let outputPath = queue.tasks[0].outputPath
        XCTAssertFalse(FileManager.default.fileExists(atPath: outputPath))

        queue.start(taskID: taskID)
        let finished = await waitUntil { queue.tasks.first?.status.isFinished == true }
        XCTAssertTrue(finished, "task did not finish in time: \(String(describing: queue.tasks.first))")

        let task = try XCTUnwrap(queue.tasks.first)
        XCTAssertEqual(task.status, .completed)
        XCTAssertEqual(finishedStatus, .completed)
        XCTAssertEqual(task.progress.fraction, 1, accuracy: 0.0001)
        XCTAssertEqual(task.progress.frame, 10)
        XCTAssertEqual(task.errorMessage, "")
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputPath))
        XCTAssertEqual(queue.runningCount, 0)
        XCTAssertTrue(queue.logsByTask[taskID]?.contains { $0.text.contains("任务完成") } == true)
        XCTAssertTrue(queue.logsByTask[taskID]?.contains { $0.stream == .stderr } == true)
        XCTAssertNil(queue.lastPersistenceError)

        // Persisted snapshot reflects the completed task.
        let reloaded = QueueStore(fileURL: paths.queueFile).load()
        XCTAssertEqual(reloaded.first?.status, .completed)
        XCTAssertEqual(reloaded.first?.outputPath, outputPath)
    }

    func testTwoPassRunsBothSteps() async throws {
        let paths = try makePaths()
        let work = try makeTemporaryDirectory("twopass")
        let binary = try makeExecutableScript("ffmpeg", Self.successfulScript, in: work)
        let input = try makeInput(in: work)
        var preset = BuiltinPresets.x265Quality
        preset.video.rateControl = .bitrate
        preset.video.bitrate = "6M"
        preset.video.twoPass = true

        let queue = QueueCoordinator(paths: paths)
        let taskID = try queue.enqueue(inputURL: input, preset: preset, binaryURL: binary, mediaDuration: 5)
        XCTAssertEqual(queue.tasks[0].steps.count, 2)
        queue.start(taskID: taskID)
        let finished = await waitUntil(timeout: 12) { queue.tasks.first?.status.isFinished == true }
        XCTAssertTrue(finished)
        XCTAssertEqual(queue.tasks.first?.status, .completed)
        XCTAssertEqual(queue.tasks.first?.progress.stepIndex, 1)
        XCTAssertEqual(queue.tasks.first?.progress.fraction, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: queue.tasks[0].outputPath))
        let logs = queue.logsByTask[taskID] ?? []
        XCTAssertTrue(logs.contains { $0.text.contains("进入下一阶段") })
    }

    func testPauseAndResume() async throws {
        let paths = try makePaths()
        let work = try makeTemporaryDirectory("pause")
        let binary = try makeExecutableScript("ffmpeg", Self.slowScript, in: work)
        let input = try makeInput(in: work)
        let queue = QueueCoordinator(paths: paths)
        let taskID = try queue.enqueue(inputURL: input, preset: BuiltinPresets.hevcHardware, binaryURL: binary, mediaDuration: 5)

        queue.start(taskID: taskID)
        let becameRunning = await waitUntil { queue.tasks.first?.status == .running && (queue.tasks.first?.progress.fraction ?? 0) > 0 }
        XCTAssertTrue(becameRunning)
        queue.pause(taskID: taskID)
        XCTAssertEqual(queue.tasks.first?.status, .paused)
        try await Task.sleep(for: .milliseconds(250))
        let pausedFraction = queue.tasks.first?.progress.fraction ?? 0
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(queue.tasks.first?.progress.fraction ?? -1, pausedFraction, accuracy: 0.0001, "progress should not advance while paused")
        XCTAssertEqual(queue.tasks.first?.status, .paused)

        queue.resume(taskID: taskID)
        XCTAssertEqual(queue.tasks.first?.status, .running)
        let finished = await waitUntil(timeout: 10) { queue.tasks.first?.status.isFinished == true }
        XCTAssertTrue(finished)
        XCTAssertEqual(queue.tasks.first?.status, .completed)
    }

    func testStopEscalatesAndFinishesStopped() async throws {
        let paths = try makePaths()
        let work = try makeTemporaryDirectory("stop")
        let binary = try makeExecutableScript("ffmpeg", Self.blockingScript, in: work)
        let input = try makeInput(in: work)
        let queue = QueueCoordinator(paths: paths)
        let taskID = try queue.enqueue(inputURL: input, preset: BuiltinPresets.hevcHardware, binaryURL: binary, mediaDuration: 5)

        queue.start(taskID: taskID)
        let running = await waitUntil { queue.tasks.first?.progress.progressKnown == true }
        XCTAssertTrue(running)
        queue.stop(taskID: taskID)
        let stopped = await waitUntil(timeout: 8) { queue.tasks.first?.status == .stopped }
        XCTAssertTrue(stopped, "expected stopped, got \(String(describing: queue.tasks.first?.status))")
        XCTAssertNotNil(queue.tasks.first?.finishedAt)
        XCTAssertEqual(queue.runningCount, 0)
        XCTAssertTrue(queue.logsByTask[taskID]?.contains { $0.text.contains("任务已停止") } == true)
    }

    func testAutoStartRespectsConcurrency() async throws {
        let paths = try makePaths()
        let work = try makeTemporaryDirectory("autostart")
        let binary = try makeExecutableScript("ffmpeg", Self.successfulScript, in: work)
        let queue = QueueCoordinator(paths: paths, configuration: QueueConfiguration(concurrencyLimit: 1, autoStart: true))

        for index in 0..<3 {
            let input = try makeInput(in: work, name: "input\(index).mp4")
            _ = try queue.enqueue(inputURL: input, preset: BuiltinPresets.hevcHardware, binaryURL: binary, mediaDuration: 5)
        }
        XCTAssertEqual(queue.tasks.count, 3)
        XCTAssertEqual(queue.runningCount, 1)
        XCTAssertEqual(queue.tasks.count { $0.status == .running }, 1)
        XCTAssertEqual(queue.tasks.count { $0.status == .queued }, 2)

        let allFinished = await waitUntil(timeout: 15) { queue.tasks.allSatisfy { $0.status == .completed } }
        XCTAssertTrue(allFinished, "statuses: \(queue.tasks.map(\.status))")
        XCTAssertEqual(queue.tasks.count { $0.status == .completed }, 3)
    }

    func testQueuedTaskSurvivesRelaunch() async throws {
        let paths = try makePaths()
        let work = try makeTemporaryDirectory("relaunch")
        let binary = try makeExecutableScript("ffmpeg", Self.successfulScript, in: work)
        let input = try makeInput(in: work)
        let queue = QueueCoordinator(paths: paths)
        let taskID = try queue.enqueue(inputURL: input, preset: BuiltinPresets.hevcHardware, binaryURL: binary, mediaDuration: 5)

        // A new coordinator simulates relaunching the app while the task is still queued.
        let relaunched = QueueCoordinator(paths: paths)
        XCTAssertEqual(relaunched.tasks.count, 1)
        XCTAssertEqual(relaunched.tasks.first?.id, taskID)
        XCTAssertEqual(relaunched.tasks.first?.status, .queued)
        relaunched.start(taskID: taskID)
        let finished = await waitUntil { relaunched.tasks.first?.status == .completed }
        XCTAssertTrue(finished)
    }

    func testResetRetryAndRemove() async throws {
        let paths = try makePaths()
        let work = try makeTemporaryDirectory("reset")
        let binary = try makeExecutableScript("ffmpeg", Self.successfulScript, in: work)
        let input = try makeInput(in: work)
        let queue = QueueCoordinator(paths: paths)
        let taskID = try queue.enqueue(inputURL: input, preset: BuiltinPresets.hevcHardware, binaryURL: binary, mediaDuration: 5)
        queue.start(taskID: taskID)
        _ = await waitUntil { queue.tasks.first?.status == .completed }

        queue.reset(taskID: taskID)
        XCTAssertEqual(queue.tasks.first?.status, .queued)
        XCTAssertEqual(queue.tasks.first?.progress.fraction, 0)
        XCTAssertEqual(queue.tasks.first?.errorMessage, "")

        queue.start(taskID: taskID)
        let finishedAgain = await waitUntil { queue.tasks.first?.status == .completed }
        XCTAssertTrue(finishedAgain)
        let outputDirectory = work
        let filesAfterFirst = try FileManager.default.contentsOfDirectory(atPath: outputDirectory.path).filter { $0.hasSuffix(".mp4") && $0 != "input.mp4" }.sorted()
        XCTAssertEqual(filesAfterFirst.count, 1)

        queue.remove(taskID: taskID)
        XCTAssertTrue(queue.tasks.isEmpty)
        XCTAssertTrue(queue.logsByTask.isEmpty)
        XCTAssertTrue(QueueStore(fileURL: paths.queueFile).load().isEmpty)
    }

    func testRecoveryMarksAlreadyFinishedProcessCompleted() async throws {
        let paths = try makePaths()
        let work = try makeTemporaryDirectory("finished-recovery")
        let binary = try makeExecutableScript("ffmpeg", "#!/bin/sh\nexit 0\n", in: work)
        let input = try makeInput(in: work)
        let output = work.appendingPathComponent("recovered output.mp4")
        try Data("done".utf8).write(to: output)

        let taskID = UUID()
        let stdoutURL = paths.stdoutLogURL(taskID: taskID)
        let stderrURL = paths.stderrLogURL(taskID: taskID)
        let progressText = "frame=12\nfps=30\nout_time_us=5000000\nspeed=2.0x\nprogress=end\n"
        try progressText.write(to: stdoutURL, atomically: true, encoding: .utf8)
        try "fake diagnostics\n".write(to: stderrURL, atomically: true, encoding: .utf8)

        let step = TaskStep(title: "编码并封装", arguments: ["-i", input.path, output.path])
        let deadPID: Int32 = 999_999
        let record = RunningRecord(pid: deadPID, stepIndex: 0, binaryPath: binary.path, processStartTime: nil, stdoutStepOffset: 0, sessionID: UUID(), startedAt: Date())
        let task = EncodingTask(
            id: taskID,
            name: "input.mp4",
            inputPath: input.path,
            outputPath: output.path,
            presetName: "测试",
            steps: [step],
            binaryPath: binary.path,
            status: .running,
            expectedDuration: 5,
            running: record
        )
        try QueueStore(fileURL: paths.queueFile).save([task])

        let queue = QueueCoordinator(paths: paths)
        let recovered = try XCTUnwrap(queue.tasks.first)
        XCTAssertEqual(recovered.status, .completed)
        XCTAssertNil(recovered.running)
        XCTAssertEqual(recovered.progress.fraction, 1)
        XCTAssertTrue(queue.logsByTask[taskID]?.contains { $0.text.contains("已正常完成") } == true)
    }

    func testRecoveryReattachesToLiveProcess() async throws {
        let paths = try makePaths()
        let work = try makeTemporaryDirectory("live-recovery")
        let binary = try makeExecutableScript("ffmpeg", Self.reattachScript, in: work)
        let input = try makeInput(in: work)
        let output = work.appendingPathComponent("reattached output.mp4")
        let taskID = UUID()
        let stdoutURL = paths.stdoutLogURL(taskID: taskID)
        let stderrURL = paths.stderrLogURL(taskID: taskID)
        FileManager.default.createFile(atPath: stdoutURL.path, contents: nil)
        FileManager.default.createFile(atPath: stderrURL.path, contents: nil)

        let process = Process()
        process.executableURL = binary
        process.arguments = ["-i", input.path, output.path]
        let outHandle = try FileHandle(forWritingTo: stdoutURL)
        let errHandle = try FileHandle(forWritingTo: stderrURL)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = outHandle
        process.standardError = errHandle
        try process.run()
        try? outHandle.close()
        try? errHandle.close()
        defer {
            if process.isRunning {
                process.terminate()
                process.waitUntilExit()
            }
        }

        // Let the "old app session" write at least one progress block before we pretend to crash.
        let pid = process.processIdentifier
        let startTime = ProcessIdentity.startTimeMicroseconds(pid: pid)
        // A shebang script's process image is /bin/sh, so use the actual executable path
        // for the identity record. Real FFmpeg runs as a Mach-O binary and matches directly.
        let actualExecutable = ProcessIdentity.executablePath(pid: pid) ?? binary.path
        let step = TaskStep(title: "编码并封装", arguments: ["-i", input.path, output.path])
        let record = RunningRecord(
            pid: pid,
            stepIndex: 0,
            binaryPath: actualExecutable,
            processStartTime: startTime,
            stdoutStepOffset: 0,
            sessionID: UUID(),
            startedAt: Date()
        )
        let task = EncodingTask(
            id: taskID,
            name: "input.mp4",
            inputPath: input.path,
            outputPath: output.path,
            presetName: "测试",
            steps: [step],
            binaryPath: binary.path,
            status: .running,
            expectedDuration: 5,
            running: record
        )
        XCTAssertTrue(ProcessIdentity.matches(record: record), "spawned process should match its identity record")
        try QueueStore(fileURL: paths.queueFile).save([task])

        let queue = QueueCoordinator(paths: paths)
        XCTAssertEqual(queue.tasks.first?.status, .running)
        XCTAssertTrue(queue.logsByTask[taskID]?.contains { $0.text.contains("重新连接") } == true)

        let finished = await waitUntil(timeout: 8) { queue.tasks.first?.status.isFinished == true }
        XCTAssertTrue(finished, "reattached task did not finish in time")
        XCTAssertEqual(queue.tasks.first?.status, .completed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        XCTAssertEqual(queue.tasks.first?.progress.frame, 4)
        process.waitUntilExit()
    }

    func testPerStepExecutableOverrideRunsSecondBinary() async throws {
        let paths = try makePaths()
        let work = try makeTemporaryDirectory("step-override")
        let fakeFFmpeg = try makeExecutableScript("ffmpeg", Self.successfulScript, in: work)
        let marker = work.appendingPathComponent("tool-args.txt")
        let fakeTool = try makeExecutableScript("fake-whisper-cli", """
        #!/bin/sh
        printf '%s' "$*" > '\(marker.path)'
        for last do :; done
        case "$last" in
          /dev/null|"") ;;
          *) printf '1\\n00:00:00,000 --> 00:00:01,000\\nhello\\n' > "$last" ;;
        esac
        exit 0
        """, in: work)
        let input = try makeInput(in: work)
        let wav = work.appendingPathComponent("audio.wav")
        let subtitle = work.appendingPathComponent("subtitle.srt")
        let extract = TaskStep(title: "提取音频", arguments: ["-i", input.path, wav.path])
        let transcribe = TaskStep(title: "识别字幕", arguments: ["--input", wav.path, subtitle.path], executablePath: fakeTool.path)
        let queue = QueueCoordinator(paths: paths)
        let taskID = queue.enqueueCustom(
            name: "多工具测试",
            kind: .plugin,
            inputPath: input.path,
            outputPath: subtitle.path,
            presetName: "测试",
            steps: [extract, transcribe],
            binaryPath: fakeFFmpeg
        )
        queue.start(taskID: taskID)
        let finished = await waitUntil(timeout: 12) { queue.task(withID: taskID)?.status.isFinished == true }
        XCTAssertTrue(finished)
        XCTAssertEqual(queue.task(withID: taskID)?.status, .completed, "\(queue.task(withID: taskID)?.errorMessage ?? "")")
        XCTAssertTrue(FileManager.default.fileExists(atPath: wav.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: subtitle.path))
        XCTAssertEqual(try String(contentsOf: marker, encoding: .utf8), "--input \(wav.path) \(subtitle.path)")
        XCTAssertTrue(queue.task(withID: taskID)?.steps[1].displayCommandLine().hasPrefix("fake-whisper-cli --input ") == true)
    }
}
