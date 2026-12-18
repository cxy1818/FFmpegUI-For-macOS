import XCTest
@testable import FFmpegFreeUICore

final class CommandBuilderTests: XCTestCase {
    private func makeInput(_ name: String = "input clip.mp4") -> URL {
        URL(fileURLWithPath: "/tmp/\(name)")
    }

    func testDefaultHEVCHardwareCommand() throws {
        let preset = BuiltinPresets.hevcHardware
        let input = URL(fileURLWithPath: "/tmp/示例 视频.mp4")
        let output = URL(fileURLWithPath: "/tmp/示例 视频_encoded.mp4")
        let built = try CommandBuilder.build(preset: preset, inputURL: input, outputURL: output)
        XCTAssertEqual(built.steps.count, 1)
        let args = built.steps[0].arguments
        XCTAssertEqual(Array(args.prefix(6)), ["-hide_banner", "-nostdin", "-y", "-progress", "pipe:1", "-nostats"])
        XCTAssertTrue(args.contains("-i"))
        XCTAssertEqual(value(after: "-i", in: args), input.path)
        XCTAssertEqual(value(after: "-c:v", in: args), "hevc_videotoolbox")
        XCTAssertEqual(value(after: "-q:v", in: args), "65")
        XCTAssertEqual(value(after: "-c:a", in: args), "aac_at")
        XCTAssertEqual(value(after: "-b:a", in: args), "192k")
        XCTAssertEqual(value(after: "-tag:v", in: args), "hvc1")
        XCTAssertEqual(value(after: "-movflags", in: args), "+faststart")
        XCTAssertEqual(value(after: "-f", in: args), "mp4")
        XCTAssertEqual(args.last, output.path)
        XCTAssertFalse(args.contains("-b:v"))
        XCTAssertFalse(args.joined(separator: " ").contains("nvenc"))
    }

    func testX264CRFWithFiltersAndExtraArguments() throws {
        var preset = BuiltinPresets.x264Compatible
        preset.video = VideoCodec.libx264.defaultSettings
        preset.video.quality = 21
        preset.video.preset = "slow"
        preset.video.profile = "high"
        preset.video.pixelFormat = "yuv420p"
        preset.frame = FrameSettings()
        preset.frame.scaleEnabled = true
        preset.frame.width = 1920
        preset.frame.height = 1080
        preset.frame.fpsEnabled = true
        preset.frame.fps = 29.97
        preset.frame.rotation = .clockwise90
        preset.frame.flipHorizontal = true
        preset.filters.denoise = .medium
        preset.filters.sharpenEnabled = true
        preset.filters.sharpen = .light
        preset.filters.extraVideoFilter = "eq=contrast=1.05:saturation=1.08"
        preset.filters.extraArguments = "-maxrate 12M -bufsize '24M'"
        preset.output.format = .matroska

        let input = URL(fileURLWithPath: "/tmp/a b.mov")
        let output = URL(fileURLWithPath: "/tmp/out.mkv")
        let built = try CommandBuilder.build(preset: preset, inputURL: input, outputURL: output)
        let args = built.steps[0].arguments

        let graph = try XCTUnwrap(value(after: "-vf", in: args))
        let parts = graph.split(separator: ",").map(String.init)
        XCTAssertEqual(parts[0], "scale=1920:1080:force_original_aspect_ratio=decrease:force_divisible_by=2")
        XCTAssertEqual(parts[1], "fps=29.97")
        XCTAssertEqual(parts[2], "transpose=1")
        XCTAssertEqual(parts[3], "hflip")
        XCTAssertEqual(parts[4], "hqdn3d=4:3:6:4.5")
        XCTAssertTrue(parts[5].hasPrefix("unsharp=5:5:"))
        XCTAssertEqual(parts[6], "eq=contrast=1.05:saturation=1.08")

        XCTAssertEqual(value(after: "-c:v", in: args), "libx264")
        XCTAssertEqual(value(after: "-preset", in: args), "slow")
        XCTAssertEqual(value(after: "-crf", in: args), "21")
        XCTAssertEqual(value(after: "-profile:v", in: args), "high")
        XCTAssertEqual(value(after: "-pix_fmt", in: args), "yuv420p")
        XCTAssertTrue(args.contains("-maxrate"))
        XCTAssertEqual(value(after: "-maxrate", in: args), "12M")
        XCTAssertEqual(value(after: "-bufsize", in: args), "24M")
        XCTAssertFalse(args.contains("-tag:v"))
        XCTAssertFalse(args.contains("+faststart"))
        XCTAssertEqual(value(after: "-f", in: args), "matroska")
    }

    func testVideoToolboxBitrateOptions() throws {
        var preset = BuiltinPresets.hevcHardware
        preset.video.rateControl = .bitrate
        preset.video.bitrate = "12M"
        preset.video.allowSoftwareFallback = true
        preset.video.speedMode = .speed
        preset.video.hardwareDecode = true
        preset.audio.codec = .disabled
        preset.output.format = .mov

        let built = try CommandBuilder.build(
            preset: preset,
            inputURL: URL(fileURLWithPath: "/tmp/in.mp4"),
            outputURL: URL(fileURLWithPath: "/tmp/out.mov")
        )
        let args = built.steps[0].arguments
        XCTAssertEqual(value(after: "-hwaccel", in: args), "videotoolbox")
        XCTAssertLessThan(args.firstIndex(of: "-hwaccel")!, args.firstIndex(of: "-i")!)
        XCTAssertFalse(args.contains("-q:v"))
        XCTAssertEqual(value(after: "-b:v", in: args), "12M")
        XCTAssertEqual(value(after: "-allow_sw", in: args), "1")
        XCTAssertEqual(value(after: "-prio_speed", in: args), "1")
        XCTAssertTrue(args.contains("-an"))
        XCTAssertEqual(value(after: "-f", in: args), "mov")
    }

    func testProResProfiles() throws {
        var preset = BuiltinPresets.proresHardware
        preset.video.profile = "hq"
        let vt = try CommandBuilder.build(preset: preset, inputURL: makeInput(), outputURL: URL(fileURLWithPath: "/tmp/out.mov"))
        XCTAssertEqual(value(after: "-c:v", in: vt.steps[0].arguments), "prores_videotoolbox")
        XCTAssertEqual(value(after: "-profile:v", in: vt.steps[0].arguments), "hq")
        XCTAssertFalse(vt.steps[0].arguments.contains("-q:v"))
        XCTAssertFalse(vt.steps[0].arguments.contains("-b:v"))

        var ks = preset
        ks.video.codec = .proresKS
        ks.video.profile = "4444"
        ks.audio.codec = .copy
        let prores = try CommandBuilder.build(preset: ks, inputURL: makeInput(), outputURL: URL(fileURLWithPath: "/tmp/out.mov"))
        XCTAssertEqual(value(after: "-c:v", in: prores.steps[0].arguments), "prores_ks")
        XCTAssertEqual(value(after: "-profile:v", in: prores.steps[0].arguments), "4")
        XCTAssertEqual(value(after: "-c:a", in: prores.steps[0].arguments), "copy")
        XCTAssertFalse(prores.steps[0].arguments.contains("-tag:v"))
    }

    func testTwoPassBitrateProducesAnalysisStep() throws {
        var preset = BuiltinPresets.x265Quality
        preset.video.rateControl = .bitrate
        preset.video.bitrate = "6000k"
        preset.video.twoPass = true
        preset.audio.codec = .aacAt
        let passDir = URL(fileURLWithPath: "/tmp/pass dir", isDirectory: true)
        let output = URL(fileURLWithPath: "/tmp/two pass.mp4")
        let built = try CommandBuilder.build(
            preset: preset,
            inputURL: makeInput(),
            outputURL: output,
            passLogDirectory: passDir
        )
        XCTAssertEqual(built.steps.count, 2)
        let first = built.steps[0]
        XCTAssertTrue(first.isNullOutput)
        XCTAssertEqual(value(after: "-pass", in: first.arguments), "1")
        XCTAssertEqual(value(after: "-passlogfile", in: first.arguments), passDir.appendingPathComponent("ffmpeg-free-ui-pass").path)
        XCTAssertEqual(Array(first.arguments.suffix(3)), ["-f", "null", "/dev/null"])
        XCTAssertTrue(first.arguments.contains("-an"))
        XCTAssertFalse(first.arguments.contains(output.path))

        let second = built.steps[1]
        XCTAssertEqual(value(after: "-pass", in: second.arguments), "2")
        XCTAssertEqual(value(after: "-b:v", in: second.arguments), "6000k")
        XCTAssertEqual(value(after: "-c:a", in: second.arguments), "aac_at")
        XCTAssertEqual(second.arguments.last, output.path)
    }

    func testTwoPassIgnoredForQualityMode() throws {
        var preset = BuiltinPresets.x265Quality
        preset.video.twoPass = true
        let built = try CommandBuilder.build(preset: preset, inputURL: makeInput(), outputURL: URL(fileURLWithPath: "/tmp/out.mp4"))
        XCTAssertEqual(built.steps.count, 1)
    }

    func testClipArguments() throws {
        var preset = BuiltinPresets.hevcHardware
        preset.clip.enabled = true
        preset.clip.start = "00:00:01.500"
        preset.clip.end = "00:00:05.000"
        let input = URL(fileURLWithPath: "/tmp/in.mp4")
        let built = try CommandBuilder.build(preset: preset, inputURL: input, outputURL: URL(fileURLWithPath: "/tmp/out.mp4"))
        let args = built.steps[0].arguments
        XCTAssertEqual(value(after: "-ss", in: args), "1.5")
        XCTAssertEqual(value(after: "-t", in: args), "3.5")
        XCTAssertLessThan(args.firstIndex(of: "-ss")!, args.firstIndex(of: "-i")!)
        XCTAssertGreaterThan(args.firstIndex(of: "-t")!, args.firstIndex(of: "-i")!)
    }

    func testInvalidClipRejected() {
        var preset = BuiltinPresets.hevcHardware
        preset.clip.enabled = true
        preset.clip.start = "00:05"
        preset.clip.end = "00:02"
        XCTAssertThrowsError(try CommandBuilder.build(preset: preset, inputURL: makeInput(), outputURL: URL(fileURLWithPath: "/tmp/out.mp4"))) { error in
            XCTAssertEqual(error as? CommandBuilderError, .clipEndBeforeStart)
        }

        preset.clip.start = "not a time"
        XCTAssertThrowsError(try CommandBuilder.build(preset: preset, inputURL: makeInput(), outputURL: URL(fileURLWithPath: "/tmp/out.mp4")))
    }

    func testCopyRejectsFilters() {
        var preset = BuiltinPresets.remuxCopy
        preset.frame.scaleEnabled = true
        preset.frame.width = 1280
        preset.frame.height = 720
        XCTAssertThrowsError(try CommandBuilder.build(preset: preset, inputURL: makeInput(), outputURL: URL(fileURLWithPath: "/tmp/out.mkv"))) { error in
            XCTAssertEqual(error as? CommandBuilderError, .videoFiltersWithStreamCopy)
        }
    }

    func testAudioOnlyContainerRequiresDisabledVideo() {
        var preset = BuiltinPresets.audioAAC
        preset.video = BuiltinPresets.hevcHardware.video
        XCTAssertThrowsError(try CommandBuilder.build(preset: preset, inputURL: makeInput(), outputURL: URL(fileURLWithPath: "/tmp/out.m4a"))) { error in
            XCTAssertEqual(error as? CommandBuilderError, .audioOnlyContainerNeedsVideoDisabled(.m4a))
        }
    }

    func testDisabledVideoAndAudioRejected() {
        var preset = BuiltinPresets.audioAAC
        preset.audio.codec = .disabled
        XCTAssertThrowsError(try CommandBuilder.build(preset: preset, inputURL: makeInput(), outputURL: URL(fileURLWithPath: "/tmp/out.m4a"))) { error in
            XCTAssertEqual(error as? CommandBuilderError, .noOutputStreams)
        }
    }

    func testInvalidBitrateRejected() {
        var preset = BuiltinPresets.hevcHardware
        preset.video.rateControl = .bitrate
        preset.video.bitrate = "8MB/s; rm -rf /"
        XCTAssertThrowsError(try CommandBuilder.build(preset: preset, inputURL: makeInput(), outputURL: URL(fileURLWithPath: "/tmp/out.mp4"))) { error in
            XCTAssertEqual(error as? CommandBuilderError, .invalidBitrate("8MB/s; rm -rf /"))
        }
    }

    func testSubtitleFilterEscapingAndStyling() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ffmpegfreeui-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let subtitle = directory.appendingPathComponent("字幕 [test]'s.srt")
        try "1\n00:00:00,000 --> 00:00:01,000\nHello\n".write(to: subtitle, atomically: true, encoding: .utf8)

        var preset = BuiltinPresets.hevcHardware
        preset.filters.burnSubtitles.enabled = true
        preset.filters.burnSubtitles.filePath = subtitle.path
        preset.filters.burnSubtitles.fontName = "PingFang SC"
        preset.filters.burnSubtitles.fontSize = 26
        let built = try CommandBuilder.build(preset: preset, inputURL: makeInput(), outputURL: URL(fileURLWithPath: "/tmp/out.mp4"))
        let graph = try XCTUnwrap(value(after: "-vf", in: built.steps[0].arguments))
        XCTAssertTrue(graph.hasPrefix("subtitles="))
        XCTAssertTrue(graph.contains("\\ "))
        XCTAssertTrue(graph.contains("\\["))
        XCTAssertTrue(graph.contains("\\'"))
        XCTAssertTrue(graph.contains("force_style='FontName=PingFang SC,FontSize=26'"))
    }

    func testCapabilitiesMissingEncoderFails() {
        var preset = BuiltinPresets.svtAV1Archive
        preset.video.codec = .libsvtav1
        let caps = FFmpegCapabilities(version: "ffmpeg version test", encoders: ["libx264", "aac_at"])
        XCTAssertThrowsError(try CommandBuilder.build(preset: preset, inputURL: makeInput(), outputURL: URL(fileURLWithPath: "/tmp/out.mkv"), capabilities: caps)) { error in
            XCTAssertEqual(error as? CommandBuilderError, .encoderUnavailable("libsvtav1"))
        }
    }

    func testFFV1AndSubtitleOverride() throws {
        var preset = BuiltinPresets.x265Quality
        preset.video = VideoCodec.ffv1.defaultSettings
        preset.audio = .init(codec: .flac)
        preset.output.format = .matroska
        preset.output.removeSubtitles = true
        preset.filters.extraArguments = "-metadata title='测试 视频'"
        let built = try CommandBuilder.build(preset: preset, inputURL: makeInput(), outputURL: URL(fileURLWithPath: "/tmp/out.mkv"))
        let args = built.steps[0].arguments
        XCTAssertEqual(value(after: "-c:v", in: args), "ffv1")
        XCTAssertEqual(value(after: "-level", in: args), "3")
        XCTAssertEqual(value(after: "-c:a", in: args), "flac")
        XCTAssertTrue(args.contains("-sn"))
        XCTAssertEqual(value(after: "-metadata", in: args), "title=测试 视频")
    }

    func testShellDisplayQuotesOnlyWhenNeeded() {
        let display = ArgumentTokenizer.shellDisplay(["ffmpeg", "-i", "/tmp/a b.mp4", "-metadata", "title=it's"])
        XCTAssertEqual(display, "ffmpeg -i '/tmp/a b.mp4' -metadata 'title=it'\\''s'")
    }

    private func value(after flag: String, in args: [String]) -> String? {
        guard let index = args.firstIndex(of: flag), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }
}

final class FFmpegProbeParsingTests: XCTestCase {
    func testMuxersAndEncodersParsingMatchesModernFFmpegLayout() {
        let muxers = """
        Formats:
         D.. = Demuxing supported
         .E. = Muxing supported
         ..d = Is a device
         ---
          E  3g2             3GP2 (3GPP2 file format)
          E  mp4             MP4 (MPEG-4 Part 14)
         D   mov,mp4,m4a,3gp,3g2,mj2 QuickTime / MOV
         DE matroska          Matroska
         Ed audiotoolbox     AudioToolbox output device
         D.  image2          image2 sequence
        """
        let parsed = FFmpegProbe.parseMuxerList(muxers)
        XCTAssertTrue(parsed.contains("mp4"))
        XCTAssertTrue(parsed.contains("matroska"))
        XCTAssertTrue(parsed.contains("3g2"))
        XCTAssertTrue(parsed.contains("audiotoolbox"))
        XCTAssertFalse(parsed.contains("mov,mp4,m4a,3gp,3g2,mj2"))
        XCTAssertFalse(parsed.contains("image2"))
        XCTAssertFalse(parsed.contains("="))

        let encoders = """
        Encoders:
         V..... = Video
         ------
         V....D libx264              libx264 H.264 / AVC
         V..... h264_videotoolbox    VideoToolbox H.264 Encoder
         A....D aac_at               aac (AudioToolbox)
         A....D libopus              libopus Opus
        """
        let parsedEncoders = FFmpegProbe.parseCodecList(encoders)
        XCTAssertEqual(parsedEncoders, ["libx264", "h264_videotoolbox", "aac_at", "libopus"])
    }

    func testFilterAndPixelFormatParsing() {
        let filters = """
        Filters:
          T.. = Timeline support
          .S. = Slice threading
          ..C = Command support
          A = Audio input/output
          V = Video input/output
         ... scale             V->V       Scale the input video size and/or convert the image format.
         T.. subtitles         V->V       Render text subtitles onto input video using the libass library.
         ... hqdn3d            V->V       Apply a high-quality 3D denoise filter.
        """
        let parsedFilters = FFmpegProbe.parseFilterList(filters)
        XCTAssertEqual(parsedFilters, ["scale", "subtitles", "hqdn3d"])

        let pix = """
        Pixel formats:
        IO... yuv420p                3             12      8-8-8
        IO... p010le                 3             24      10-10-10
        I.... gray                   1              8      8
        HB... videotoolbox          0
        """
        let parsedPix = FFmpegProbe.parsePixelFormatList(pix)
        XCTAssertTrue(parsedPix.contains("yuv420p"))
        XCTAssertTrue(parsedPix.contains("p010le"))
        XCTAssertFalse(parsedPix.contains("="))
    }
}

final class ArgumentTokenizerTests: XCTestCase {
    func testSimpleAndQuotedTokens() throws {
        XCTAssertEqual(try ArgumentTokenizer.tokenize("-maxrate 12M -metadata title='hello world'"), ["-maxrate", "12M", "-metadata", "title=hello world"])
        XCTAssertEqual(try ArgumentTokenizer.tokenize(#"-vf "scale=1280:720" -metadata note=a\ b"#), ["-vf", "scale=1280:720", "-metadata", "note=a b"])
        XCTAssertEqual(try ArgumentTokenizer.tokenize("  "), [])
    }

    func testUnterminatedQuoteThrows() {
        XCTAssertThrowsError(try ArgumentTokenizer.tokenize("-metadata title='oops"))
        XCTAssertThrowsError(try ArgumentTokenizer.tokenize("abc\\"))
    }
}

final class TimecodeTests: XCTestCase {
    func testParseFormats() {
        XCTAssertEqual(Timecode.parse("90"), 90)
        XCTAssertEqual(Timecode.parse("01:30"), 90)
        XCTAssertEqual(Timecode.parse("00:01:30.500"), 90.5)
        XCTAssertNil(Timecode.parse(""))
        XCTAssertNil(Timecode.parse("1:2:3:4"))
        XCTAssertNil(Timecode.parse("abc"))
        XCTAssertNil(Timecode.parse("-1"))
    }

    func testFormatAndCompact() {
        XCTAssertEqual(Timecode.format(90.5), "00:01:30.500")
        XCTAssertEqual(Timecode.compact(90), "01:30")
        XCTAssertEqual(Timecode.compact(3661), "1:01:01")
        XCTAssertEqual(Timecode.compact(nil), "--:--")
    }
}

final class OutputPlannerTests: XCTestCase {
    func testTemplateTokens() throws {
        var preset = BuiltinPresets.hevcHardware
        preset.output.format = .matroska
        preset.output.filenameTemplate = "{name}_{codec}_{date}_{time}"
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let stem = try OutputPlanner.renderedStem(template: preset.output.filenameTemplate, preset: preset, baseName: "我的 视频", date: date)
        let calendar = Calendar(identifier: .gregorian)
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let dateString = String(format: "%04d%02d%02d", components.year!, components.month!, components.day!)
        let timeString = String(format: "%02d%02d%02d", components.hour!, components.minute!, components.second!)
        XCTAssertEqual(stem, "我的 视频_hevc_videotoolbox_\(dateString)_\(timeString)")

        preset.output.filenameTemplate = "../bad/name:with*colon"
        let sanitized = try OutputPlanner.renderedStem(template: preset.output.filenameTemplate, preset: preset, baseName: "x", date: date)
        XCTAssertFalse(sanitized.contains("/"))
        XCTAssertFalse(sanitized.contains(":"))
    }

    func testAudioOnlyToken() throws {
        let stem = try OutputPlanner.renderedStem(template: "{name}_{codec}", preset: BuiltinPresets.audioAAC, baseName: "song", date: Date())
        XCTAssertEqual(stem, "song_audio")
    }

    func testUniqueOutputPath() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ffmpegfreeui-output-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let preferred = directory.appendingPathComponent("video_encoded.mp4")
        XCTAssertEqual(OutputPlanner.availableOutputURL(preferred: preferred, overwrite: false).lastPathComponent, "video_encoded.mp4")
        try Data().write(to: preferred)
        XCTAssertEqual(OutputPlanner.availableOutputURL(preferred: preferred, overwrite: false).lastPathComponent, "video_encoded (2).mp4")
        XCTAssertEqual(OutputPlanner.availableOutputURL(preferred: preferred, overwrite: true), preferred)
        try Data().write(to: directory.appendingPathComponent("video_encoded (2).mp4"))
        XCTAssertEqual(OutputPlanner.availableOutputURL(preferred: preferred, overwrite: false).lastPathComponent, "video_encoded (3).mp4")
    }

    func testCustomDirectoryRequired() {
        var preset = BuiltinPresets.hevcHardware
        preset.output.location = .custom
        preset.output.directory = ""
        XCTAssertThrowsError(try OutputPlanner.outputURL(for: preset, inputURL: URL(fileURLWithPath: "/tmp/in.mp4")))
    }
}
