import XCTest
import AVFoundation
@testable import ClipHackKit

/// Short-term loudness and the map that colours the waveform by it.
final class LoudnessMapTests: XCTestCase {

    private var workDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cliphack-loudness-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: workDir)
        try super.tearDownWithError()
    }

    // MARK: - Series

    /// A steady signal reads the same loudness in every window, and there is
    /// one window per step from the 30th on.
    func testSeriesOfSteadyEnergyIsFlat() {
        let meanSquare = 0.01
        let series = ShortTermLoudness.series(
            stepEnergies: [Double](repeating: meanSquare * 4800, count: 50),
            stepFrames: [Int](repeating: 4800, count: 50)
        )

        XCTAssertEqual(series.count, 50 - ShortTermLoudness.windowSteps + 1)
        let expected = -0.691 + 10 * log10(meanSquare)
        for value in series { XCTAssertEqual(value, expected, accuracy: 1e-9) }
    }

    /// At 11025 Hz the steps hold 1103 and 1102 frames by turns. Each window
    /// divides by its own frames, so a steady signal still reads flat.
    func testSeriesCountsEachStepsOwnFrames() {
        let ends = (0..<60).map { GatingBlocks.stepEnd($0, sampleRate: 11025) }
        let frames = ends.indices.map { $0 == 0 ? ends[0] : ends[$0] - ends[$0 - 1] }
        XCTAssertEqual(Set(frames), [1102, 1103])

        let series = ShortTermLoudness.series(stepEnergies: frames.map { 0.01 * Double($0) }, stepFrames: frames)

        XCTAssertEqual(series.count, 31)
        for value in series { XCTAssertEqual(value, -20.691, accuracy: 1e-9) }
    }

    /// Under 3 s there is no full window, so no short-term loudness at all.
    func testSeriesShorterThanOneWindowIsEmpty() {
        let count = ShortTermLoudness.windowSteps - 1
        XCTAssertTrue(ShortTermLoudness.series(
            stepEnergies: [Double](repeating: 1, count: count),
            stepFrames: [Int](repeating: 4800, count: count)
        ).isEmpty)
    }

    // MARK: - Map

    /// Buckets wider than a step take the loudest window centred in them, and
    /// the ▼'s bucket is the one its start time plays from.
    func testWideBucketsTakeTheLoudestCentredWindow() throws {
        // At 1000 Hz a step is 100 frames and window i is centred on frame
        // 1500 + 100·i, so with 1000-frame buckets windows 0–4 centre in
        // bucket 1 and 5–14 in bucket 2.
        let series: [Double] = [-30, -20, -25, -22, -24] + [Double](repeating: -40, count: 10)
        let map = try XCTUnwrap(ShortTermLoudness.map(
            series: series, bucketFrames: 1000, bucketCount: 4, sampleRate: 1000, integrated: -23
        ))

        XCTAssertEqual(map.shortTerm[1], -20)
        XCTAssertEqual(map.shortTerm[2], -40)
        XCTAssertEqual(map.bucketSeconds, 1.0)
        XCTAssertEqual(map.relative(1), 3)
        XCTAssertEqual(map.hottestBucket, 1)
        XCTAssertEqual(map.loudestStart, 0.1, accuracy: 1e-9)
    }

    /// A bucket no window centre lands in (the first 1.5 s, the last 1.5 s,
    /// or every other bucket of a short file) takes the nearest window.
    func testEmptyBucketsTakeTheNearestWindow() throws {
        let map = try XCTUnwrap(ShortTermLoudness.map(
            series: [-10, -20, -30], bucketFrames: 50, bucketCount: 80, sampleRate: 1000, integrated: -20
        ))

        XCTAssertEqual(map.shortTerm.count, 80)
        XCTAssertEqual(map.shortTerm.first, -10, "before the first centre: the first window")
        XCTAssertEqual(map.shortTerm.last, -30, "after the last centre: the last window")
        XCTAssertFalse(map.shortTerm.contains(-.infinity))
    }

    /// Nothing to colour against without a gated integrated loudness, or
    /// without a window.
    func testNoMapWithoutIntegratedLoudness() {
        XCTAssertNil(ShortTermLoudness.map(
            series: [-80, -80], bucketFrames: 100, bucketCount: 2, sampleRate: 1000, integrated: -70
        ))
        XCTAssertNil(ShortTermLoudness.map(
            series: [], bucketFrames: 100, bucketCount: 2, sampleRate: 1000, integrated: -20
        ))
    }

    // MARK: - Colour scale

    func testColorScaleClampsToItsRange() {
        XCTAssertEqual(LoudnessColorScale.position(relativeLU: -40), 0)
        XCTAssertEqual(LoudnessColorScale.position(relativeLU: -12), 0)
        XCTAssertEqual(LoudnessColorScale.position(relativeLU: -3), 0.5, accuracy: 1e-9)
        XCTAssertEqual(LoudnessColorScale.position(relativeLU: 6), 1)
        XCTAssertEqual(LoudnessColorScale.position(relativeLU: 20), 1)
    }

    // MARK: - Analyzer

    /// 10 s quiet, 4 s loud, 10 s quiet: the map's loudest start and hottest
    /// bucket sit in the loud stretch, at its level, and the quiet stretches
    /// fall off the cold end. A 1 kHz sine of amplitude A reads
    /// 20·log10(A) − 3.01 LUFS in mono.
    @MainActor
    func testAnalyzerFindsTheLoudStretch() async throws {
        let url = workDir.appendingPathComponent("quiet-loud-quiet.wav")
        try writeSegmentsWAV(at: url, segments: [(10, 0.03), (4, 0.3), (10, 0.03)])

        let stats = try await AudioAnalyzer.analyze(url: url)
        let map = try XCTUnwrap(stats.loudness)

        // Every window starting 10.0–11.0 s lies wholly in the loud stretch
        // and reads the same, give or take the filter's settling and rounding.
        XCTAssertTrue((9.95...11.05).contains(map.loudestStart), "loudest window starts at \(map.loudestStart) s")
        XCTAssertEqual(map.integrated, Float(stats.lufs))
        let hottest = try XCTUnwrap(map.hottestBucket)
        XCTAssertEqual(Double(map.shortTerm[hottest]), 20 * log10(0.3) - 3.01, accuracy: 0.2)
        let centre = (Double(hottest) + 0.5) * map.bucketSeconds
        XCTAssertEqual(centre, map.loudestStart + 1.5, accuracy: map.bucketSeconds, "▼ points at what it plays")
        XCTAssertEqual(Double(map.shortTerm.count) * map.bucketSeconds, 24, accuracy: map.bucketSeconds)
        XCTAssertLessThan(map.relative(Int(4.0 / map.bucketSeconds)), LoudnessColorScale.range.lowerBound)
    }

    /// Under 3 s, or silent: no map, and the plain waveform.
    func testShortOrSilentFileHasNoMap() async throws {
        let short = workDir.appendingPathComponent("short.wav")
        try writeSegmentsWAV(at: short, segments: [(2, 0.3)])
        let shortMap = try await AudioAnalyzer.analyze(url: short).loudness
        XCTAssertNil(shortMap)

        let silent = workDir.appendingPathComponent("silent.wav")
        try writeSegmentsWAV(at: silent, segments: [(5, 0)])
        let silentMap = try await AudioAnalyzer.analyze(url: silent).loudness
        XCTAssertNil(silentMap)
    }

    /// Every window of a stereo file that swells and pauses reads what
    /// FFmpeg's `ebur128` gives as short-term loudness at the window's end.
    /// At 20 s a bucket is 40 ms, finer than a step, so each window has a
    /// bucket of its own.
    func testEveryWindowMatchesFFmpegEbur128() async throws {
        let ffmpeg = try IntegrationFFmpeg.locate().ffmpeg
        let url = workDir.appendingPathComponent("swell.wav")
        let left = "anoisesrc=color=pink:amplitude=0.4:seed=11:duration=20:sample_rate=44100,"
            + "aeval='val(0)*(0.5+0.5*sin(2*PI*0.11*t))*lt(mod(t,5),4)':c=mono"
        let right = "anoisesrc=color=pink:amplitude=0.2:seed=12:duration=20:sample_rate=44100,"
            + "aeval='val(0)*lt(mod(t+0.7,7),5)':c=mono"
        try IntegrationFFmpeg.run(ffmpeg: ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-filter_complex", "\(left)[l];\(right)[r];[l][r]amerge=inputs=2",
            "-c:a", "pcm_s24le",
            url.path
        ])

        let loudness = try await AudioAnalyzer.analyze(url: url).loudness
        let map = try XCTUnwrap(loudness)
        let theirs = try IntegrationFFmpeg.ebur128ShortTermLoudness(ffmpeg: ffmpeg, url: url, directory: workDir)

        // `ebur128` reports after each 100 ms; its 30th is the first window.
        let windows = Array(theirs.dropFirst(ShortTermLoudness.windowSteps - 1))
        XCTAssertGreaterThanOrEqual(windows.count, 170)
        for (i, expected) in windows.enumerated() {
            let bucket = Int((Double(i) / 10 + 1.5) / map.bucketSeconds)
            XCTAssertEqual(Double(map.shortTerm[bucket]), expected, accuracy: 0.05, "window starting at \(Double(i) / 10) s")
        }
        let range = try XCTUnwrap(windows.max()) - XCTUnwrap(windows.min())
        XCTAssertGreaterThan(range, 3, "the signal should move, or this proves little")
    }

    // MARK: -

    /// A mono 48 kHz Float32 WAV of 1 kHz sine segments, each (seconds, amplitude).
    private func writeSegmentsWAV(at url: URL, segments: [(Double, Float)]) throws {
        let sampleRate: Double = 48000
        let format = try XCTUnwrap(AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false
        ))
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let omega = 2.0 * Double.pi * 1000 / sampleRate
        var phaseFrame = 0
        for (seconds, amplitude) in segments {
            let frameCount = AVAudioFrameCount(seconds * sampleRate)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount))
            buffer.frameLength = frameCount
            let data = buffer.floatChannelData![0]
            for i in 0..<Int(frameCount) {
                data[i] = Float(sin(Double(phaseFrame + i) * omega)) * amplitude
            }
            phaseFrame += Int(frameCount)
            try file.write(from: buffer)
        }
        file.close()
    }
}
