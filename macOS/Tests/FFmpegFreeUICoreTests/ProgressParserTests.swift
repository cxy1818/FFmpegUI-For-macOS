import XCTest
@testable import FFmpegFreeUICore

final class ProgressParserTests: XCTestCase {
    func testParsesProgressBlock() {
        var parser = FFmpegProgressParser()
        let lines = [
            "frame=240",
            "fps=59.94",
            "bitrate=8123.4kbits/s",
            "total_size=1048576",
            "out_time_us=4000000",
            "out_time_ms=4000000",
            "out_time=00:00:04.000000",
            "dup_frames=0",
            "drop_frames=0",
            "speed=1.25x",
            "progress=continue",
        ]
        var snapshot: FFmpegProgress?
        for line in lines {
            if let value = parser.consume(line: line) { snapshot = value }
        }
        let progress = snapshot
        XCTAssertEqual(progress?.frame, 240)
        XCTAssertEqual(progress?.fps, 59.94)
        XCTAssertEqual(progress?.bitrate, "8123.4kbits/s")
        XCTAssertEqual(progress?.totalSize, 1_048_576)
        XCTAssertEqual(progress?.outTime ?? -1, 4.0, accuracy: 0.0001)
        XCTAssertEqual(progress?.speed ?? -1, 1.25, accuracy: 0.0001)
        XCTAssertEqual(progress?.isEnd, false)
        XCTAssertFalse(parser.sawEnd)
    }

    func testEndMarkerAndOutTimeFallback() {
        var parser = FFmpegProgressParser()
        XCTAssertNil(parser.consume(line: "out_time=00:01:02.500000"))
        XCTAssertNil(parser.consume(line: "speed=N/A"))
        XCTAssertNil(parser.consume(line: "bitrate=N/A"))
        let snapshot = parser.consume(line: "progress=end")
        XCTAssertEqual(snapshot?.isEnd, true)
        XCTAssertEqual(snapshot?.outTime ?? -1, 62.5, accuracy: 0.0001)
        XCTAssertNil(snapshot?.speed)
        XCTAssertNil(snapshot?.bitrate)
        XCTAssertTrue(parser.sawEnd)
        // out_time_us takes precedence when it appears before out_time.
        XCTAssertNil(parser.consume(line: "out_time_us=7000000"))
        XCTAssertNil(parser.consume(line: "out_time=00:00:09.000000"))
        let second = parser.consume(line: "progress=continue")
        // FFmpeg emits out_time_us and out_time in the same block; out_time is applied last.
        XCTAssertEqual(second?.outTime ?? -1, 9.0, accuracy: 0.0001)
    }

    func testIncrementalLineDecoderHandlesSplitChunksAndCRLF() {
        var decoder = IncrementalLineDecoder()
        XCTAssertEqual(decoder.append(Data("frame=1\r\nfp".utf8)), ["frame=1"])
        XCTAssertEqual(decoder.append(Data("s=30.0\nprog".utf8)), ["fps=30.0"])
        XCTAssertEqual(decoder.flush(), "prog")
        XCTAssertNil(decoder.flush())
    }

    func testFractionAndOverallProgress() {
        var progress = TaskProgress(stepIndex: 1, stepCount: 2)
        progress.stepFraction = 0.5
        XCTAssertEqual(progress.overallFraction, 0.75, accuracy: 0.0001)
        progress.stepFraction = 3
        XCTAssertEqual(progress.overallFraction, 1.0, accuracy: 0.0001)
    }
}
