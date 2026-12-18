import XCTest
@testable import FFmpegFreeUICore

/// End-to-end tests against a real FFmpeg. They are skipped on machines without one.
@MainActor
final class RealFFmpegTests: XCTestCase {
    private var temporaryDirectories: [URL] = []

    override func tearDown() async throws {
        for directory in temporaryDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        temporaryDirectories.removeAll()
        try await super.tearDown()
    }

    private func makeTemporaryDirectory(_ name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ffmpegfreeui-real-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        temporaryDirectories.append(directory)
        return directory
    }

    private func waitUntil(timeout: TimeInterval, _ condition: @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return condition()
    }

    func testCapabilitiesAndMediaProbe() async throws {
        guard let installation = FFmpegLocator.candidates().first, let ffprobe = installation.ffprobeURL else {
            throw XCTSkip("No real FFmpeg/ffprobe available on this machine")
        }
        let caps = try await FFmpegProbe.probe(ffmpegURL: installation.ffmpegURL)
        XCTAssertFalse(caps.isEmpty)
        XCTAssertTrue(caps.version.contains("ffmpeg version"))
        XCTAssertTrue(caps.encoders.contains("libx264"))
        XCTAssertTrue(caps.encoders.contains("aac_at"))
        XCTAssertTrue(caps.encoders.contains("h264_videotoolbox"))
        XCTAssertTrue(caps.encoders.contains("hevc_videotoolbox"))
        XCTAssertTrue(caps.filters.contains("scale"))
        XCTAssertTrue(caps.muxers.contains("mp4") || caps.muxers.contains("matroska"))
        XCTAssertTrue(caps.hasVideoToolbox)
        XCTAssertTrue(caps.hasAudioToolbox)
        XCTAssertTrue(caps.summaryText.contains("视频"))

        let work = try makeTemporaryDirectory("probe")
        let source = work.appendingPathComponent("source.mp4")
        let generated = try await generateSource(ffmpeg: installation.ffmpegURL, output: source, duration: 1.0)
        XCTAssertTrue(generated.succeeded, generated.stderr)

        let info = try await FFprobeService.probe(ffprobeURL: ffprobe, inputURL: source)
        XCTAssertNotNil(info.videoStream)
        XCTAssertEqual(info.videoStream?.width, 320)
        XCTAssertEqual(info.videoStream?.height, 180)
        XCTAssertNotNil(info.audioStream)
        XCTAssertEqual(info.audioStream?.channels, 2)
        XCTAssertEqual(info.duration ?? 0, 1.0, accuracy: 0.2)
        XCTAssertTrue(info.primarySummary.contains("320×180"))
    }

    func testAllBuiltinPresetsEncodeWithRealFFmpeg() async throws {
        guard let installation = FFmpegLocator.candidates().first, let ffprobe = installation.ffprobeURL else {
            throw XCTSkip("No real FFmpeg/ffprobe available on this machine")
        }
        let caps = try await FFmpegProbe.probe(ffmpegURL: installation.ffmpegURL)
        let work = try makeTemporaryDirectory("builtins")
        let source = work.appendingPathComponent("source clip.mp4")
        let generated = try await generateSource(ffmpeg: installation.ffmpegURL, output: source, duration: 1.2)
        XCTAssertTrue(generated.succeeded, generated.stderr)
        let sourceInfo = try await FFprobeService.probe(ffprobeURL: ffprobe, inputURL: source)

        let paths = AppPaths(baseDirectory: try makeTemporaryDirectory("builtins-paths"))
        try paths.ensureDirectories()
        let queue = QueueCoordinator(paths: paths)
        let presets = BuiltinPresets.all

        for preset in presets {
            // Skip only encoders this particular FFmpeg build does not contain.
            let videoAvailable = preset.video.codec.encoderArgument.map { caps.encoders.contains($0) } ?? true
            let audioAvailable = preset.audio.codec.encoderArgument.map { caps.encoders.contains($0) } ?? true
            guard videoAvailable && audioAvailable else {
                print("Skipping \(preset.name): encoder missing from this FFmpeg build")
                continue
            }

            var adapted = preset
            // Keep the test fast while still exercising the real encoder implementations.
            if adapted.video.codec == .libx265 || adapted.video.codec == .libx264 {
                adapted.video.preset = "ultrafast"
            }
            if adapted.video.codec == .libsvtav1 {
                adapted.video.preset = "10"
            }
            if adapted.video.codec == .libx264 || adapted.video.codec == .hevcVideoToolbox || adapted.video.codec == .h264VideoToolbox {
                adapted.video.quality = adapted.video.codec.isVideoToolbox ? 65 : 28
            }

            let taskID = try queue.enqueue(
                inputURL: source,
                preset: adapted,
                binaryURL: installation.ffmpegURL,
                mediaDuration: sourceInfo.duration
            )
            queue.start(taskID: taskID)
            let finished = await waitUntil(timeout: 40) { queue.task(withID: taskID)?.status.isFinished == true }
            let task = try XCTUnwrap(queue.task(withID: taskID))
            XCTAssertTrue(finished, "\(preset.name) timed out")
            if task.status != .completed {
                let logs = (queue.logsByTask[taskID] ?? []).suffix(12).map(\.text).joined(separator: "\n")
                XCTFail("Preset \(preset.name) failed: \(task.errorMessage)\nCOMMAND: \(task.steps.last?.displayCommand ?? "")\nLOGS:\n\(logs)")
                continue
            }
            XCTAssertTrue(FileManager.default.fileExists(atPath: task.outputPath), "\(preset.name) did not create output")
            let outInfo = try await FFprobeService.probe(ffprobeURL: ffprobe, inputURL: URL(fileURLWithPath: task.outputPath))
            switch preset.video.codec {
            case .hevcVideoToolbox, .libx265:
                XCTAssertEqual(outInfo.videoStream?.codecName, "hevc", "\(preset.name)")
            case .h264VideoToolbox, .libx264:
                XCTAssertEqual(outInfo.videoStream?.codecName, "h264", "\(preset.name)")
            case .proresVideoToolbox:
                XCTAssertEqual(outInfo.videoStream?.codecName, "prores", "\(preset.name)")
            case .libsvtav1:
                XCTAssertEqual(outInfo.videoStream?.codecName, "av1", "\(preset.name)")
            case .disabled:
                XCTAssertNil(outInfo.videoStream, "\(preset.name)")
            case .copy:
                XCTAssertEqual(outInfo.videoStream?.codecName, sourceInfo.videoStream?.codecName, "\(preset.name)")
            default:
                break
            }
            switch preset.audio.codec {
            case .aacAt, .aac:
                XCTAssertEqual(outInfo.audioStream?.codecName, "aac", "\(preset.name)")
            case .libopus:
                XCTAssertEqual(outInfo.audioStream?.codecName, "opus", "\(preset.name)")
            case .pcmS24le:
                XCTAssertEqual(outInfo.audioStream?.codecName, "pcm_s24le", "\(preset.name)")
            case .copy:
                XCTAssertEqual(outInfo.audioStream?.codecName, sourceInfo.audioStream?.codecName, "\(preset.name)")
            default:
                break
            }
            XCTAssertGreaterThan(task.elapsedSeconds, 0, "\(preset.name) elapsed time should be tracked")
        }
    }

    func testTwoPassX264WithRealFFmpeg() async throws {
        guard let installation = FFmpegLocator.candidates().first, let ffprobe = installation.ffprobeURL else {
            throw XCTSkip("No real FFmpeg/ffprobe available on this machine")
        }
        let work = try makeTemporaryDirectory("twopass-real")
        let source = work.appendingPathComponent("source.mp4")
        let generated = try await generateSource(ffmpeg: installation.ffmpegURL, output: source, duration: 1.5)
        XCTAssertTrue(generated.succeeded, generated.stderr)
        let info = try await FFprobeService.probe(ffprobeURL: ffprobe, inputURL: source)

        var preset = BuiltinPresets.x264Compatible
        preset.video = VideoCodec.libx264.defaultSettings
        preset.video.preset = "ultrafast"
        preset.video.rateControl = .bitrate
        preset.video.bitrate = "400k"
        preset.video.twoPass = true

        let paths = AppPaths(baseDirectory: try makeTemporaryDirectory("twopass-real-paths"))
        try paths.ensureDirectories()
        let queue = QueueCoordinator(paths: paths)
        let taskID = try queue.enqueue(inputURL: source, preset: preset, binaryURL: installation.ffmpegURL, mediaDuration: info.duration)
        queue.start(taskID: taskID)
        let finished = await waitUntil(timeout: 40) { queue.task(withID: taskID)?.status.isFinished == true }
        let task = try XCTUnwrap(queue.task(withID: taskID))
        XCTAssertTrue(finished)
        XCTAssertEqual(task.status, .completed, "\(task.errorMessage)\n\((queue.logsByTask[taskID] ?? []).suffix(10).map(\.text).joined(separator: "\n"))")
        XCTAssertEqual(task.progress.stepIndex, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: task.outputPath))
        let outInfo = try await FFprobeService.probe(ffprobeURL: ffprobe, inputURL: URL(fileURLWithPath: task.outputPath))
        XCTAssertEqual(outInfo.videoStream?.codecName, "h264")
        XCTAssertGreaterThan(outInfo.bitRate ?? 0, 0)
    }

    func testRealQualityMetricsAndBitrateAnalysis() async throws {
        guard let installation = FFmpegLocator.candidates().first, let ffprobe = installation.ffprobeURL else {
            throw XCTSkip("No real FFmpeg/ffprobe available on this machine")
        }
        let caps = try await FFmpegProbe.probe(ffmpegURL: installation.ffmpegURL)
        for filter in ["psnr", "ssim", "libvmaf"] {
            guard caps.filters.contains(filter) else {
                throw XCTSkip("This FFmpeg build lacks the \(filter) filter")
            }
        }

        let work = try makeTemporaryDirectory("quality-real")
        let reference = work.appendingPathComponent("reference.mp4")
        let generated = try await generateSource(ffmpeg: installation.ffmpegURL, output: reference, duration: 1.0)
        XCTAssertTrue(generated.succeeded, generated.stderr)
        let distorted = work.appendingPathComponent("distorted.mp4")
        let distortedResult = try await CommandRunner.run(
            executable: installation.ffmpegURL,
            arguments: ["-hide_banner", "-loglevel", "error", "-y", "-i", reference.path, "-c:v", "libx264", "-preset", "ultrafast", "-crf", "38", "-pix_fmt", "yuv420p", "-c:a", "copy", distorted.path]
        )
        XCTAssertTrue(distortedResult.succeeded, distortedResult.stderr)

        let referenceInfo = try await FFprobeService.probe(ffprobeURL: ffprobe, inputURL: reference)
        let qualityWork = work.appendingPathComponent("quality", isDirectory: true)
        var options = QualityOptions()
        options.startTime = ""
        options.duration = "0.6"

        let psnr = try await QualityAnalyzer.run(ffmpegURL: installation.ffmpegURL, referenceURL: reference, distortedURL: distorted, metric: .psnr, referenceInfo: referenceInfo, options: options, workDirectory: qualityWork)
        XCTAssertEqual(psnr.frameCount, 18, accuracy: 2)
        XCTAssertGreaterThan(psnr.value, 15)
        XCTAssertLessThan(psnr.value, 80)
        XCTAssertTrue(psnr.commandDisplay.contains("psnr=stats_file="))

        let ssim = try await QualityAnalyzer.run(ffmpegURL: installation.ffmpegURL, referenceURL: reference, distortedURL: distorted, metric: .ssim, referenceInfo: referenceInfo, options: options, workDirectory: qualityWork)
        XCTAssertEqual(ssim.frameCount, 18, accuracy: 2)
        XCTAssertGreaterThan(ssim.value, 0.3)
        XCTAssertLessThanOrEqual(ssim.value, 1.0)

        options.duration = "0.6"
        options.pool = .mean
        let vmaf = try await QualityAnalyzer.run(ffmpegURL: installation.ffmpegURL, referenceURL: reference, distortedURL: distorted, metric: .vmaf, referenceInfo: referenceInfo, options: options, workDirectory: qualityWork)
        XCTAssertEqual(vmaf.frameCount, 18, accuracy: 2)
        XCTAssertGreaterThan(vmaf.value, 5)
        XCTAssertLessThanOrEqual(vmaf.value, 100)
        XCTAssertGreaterThanOrEqual(vmaf.pooledMean, vmaf.pooledMin)
        XCTAssertTrue(vmaf.commandDisplay.contains("libvmaf="))

        // Bitrate analysis on the same generated files, with both video and audio.
        let info = try await FFprobeService.probe(ffprobeURL: ffprobe, inputURL: reference)
        let streams = BitrateAnalyzer.streams(from: info)
        XCTAssertEqual(streams.map(\.codecType), ["video", "audio"])
        let videoAnalysis = try await BitrateAnalyzer.analyze(ffprobeURL: ffprobe, inputURL: reference, stream: streams[0], bucketSeconds: 0.25)
        XCTAssertGreaterThan(videoAnalysis.packetCount, 10)
        XCTAssertGreaterThan(videoAnalysis.totalBytes, 0)
        XCTAssertGreaterThan(videoAnalysis.averageKbps, 0)
        XCTAssertGreaterThanOrEqual(videoAnalysis.maximumKbps, videoAnalysis.averageKbps)
        XCTAssertLessThanOrEqual(videoAnalysis.minimumKbps, videoAnalysis.averageKbps)
        XCTAssertEqual(videoAnalysis.points.reduce(Int64(0)) { $0 + $1.bytes }, videoAnalysis.totalBytes)
        XCTAssertEqual(videoAnalysis.keyframeCount, 1, accuracy: 2)

        let audioAnalysis = try await BitrateAnalyzer.analyze(ffprobeURL: ffprobe, inputURL: reference, stream: streams[1], bucketSeconds: 0.5)
        XCTAssertGreaterThan(audioAnalysis.packetCount, 10)
        XCTAssertGreaterThan(audioAnalysis.averageKbps, 10)
    }

    func testRealWhisperCLIBackendProducesSubtitle() async throws {
        guard let installation = FFmpegLocator.candidates().first else {
            throw XCTSkip("No real FFmpeg available on this machine")
        }
        guard let whisperCLI = WhisperBuilder.whisperCLIURL() else {
            throw XCTSkip("whisper-cli not installed")
        }
        guard let modelPath = ProcessInfo.processInfo.environment["FFMPEGFREEUI_TEST_WHISPER_MODEL"],
              FileManager.default.fileExists(atPath: modelPath) else {
            throw XCTSkip("Set FFMPEGFREEUI_TEST_WHISPER_MODEL to a ggml model file to run this integration test")
        }
        let work = try makeTemporaryDirectory("whisper-real")
        let speech = work.appendingPathComponent("speech.aiff")
        let spoken = try await CommandRunner.run(
            executable: URL(fileURLWithPath: "/usr/bin/say"),
            arguments: ["-v", "Samantha", "-o", speech.path, "Hello world. This is a subtitle test."]
        )
        guard spoken.exitCode == 0, FileManager.default.fileExists(atPath: speech.path) else {
            throw XCTSkip("say could not synthesize speech on this machine")
        }

        let output = work.appendingPathComponent("result.srt")
        let wav = work.appendingPathComponent("audio.wav")
        var settings = WhisperSettings()
        settings.backend = .whisperCLI
        settings.modelPath = modelPath
        settings.language = "en"
        settings.outputFormat = .srt

        let steps = try WhisperBuilder.buildSteps(inputURL: speech, outputURL: output, settings: settings, whisperCLIURL: whisperCLI, wavURL: wav)
        XCTAssertEqual(steps.count, 2)
        XCTAssertEqual(steps[1].executablePath, whisperCLI.path)

        let paths = AppPaths(baseDirectory: try makeTemporaryDirectory("whisper-real-paths"))
        try paths.ensureDirectories()
        let queue = QueueCoordinator(paths: paths)
        let taskID = queue.enqueueCustom(
            name: "Whisper 集成测试",
            kind: .whisper,
            inputPath: speech.path,
            outputPath: output.path,
            presetName: "Whisper 字幕",
            steps: steps,
            binaryPath: installation.ffmpegURL,
            expectedDuration: nil
        )
        queue.start(taskID: taskID)
        let finished = await waitUntil(timeout: 120) { queue.task(withID: taskID)?.status.isFinished == true }
        let task = try XCTUnwrap(queue.task(withID: taskID))
        XCTAssertTrue(finished, "whisper task timed out")
        XCTAssertEqual(task.status, .completed, "\(task.errorMessage)\n\((queue.logsByTask[taskID] ?? []).suffix(12).map(\.text).joined(separator: "\n"))")
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        let subtitle = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(subtitle.contains("-->"))
        XCTAssertTrue(subtitle.lowercased().contains("hello") || subtitle.lowercased().contains("subtitle"), "Unexpected transcript: \(subtitle)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: wav.path))
    }

    private func generateSource(ffmpeg: URL, output: URL, duration: Double) async throws -> CommandResult {
        let arguments = [
            "-hide_banner", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=30",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000",
            "-t", String(duration),
            "-c:v", "h264_videotoolbox", "-b:v", "500k",
            "-c:a", "aac_at", "-b:a", "128k", "-ac", "2",
            output.path,
        ]
        let vt = try await CommandRunner.run(executable: ffmpeg, arguments: arguments)
        if vt.succeeded { return vt }
        // Some virtualized CI machines have no VideoToolbox hardware session; use x264 for fixtures.
        let fallback = [
            "-hide_banner", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=30",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000",
            "-t", String(duration),
            "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p",
            "-c:a", "aac_at", "-b:a", "128k", "-ac", "2",
            output.path,
        ]
        return try await CommandRunner.run(executable: ffmpeg, arguments: fallback)
    }
}
