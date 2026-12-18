import XCTest
@testable import FFmpegFreeUICore

final class BitrateAnalyzerTests: XCTestCase {
    private let sampleJSON = """
    {
      "packets": [
        {"pts_time": "0.000000", "dts_time": "0.000000", "duration_time": "0.500000", "size": "1000", "flags": "K__"},
        {"pts_time": "0.400000", "dts_time": "0.400000", "duration_time": "0.200000", "size": "500", "flags": "__"},
        {"pts_time": "1.200000", "dts_time": "1.200000", "duration_time": "0.100000", "size": "2000", "flags": "K__"},
        {"pts_time": "N/A", "dts_time": "1.500000", "duration_time": "0.000000", "size": "100", "flags": "__"}
      ]
    }
    """

    func testParsePacketsBucketsAndStats() throws {
        let stream = BitrateStream(index: 0, codecType: "video", codecName: "h264", ordinal: 0, specifier: "v:0", frameCount: 4, duration: 2)
        let analysis = try BitrateAnalyzer.parsePackets(jsonData: Data(sampleJSON.utf8), stream: stream, bucketSeconds: 0.5)
        XCTAssertEqual(analysis.points.count, 4)
        XCTAssertEqual(analysis.points[0].kbps, 24.0, accuracy: 0.0001)
        XCTAssertEqual(analysis.points[1].kbps, 0.0, accuracy: 0.0001)
        XCTAssertEqual(analysis.points[2].kbps, 32.0, accuracy: 0.0001)
        XCTAssertEqual(analysis.points[3].kbps, 1.6, accuracy: 0.0001)
        XCTAssertEqual(analysis.points[0].packetCount, 2)
        XCTAssertEqual(analysis.points[2].keyframeCount, 1)
        XCTAssertEqual(analysis.totalBytes, 3600)
        XCTAssertEqual(analysis.packetCount, 4)
        XCTAssertEqual(analysis.keyframeCount, 2)
        XCTAssertEqual(analysis.maximumKbps, 32.0, accuracy: 0.0001)
        XCTAssertEqual(analysis.minimumKbps, 0.0, accuracy: 0.0001)
        XCTAssertEqual(analysis.averageKbps, 14.4, accuracy: 0.0001)
        XCTAssertEqual(analysis.durationSeconds, 2.0, accuracy: 0.0001)
    }

    func testStreamsFromMediaInfoUseTypeOrdinals() {
        let info = MediaInfo(duration: 10, streams: [
            MediaStream(index: 0, codecType: "video", codecName: "hevc", width: 3840, height: 2160, frameCount: 300),
            MediaStream(index: 1, codecType: "audio", codecName: "aac", channels: 2),
            MediaStream(index: 2, codecType: "audio", codecName: "opus", channels: 2),
            MediaStream(index: 3, codecType: "subtitle", codecName: "ass"),
            MediaStream(index: 4, codecType: "video", codecName: "mjpeg", width: 600, height: 600),
        ])
        let streams = BitrateAnalyzer.streams(from: info)
        XCTAssertEqual(streams.map(\.specifier), ["v:0", "a:0", "a:1", "v:1"])
        XCTAssertEqual(streams.map(\.index), [0, 1, 2, 4])
        XCTAssertEqual(streams[0].displayName, "视频 #1 · hevc · stream #0")
        XCTAssertEqual(streams[1].shortName, "音频 #1 aac")
        XCTAssertEqual(streams[0].frameCount, 300)
        XCTAssertEqual(streams[1].duration, 10)
    }

    func testNoPacketsAndInvalidIntervalThrow() {
        let stream = BitrateStream(index: 0, codecType: "video", codecName: "h264", ordinal: 0, specifier: "v:0")
        XCTAssertThrowsError(try BitrateAnalyzer.parsePackets(jsonData: Data(#"{"packets":[]}"#.utf8), stream: stream, bucketSeconds: 1)) { error in
            XCTAssertEqual(error as? BitrateAnalyzerError, .noPackets)
        }
        XCTAssertThrowsError(try BitrateAnalyzer.parsePackets(jsonData: Data(sampleJSON.utf8), stream: stream, bucketSeconds: 0)) { error in
            XCTAssertEqual(error as? BitrateAnalyzerError, .invalidBucketSeconds)
        }
    }
}

final class QualityAnalyzerTests: XCTestCase {
    private func referenceInfo(width: Int, height: Int) -> MediaInfo {
        MediaInfo(duration: 10, streams: [
            MediaStream(index: 0, codecType: "video", codecName: "h264", width: width, height: height, frameRate: 30)
        ])
    }

    func testPSNRAndSSIMStatsParsing() throws {
        let psnrText = "n:1 mse_avg:1.0 psnr_avg:40.5 psnr_y:41.0\nn:2 mse_avg:0.5 psnr_avg:42.5 psnr_y:43.0\n"
        let psnr = try QualityAnalyzer.parseResult(metric: .psnr, statsData: Data(psnrText.utf8), stderr: "", pool: .mean)
        XCTAssertEqual(psnr.perFrame, [40.5, 42.5])
        XCTAssertEqual(psnr.value, 41.5, accuracy: 0.0001)
        XCTAssertEqual(psnr.frameCount, 2)
        XCTAssertEqual(psnr.pooledMin, 40.5)

        let ssimText = "n:1 Y:0.99 U:0.98 V:0.97 All:0.985 (18.2)\nn:2 Y:0.99 U:0.98 V:0.97 All:1.000 (inf)\n"
        let ssim = try QualityAnalyzer.parseResult(metric: .ssim, statsData: Data(ssimText.utf8), stderr: "", pool: .mean)
        XCTAssertEqual(ssim.perFrame, [0.985, 1.0])
        XCTAssertEqual(ssim.value, 0.9925, accuracy: 0.0001)
        XCTAssertEqual(ssim.pooledHarmonicMean, 2 / (1 / 0.985 + 1 / 1.0), accuracy: 0.0001)
        XCTAssertEqual(ssim.pooledMin, 0.985)
    }

    func testPSNRInfiniteHandling() throws {
        let text = "n:1 psnr_avg:inf\nn:2 psnr_avg:40.0\n"
        let result = try QualityAnalyzer.parseResult(metric: .psnr, statsData: Data(text.utf8), stderr: "", pool: .mean)
        XCTAssertEqual(result.value, 40.0, accuracy: 0.0001, "infinite frames should not make the mean infinite when finite frames exist")
        XCTAssertEqual(result.frameCount, 2)
        XCTAssertEqual(result.perFrame[0], .infinity)
    }

    func testSummaryFallbackWhenStatsFileMissing() throws {
        let stderr = "[Parsed_ssim_0 @ 0x1] SSIM Y:0.99 U:0.98 V:0.97 All:0.987654 (19.0)\n"
        let result = try QualityAnalyzer.parseResult(metric: .ssim, statsData: Data(), stderr: stderr, pool: .mean)
        XCTAssertEqual(result.value, 0.987654, accuracy: 0.000001)
    }

    func testVMAFJSONParsingAndPooling() throws {
        let json = """
        {
          "frames": [
            {"frameNum": 0, "metrics": {"vmaf": 90.0, "psnr_y": 40.0}},
            {"frameNum": 1, "metrics": {"vmaf": 80.0}}
          ],
          "pooled_metrics": {
            "vmaf": {"min": 80.0, "max": 90.0, "mean": 85.0, "harmonic_mean": 84.70588}
          }
        }
        """
        let mean = try AnalyticJSON.vmaf(Data(json.utf8), pool: .mean)
        XCTAssertEqual(mean.value, 85.0, accuracy: 0.0001)
        XCTAssertEqual(mean.perFrame, [90.0, 80.0])
        XCTAssertEqual(mean.minimum, 80.0)
        let harmonic = try AnalyticJSON.vmaf(Data(json.utf8), pool: .harmonic_mean)
        XCTAssertEqual(harmonic.value, 84.70588, accuracy: 0.0001)
        let min = try AnalyticJSON.vmaf(Data(json.utf8), pool: .min)
        XCTAssertEqual(min.value, 80.0)
        XCTAssertThrowsError(try QualityAnalyzer.parseVMAFJSON(Data(), pool: .mean))
    }

    func testInvocationForPSNRAndSSIM() throws {
        let ref = URL(fileURLWithPath: "/tmp/reference video.mov")
        let dist = URL(fileURLWithPath: "/tmp/distorted.mp4")
        let work = URL(fileURLWithPath: "/tmp/quality work", isDirectory: true)
        var options = QualityOptions()
        options.startTime = "00:00:01.500"
        options.duration = "5"
        let psnr = try QualityAnalyzer.makeInvocation(referenceURL: ref, distortedURL: dist, metric: .psnr, referenceInfo: referenceInfo(width: 1920, height: 1080), options: options, workDirectory: work, fileStem: "sample")
        let args = psnr.arguments
        XCTAssertEqual(Array(args.prefix(3)), ["-hide_banner", "-nostdin", "-y"])
        let inputs = args.indices.filter { args[$0] == "-i" }.map { args[$0 + 1] }
        XCTAssertEqual(inputs, [dist.path, ref.path])
        XCTAssertEqual(value(after: "-ss", in: args), "1.5")
        let graph = args[args.firstIndex(of: "-filter_complex")! + 1]
        XCTAssertTrue(graph.contains("[0:v]scale=1920:1080:flags=bicubic,format=yuv420p,setpts=PTS-STARTPTS[dist]"))
        XCTAssertTrue(graph.contains("[1:v]scale=1920:1080:flags=bicubic,format=yuv420p,setpts=PTS-STARTPTS[ref]"))
        XCTAssertTrue(graph.contains("psnr=stats_file=/tmp/quality\\ work/sample.psnr.log[out]"))
        XCTAssertEqual(args.last, "/dev/null")
        XCTAssertTrue(args.contains("-t"))
        XCTAssertEqual(args[args.firstIndex(of: "-t")! + 1], "5")
        XCTAssertTrue(args.contains("-an"))

        let ssim = try QualityAnalyzer.makeInvocation(referenceURL: ref, distortedURL: dist, metric: .ssim, referenceInfo: referenceInfo(width: 1280, height: 720), options: QualityOptions(), workDirectory: work, fileStem: "s")
        let ssimGraph = ssim.arguments[ssim.arguments.firstIndex(of: "-filter_complex")! + 1]
        XCTAssertTrue(ssimGraph.contains("ssim=stats_file="))
        XCTAssertFalse(ssim.arguments.contains("-ss"))
        XCTAssertFalse(ssim.arguments.contains("-t"))
    }

    func testInvocationForVMAFChoosesModelAndOptions() throws {
        let ref = URL(fileURLWithPath: "/tmp/ref.mp4")
        let dist = URL(fileURLWithPath: "/tmp/dist.mp4")
        let work = URL(fileURLWithPath: "/tmp/quality-vmaf", isDirectory: true)
        var options = QualityOptions()
        options.vmafModel = .auto
        options.pool = .harmonic_mean
        options.subsample = 5
        options.preferHardwareDecode = true
        let hd = try QualityAnalyzer.makeInvocation(referenceURL: ref, distortedURL: dist, metric: .vmaf, referenceInfo: referenceInfo(width: 1920, height: 1080), options: options, workDirectory: work)
        let graph = hd.arguments[hd.arguments.firstIndex(of: "-filter_complex")! + 1]
        XCTAssertTrue(graph.contains("libvmaf="))
        XCTAssertTrue(graph.contains("log_fmt=json"))
        XCTAssertTrue(graph.contains("log_path=\(work.appendingPathComponent(hd.statsFile.lastPathComponent).path)".replacingOccurrences(of: " ", with: "\\ ")))
        XCTAssertTrue(graph.contains("pool=harmonic_mean"))
        XCTAssertTrue(graph.contains("n_subsample=5"))
        XCTAssertTrue(graph.contains("model=version=vmaf_v0.6.1"))
        XCTAssertTrue(graph.hasSuffix("[out]"))
        XCTAssertEqual(hd.arguments.filter { $0 == "-hwaccel" }.count, 2)

        options.subsample = 0
        let uhd = try QualityAnalyzer.makeInvocation(referenceURL: ref, distortedURL: dist, metric: .vmaf, referenceInfo: referenceInfo(width: 3840, height: 2160), options: options, workDirectory: work)
        let uhdGraph = uhd.arguments[uhd.arguments.firstIndex(of: "-filter_complex")! + 1]
        XCTAssertTrue(uhdGraph.contains("model=version=vmaf_4k_v0.6.1"))
        XCTAssertFalse(uhdGraph.contains("n_subsample"))

        options.vmafModel = .custom
        options.customModelPath = "/tmp/does-not-exist.json"
        XCTAssertThrowsError(try QualityAnalyzer.makeInvocation(referenceURL: ref, distortedURL: dist, metric: .vmaf, referenceInfo: referenceInfo(width: 1920, height: 1080), options: options, workDirectory: work))
    }

    func testInvalidTimesRejected() {
        let ref = URL(fileURLWithPath: "/tmp/ref.mp4")
        let dist = URL(fileURLWithPath: "/tmp/dist.mp4")
        var options = QualityOptions()
        options.startTime = "not-a-time"
        XCTAssertThrowsError(try QualityAnalyzer.makeInvocation(referenceURL: ref, distortedURL: dist, metric: .psnr, referenceInfo: referenceInfo(width: 640, height: 360), options: options, workDirectory: URL(fileURLWithPath: "/tmp/q")))
        options.startTime = ""
        options.duration = "0"
        XCTAssertThrowsError(try QualityAnalyzer.makeInvocation(referenceURL: ref, distortedURL: dist, metric: .psnr, referenceInfo: referenceInfo(width: 640, height: 360), options: options, workDirectory: URL(fileURLWithPath: "/tmp/q")))
    }

    private func value(after flag: String, in args: [String]) -> String? {
        guard let index = args.firstIndex(of: flag), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }
}

/// Small helper to call the tuple-returning VMAF parser with readable labels.
private enum AnalyticJSON {
    struct VMAF {
        let value: Double
        let perFrame: [Double]
        let mean: Double
        let harmonicMean: Double
        let minimum: Double
    }

    static func vmaf(_ data: Data, pool: VMAFPool) throws -> VMAF {
        let parsed = try QualityAnalyzer.parseVMAFJSON(data, pool: pool)
        return VMAF(value: parsed.value, perFrame: parsed.perFrame, mean: parsed.mean, harmonicMean: parsed.harmonicMean, minimum: parsed.min)
    }
}

final class WhisperBuilderTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("ffmpegfreeui-whisper-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeFile(_ name: String, executable: Bool = false) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data("fake".utf8).write(to: url)
        if executable {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
        return url
    }

    func testFFmpegFilterOptionsAndArguments() throws {
        let model = try makeFile("ggml base.bin")
        let vad = try makeFile("vad.bin")
        let input = directory.appendingPathComponent("input video.mp4")
        let output = directory.appendingPathComponent("out sub.srt")
        var settings = WhisperSettings()
        settings.modelPath = model.path
        settings.language = "ZH"
        settings.translate = true
        settings.queueSeconds = 25
        settings.maxLineLength = 36
        settings.gpuMode = .enabled
        settings.gpuDevice = 1
        settings.vadModelPath = vad.path
        settings.vadThreshold = 0.45
        settings.vadMinSpeechDuration = 0.2
        settings.vadMinSilenceDuration = 0.6

        let filter = try WhisperBuilder.whisperFilter(settings: settings, outputURL: output)
        XCTAssertTrue(filter.hasPrefix("whisper=model="))
        XCTAssertTrue(filter.contains("language=zh"))
        XCTAssertTrue(filter.contains("translate=true"))
        XCTAssertTrue(filter.contains("queue=25"))
        XCTAssertTrue(filter.contains("use_gpu=true"))
        XCTAssertTrue(filter.contains("gpu_device=1"))
        XCTAssertTrue(filter.contains("format=srt"))
        XCTAssertTrue(filter.contains("max_len=36"))
        XCTAssertTrue(filter.contains("vad_threshold=0.45"))
        XCTAssertTrue(filter.contains("vad_min_speech_duration=0.2"))
        XCTAssertTrue(filter.contains("vad_min_silence_duration=0.6"))
        XCTAssertTrue(filter.contains("ggml\\ base.bin"))
        XCTAssertTrue(filter.contains("out\\ sub.srt"))

        let steps = try WhisperBuilder.ffmpegFilterSteps(inputURL: input, outputURL: output, settings: settings)
        XCTAssertEqual(steps.count, 1)
        let args = steps[0].arguments
        XCTAssertTrue(args.contains("-af"))
        XCTAssertEqual(args[args.firstIndex(of: "-af")! + 1], filter)
        XCTAssertEqual(args[args.firstIndex(of: "-map")! + 1], "0:a:0")
        XCTAssertTrue(args.contains("-vn"))
        XCTAssertEqual(Array(args.suffix(3)), ["-f", "null", "-"])
        XCTAssertNil(steps[0].executablePath)
        XCTAssertTrue(steps[0].writesOutput)
    }

    func testWhisperAutoGPUOmitsFlagsAndDisabledAddsFalse() throws {
        let model = try makeFile("model.bin")
        var settings = WhisperSettings()
        settings.modelPath = model.path
        let output = directory.appendingPathComponent("x.srt")
        let auto = try WhisperBuilder.whisperFilter(settings: settings, outputURL: output)
        XCTAssertFalse(auto.contains("use_gpu"))
        settings.gpuMode = .disabled
        let disabled = try WhisperBuilder.whisperFilter(settings: settings, outputURL: output)
        XCTAssertTrue(disabled.contains("use_gpu=false"))
        XCTAssertFalse(disabled.contains("gpu_device"))
        XCTAssertTrue(disabled.contains("language=auto"))
        XCTAssertTrue(disabled.contains("translate=false"))
    }

    func testValidationErrors() throws {
        let model = try makeFile("model.bin")
        var settings = WhisperSettings()
        settings.modelPath = model.path
        let input = directory.appendingPathComponent("in.mp4")
        XCTAssertThrowsError(try WhisperBuilder.ffmpegFilterSteps(inputURL: input, outputURL: directory.appendingPathComponent("out.txt"), settings: settings)) { error in
            XCTAssertEqual(error as? WhisperBuilderError, .invalidOutputExtension(expected: "srt", actual: "txt"))
        }
        settings.modelPath = ""
        XCTAssertThrowsError(try WhisperBuilder.ffmpegFilterSteps(inputURL: input, outputURL: directory.appendingPathComponent("out.srt"), settings: settings)) { error in
            XCTAssertEqual(error as? WhisperBuilderError, .missingModel)
        }
        settings.modelPath = model.path
        settings.language = "zh; rm -rf /"
        XCTAssertThrowsError(try WhisperBuilder.whisperFilter(settings: settings, outputURL: directory.appendingPathComponent("out.srt"))) { error in
            XCTAssertEqual(error as? WhisperBuilderError, .invalidLanguage("zh; rm -rf /"))
        }
        settings.language = "auto"
        settings.queueSeconds = 61
        XCTAssertThrowsError(try WhisperBuilder.whisperFilter(settings: settings, outputURL: directory.appendingPathComponent("out.srt"))) { error in
            XCTAssertEqual(error as? WhisperBuilderError, .invalidQueue)
        }
    }

    func testWhisperCLIStepsUseStepExecutableOverride() throws {
        let model = try makeFile("ggml-base.bin")
        let fakeCLI = try makeFile("whisper-cli", executable: true)
        let input = directory.appendingPathComponent("in.mp4")
        let output = directory.appendingPathComponent("sub title.srt")
        let wav = directory.appendingPathComponent("audio.wav")
        var settings = WhisperSettings()
        settings.backend = .whisperCLI
        settings.modelPath = model.path
        settings.language = "en"
        settings.translate = true
        settings.gpuMode = .disabled
        settings.outputFormat = .srt

        let steps = try WhisperBuilder.buildSteps(inputURL: input, outputURL: output, settings: settings, whisperCLIURL: fakeCLI, wavURL: wav)
        XCTAssertEqual(steps.count, 2)
        let extract = steps[0]
        XCTAssertNil(extract.executablePath)
        XCTAssertEqual(Array(extract.arguments.prefix(6)), ["-hide_banner", "-nostdin", "-y", "-progress", "pipe:1", "-nostats"])
        XCTAssertTrue(extract.arguments.contains("-ar"))
        XCTAssertEqual(extract.arguments[extract.arguments.firstIndex(of: "-ar")! + 1], "16000")
        XCTAssertEqual(extract.arguments.last, wav.path)

        let cli = steps[1]
        XCTAssertEqual(cli.executablePath, fakeCLI.path)
        XCTAssertEqual(cli.arguments[cli.arguments.firstIndex(of: "-m")! + 1], model.path)
        XCTAssertEqual(cli.arguments[cli.arguments.firstIndex(of: "-f")! + 1], wav.path)
        XCTAssertEqual(cli.arguments[cli.arguments.firstIndex(of: "-l")! + 1], "en")
        XCTAssertTrue(cli.arguments.contains("-tr"))
        XCTAssertTrue(cli.arguments.contains("-osrt"))
        XCTAssertTrue(cli.arguments.contains("-ng"))
        XCTAssertEqual(cli.arguments[cli.arguments.firstIndex(of: "-of")! + 1], directory.appendingPathComponent("sub title").path)
        XCTAssertTrue(cli.displayCommandLine().hasPrefix("whisper-cli -m "))

        settings.outputFormat = .json
        XCTAssertThrowsError(try WhisperBuilder.buildSteps(inputURL: input, outputURL: directory.appendingPathComponent("x.json"), settings: settings, whisperCLIURL: fakeCLI, wavURL: wav)) { error in
            XCTAssertEqual(error as? WhisperBuilderError, .formatUnsupportedByBackend("JSON"))
        }
        settings.outputFormat = .srt
        XCTAssertThrowsError(try WhisperBuilder.buildSteps(inputURL: input, outputURL: output, settings: settings, whisperCLIURL: nil, wavURL: wav)) { error in
            XCTAssertEqual(error as? WhisperBuilderError, .whisperCLINotFound)
        }
    }

    func testWhisperCLILookupUsesCustomPath() throws {
        let fake = try makeFile("my-whisper-cli", executable: true)
        XCTAssertEqual(WhisperBuilder.whisperCLIURL(customPath: fake.path)?.resolvingSymlinksInPath().path, fake.resolvingSymlinksInPath().path)
        XCTAssertEqual(WhisperBuilder.defaultOutputURL(inputURL: URL(fileURLWithPath: "/tmp/Movie.mkv"), format: .srt).path, "/tmp/Movie.srt")
        XCTAssertEqual(WhisperBuilder.defaultOutputURL(inputURL: URL(fileURLWithPath: "/tmp/Movie.mkv"), format: .text).lastPathComponent, "Movie.txt")
    }
}

final class RemoteCommandParserTests: XCTestCase {
    func testTestCommand() throws {
        XCTAssertEqual(try RemoteCommandParser.parse("  -test  "), .test)
    }

    func testPresetCommandWithQuotesAndClipPoints() throws {
        let command = #"-i "/tmp/my video.mp4" -3fui_file '/tmp/my preset.ffpreset.json' -3fuiVideoHelperInPointTime 00:00:01 -3fuiVideoHelperOutPointTime 00:00:05"#
        XCTAssertEqual(try RemoteCommandParser.parse(command), .preset(
            inputPath: "/tmp/my video.mp4",
            presetPath: "/tmp/my preset.ffpreset.json",
            inPoint: "00:00:01",
            outPoint: "00:00:05"
        ))
    }

    func testRawFFmpegCommandIsNormalized() throws {
        let request = try RemoteCommandParser.parse("-ffmpeg -i /tmp/in.mp4 -c:v libx264 /tmp/out.mp4")
        guard case .rawFFmpeg(let arguments, let input, let output) = request else {
            return XCTFail("expected raw command")
        }
        XCTAssertEqual(Array(arguments.prefix(7)), ["-hide_banner", "-nostdin", "-y", "-progress", "pipe:1", "-nostats", "-i"])
        XCTAssertEqual(input, "/tmp/in.mp4")
        XCTAssertEqual(output, "/tmp/out.mp4")
        XCTAssertEqual(arguments.last, "/tmp/out.mp4")
    }

    func testRawCommandPassedAsSingleQuotedStringAndExecutableStripped() throws {
        let request = try RemoteCommandParser.parse(#"-ffmpeg "ffmpeg -i /tmp/in.mp4 -y /tmp/out.mp4""#)
        guard case .rawFFmpeg(let arguments, let input, let output) = request else {
            return XCTFail("expected raw command")
        }
        XCTAssertEqual(Array(arguments.prefix(5)), ["-hide_banner", "-nostdin", "-progress", "pipe:1", "-nostats"])
        XCTAssertEqual(arguments.filter { $0 == "-y" }.count, 1)
        XCTAssertFalse(arguments.contains("ffmpeg"))
        XCTAssertEqual(input, "/tmp/in.mp4")
        XCTAssertEqual(output, "/tmp/out.mp4")
    }

    func testInvalidCommandsThrow() {
        XCTAssertThrowsError(try RemoteCommandParser.parse(""))
        XCTAssertThrowsError(try RemoteCommandParser.parse("-i /tmp/in.mp4")) // preset missing
        XCTAssertThrowsError(try RemoteCommandParser.parse("-3fui_file /tmp/p.json")) // input missing
        XCTAssertThrowsError(try RemoteCommandParser.parse("-ffmpeg -i /tmp/in.mp4 -f null -"))
        XCTAssertThrowsError(try RemoteCommandParser.parse(#"-i "/tmp/unterminated"#))
    }
}

final class PluginScannerTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("ffmpegfreeui-plugins-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makePlugin(folder: String, manifest: [String: Any], executable: String = "run.sh", makeExecutable: Bool = true) throws {
        let pluginDir = directory.appendingPathComponent(folder, isDirectory: true)
        try FileManager.default.createDirectory(at: pluginDir, withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted])
        try data.write(to: pluginDir.appendingPathComponent("plugin.json"))
        if makeExecutable {
            let url = pluginDir.appendingPathComponent(executable)
            try Data("#!/bin/sh\necho plugin\n".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
    }

    func testScanFindsValidPluginsAndReportsErrors() throws {
        try makePlugin(folder: "a-good", manifest: [
            "id": "com.example.good", "name": "Good Plugin", "version": "1.2.0",
            "description": "test", "executable": "run.sh", "arguments": ["{input}", "{output}"],
        ])
        try makePlugin(folder: "b-missing-exe", manifest: [
            "id": "com.example.missing", "name": "Missing", "executable": "run.sh",
        ], makeExecutable: false)
        try makePlugin(folder: "c-escape", manifest: [
            "id": "com.example.escape", "name": "Escape", "executable": "../outside.sh",
        ])
        try makePlugin(folder: "d-absolute", manifest: [
            "id": "com.example.abs", "name": "Abs", "executable": "/bin/sh",
        ])
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("e-no-manifest"), withIntermediateDirectories: true)

        let result = PluginScanner.scan(directory: directory)
        XCTAssertEqual(result.plugins.count, 1)
        XCTAssertEqual(result.plugins.first?.manifest.id, "com.example.good")
        XCTAssertEqual(result.plugins.first?.displayName, "Good Plugin")
        XCTAssertEqual(result.plugins.first?.executableURL.lastPathComponent, "run.sh")
        XCTAssertEqual(result.errors.count, 4)
        XCTAssertTrue(result.errors.contains { $0.contains("找不到可执行文件") })
        XCTAssertTrue(result.errors.contains { $0.contains("跳出插件目录") })
        XCTAssertTrue(result.errors.contains { $0.contains("相对路径") })
        XCTAssertTrue(result.errors.contains { $0.contains("缺少 plugin.json") })
    }

    func testArgumentTemplateExpansion() {
        let input = URL(fileURLWithPath: "/tmp/in put.mp4")
        let output = URL(fileURLWithPath: "/tmp/out put.mp4")
        let templated = PluginManifest(id: "x", name: "X", executable: "run.sh", arguments: ["--in", "{input}", "--out={output}", "--", "{extra}", "--done"])
        let args = PluginScanner.buildArguments(manifest: templated, inputURL: input, outputURL: output, extraArguments: ["--quality", "high"])
        XCTAssertEqual(args, ["--in", "/tmp/in put.mp4", "--out=/tmp/out put.mp4", "--", "--quality", "high", "--done"])

        let defaultManifest = PluginManifest(id: "x", name: "X", executable: "run.sh")
        XCTAssertEqual(PluginScanner.buildArguments(manifest: defaultManifest, inputURL: input, outputURL: output, extraArguments: ["--flag"]), ["/tmp/in put.mp4", "/tmp/out put.mp4", "--flag"])

        let noExtraPlaceholder = PluginManifest(id: "x", name: "X", executable: "run.sh", arguments: ["{input}", "{output}"])
        XCTAssertEqual(PluginScanner.buildArguments(manifest: noExtraPlaceholder, inputURL: input, outputURL: output, extraArguments: ["a", "b"]), ["/tmp/in put.mp4", "/tmp/out put.mp4", "a", "b"])
        let step = PluginScanner.makeStep(manifest: defaultManifest, inputURL: input, outputURL: output, extraArguments: [])
        XCTAssertNil(step.executablePath)
        XCTAssertTrue(step.writesOutput)
    }

    func testWriteReadmeDoesNotOverwriteExisting() throws {
        try PluginScanner.writeReadme(to: directory)
        let url = directory.appendingPathComponent("README.md")
        XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).contains("plugin.json"))
        try "custom".write(to: url, atomically: true, encoding: .utf8)
        try PluginScanner.writeReadme(to: directory)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "custom")
    }
}
