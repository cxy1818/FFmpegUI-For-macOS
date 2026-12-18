import XCTest
@testable import FFmpegFreeUICore

final class WindowsPresetImporterTests: XCTestCase {
    func testImportsCommonSoftwarePreset() throws {
        let object: [String: Any] = [
            "预设备注": "来自 Windows 的 x265 预设",
            "视频参数_编码器_具体编码": "libx265",
            "视频参数_编码器_编码预设": "slow",
            "视频参数_编码器_配置文件": "main10",
            "视频参数_色彩管理_像素格式": "yuv420p10le",
            "视频参数_比特率_控制方式": 0,
            "视频参数_质量控制_值": "23",
            "音频参数_编码器_代号": "opus.libopus",
            "音频参数_比特率": "160k",
            "输出容器": "mkv",
            "视频参数_烧录字幕_字体文件夹": "/windows/fonts",
        ]
        let data = try JSONSerialization.data(withJSONObject: object)
        let result = try WindowsPresetImporter.importPreset(data: data, filename: "x265-windows.json")
        XCTAssertEqual(result.preset.name, "x265-windows")
        XCTAssertFalse(result.preset.isBuiltin)
        XCTAssertEqual(result.preset.video.codec, .libx265)
        XCTAssertEqual(result.preset.video.preset, "slow")
        XCTAssertEqual(result.preset.video.profile, "main10")
        XCTAssertEqual(result.preset.video.pixelFormat, "yuv420p10le")
        XCTAssertEqual(result.preset.video.quality, 23)
        XCTAssertEqual(result.preset.audio.codec, .libopus)
        XCTAssertEqual(result.preset.audio.bitrate, "160k")
        XCTAssertEqual(result.preset.output.format, .matroska)
        XCTAssertTrue(result.warnings.count > 0) // unsupported keys summary
    }

    func testMapsWindowsHardwareEncodersToMac() throws {
        let object: [String: Any] = [
            "视频参数_编码器_具体编码": "hevc_nvenc",
            "视频参数_比特率_控制方式": 1,
            "视频参数_比特率_基础": "8M",
            "音频参数_编码器_代号": "audio.disable",
            "输出容器": "mp4",
        ]
        let data = try JSONSerialization.data(withJSONObject: object)
        let result = try WindowsPresetImporter.importPreset(data: data)
        XCTAssertEqual(result.preset.video.codec, .hevcVideoToolbox)
        XCTAssertEqual(result.preset.video.rateControl, .bitrate)
        XCTAssertEqual(result.preset.video.bitrate, "8M")
        XCTAssertEqual(result.preset.audio.codec, .disabled)
        XCTAssertEqual(result.preset.output.format, .mp4)
        XCTAssertTrue(result.warnings.contains { $0.contains("hevc_nvenc") })
    }

    func testMapsCRFToHardwareQualityWithWarning() throws {
        let object: [String: Any] = [
            "视频参数_编码器_具体编码": "av1_nvenc",
            "视频参数_质量控制_值": "30",
            "音频参数_编码器_代号": "aac.mediafoundation",
            "音频参数_比特率": "192k",
            "输出容器": "mp4",
        ]
        let data = try JSONSerialization.data(withJSONObject: object)
        let result = try WindowsPresetImporter.importPreset(data: data)
        XCTAssertEqual(result.preset.video.codec, .libsvtav1)
        XCTAssertEqual(result.preset.video.quality, 30)
        XCTAssertEqual(result.preset.audio.codec, .aacAt)
        XCTAssertTrue(result.warnings.contains { $0.contains("av1_nvenc") })
        XCTAssertTrue(result.warnings.contains { $0.contains("aac.mediafoundation") })
    }

    func testRejectsNonObjectJSON() {
        XCTAssertThrowsError(try WindowsPresetImporter.importPreset(data: Data("[]".utf8)))
    }
}

final class IntegrationBuilderTests: XCTestCase {
    func testMergeWritesEscapedConcatList() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ffmpegfreeui-merge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let one = directory.appendingPathComponent("one's clip.mp4")
        let two = directory.appendingPathComponent("two.mp4")
        try Data().write(to: one)
        try Data().write(to: two)
        let list = directory.appendingPathComponent("list.txt")
        let output = directory.appendingPathComponent("merged.mp4")
        let step = try IntegrationBuilder.merge(inputs: [one, two], outputURL: output, listURL: list, format: .mp4)
        let text = try String(contentsOf: list, encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("ffconcat version 1.0\n"))
        XCTAssertTrue(text.contains("file '\(one.path.replacingOccurrences(of: "'", with: "'\\''"))'"))
        XCTAssertTrue(step.arguments.contains("concat"))
        XCTAssertEqual(Array(step.arguments.suffix(3)), ["-f", "mp4", output.path])
        XCTAssertTrue(step.arguments.contains("-safe"))
        XCTAssertTrue(step.arguments.contains("copy"))
    }

    func testMergeRejectsWrongExtension() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ffmpegfreeui-merge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = dir.appendingPathComponent("a.mp4")
        let b = dir.appendingPathComponent("b.mp4")
        try Data().write(to: a); try Data().write(to: b)
        XCTAssertThrowsError(try IntegrationBuilder.merge(inputs: [a, b], outputURL: dir.appendingPathComponent("out.mkv"), listURL: dir.appendingPathComponent("l.txt"), format: .mp4))
    }

    func testMuxMapsSubtitleAndAudioFromAllInputs() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ffmpegfreeui-mux-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let video = dir.appendingPathComponent("v.mp4")
        let audio = dir.appendingPathComponent("a.m4a")
        let subs = dir.appendingPathComponent("s.ass")
        try Data().write(to: video); try Data().write(to: audio); try Data().write(to: subs)
        let output = dir.appendingPathComponent("out.mkv")
        let step = try IntegrationBuilder.mux(base: video, extras: [audio, subs], outputURL: output, format: .matroska)
        let args = step.arguments
        XCTAssertEqual(args.filter { $0 == "-i" }.count, 3)
        XCTAssertEqual(args.filter { $0 == "-map" }.count, 1 + 2 * 3)
        XCTAssertTrue(args.contains("0:v?"))
        XCTAssertTrue(args.contains("0:a?"))
        XCTAssertTrue(args.contains("0:s?"))
        XCTAssertTrue(args.contains("2:s?"))
        XCTAssertTrue(args.contains("copy"))
        XCTAssertFalse(args.contains("+faststart"))
        XCTAssertEqual(Array(args.suffix(3)), ["-f", "matroska", output.path])
    }

    func testExtractPlansChooseExtensionsAndOrdinals() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ffmpegfreeui-extract-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let input = dir.appendingPathComponent("Movie Name.mkv")
        try Data().write(to: input)
        let info = MediaInfo(
            duration: 120,
            streams: [
                MediaStream(index: 0, codecType: "video", codecName: "hevc", width: 1920, height: 1080),
                MediaStream(index: 1, codecType: "audio", codecName: "aac", channels: 2),
                MediaStream(index: 2, codecType: "audio", codecName: "opus", channels: 2),
                MediaStream(index: 3, codecType: "subtitle", codecName: "ass", language: "chi"),
                MediaStream(index: 4, codecType: "audio", codecName: "mp3"),
            ]
        )
        let plans = try IntegrationBuilder.extractPlans(inputURL: input, info: info, selectedStreamIDs: [0, 1, 2, 3, 4], outputDirectory: dir)
        XCTAssertEqual(plans.count, 5)
        let byStream = Dictionary(uniqueKeysWithValues: plans.map { ($0.stream.index, $0) })
        XCTAssertEqual(byStream[0]?.outputURL.lastPathComponent, "Movie Name.v1.mkv")
        XCTAssertEqual(byStream[0]?.outputURL.pathExtension, "mkv")
        XCTAssertEqual(byStream[1]?.outputURL.lastPathComponent, "Movie Name.a1.m4a")
        XCTAssertEqual(byStream[2]?.outputURL.lastPathComponent, "Movie Name.a2.mka")
        XCTAssertEqual(byStream[3]?.outputURL.lastPathComponent, "Movie Name.s1.mks")
        XCTAssertEqual(byStream[4]?.outputURL.lastPathComponent, "Movie Name.a3.mp3")
        XCTAssertTrue(byStream[2]?.step.arguments.contains("0:a:1") == true)
        XCTAssertTrue(byStream[3]?.step.arguments.contains("0:s:0") == true)
        XCTAssertEqual(byStream[1]?.step.arguments.suffix(2), ["ipod", byStream[1]!.outputURL.path])

        let subset = try IntegrationBuilder.extractPlans(inputURL: input, info: info, selectedStreamIDs: [3], outputDirectory: dir)
        XCTAssertEqual(subset.count, 1)
    }
}
