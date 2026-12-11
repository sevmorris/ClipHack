import XCTest
@testable import ClipHackKit

/// The integrated loudness readout against ITU-R BS.1770: channels' energy
/// summed, not averaged, so a stereo file reads what FFmpeg's `ebur128` (and
/// any other BS.1770 meter) shows. Needs the bundled FFmpeg
/// (`./scripts/fetch-ffmpeg.sh`) to make the files and to measure them.
final class AudioAnalyzerLoudnessTests: XCTestCase {

    private var ffmpeg: String!
    private var workDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        ffmpeg = try IntegrationFFmpeg.locate().ffmpeg
        workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cliphack-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: workDir)
        try super.tearDownWithError()
    }

    func testChannelsAreSummedNotAveraged() {
        XCTAssertEqual(AudioAnalyzer.summedMeanSquare([2, 4], frames: 2), 3)
        XCTAssertEqual(AudioAnalyzer.summedMeanSquare([2], frames: 2), 1)
        XCTAssertEqual(AudioAnalyzer.summedMeanSquare([2, 4], frames: 0), 0)
    }

    /// Two identical channels carry twice the energy of one, so the stereo
    /// file reads 10·log10(2) ≈ 3.01 dB above either channel measured alone,
    /// as BS.1770 has it. Averaging the channels, as ClipHack's analyzer used
    /// to, read the two the same.
    func testStereoOfIdenticalChannelsReadsThreeDecibelsAboveOneChannel() async throws {
        let mono = try makePinkNoise(name: "mono.wav")
        let stereo = workDir.appendingPathComponent("dual.wav")
        try IntegrationFFmpeg.run(ffmpeg: ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-i", mono.path,
            "-af", "pan=stereo|c0=c0|c1=c0",
            "-c:a", "pcm_s24le",
            stereo.path
        ])

        let monoLUFS = try await AudioAnalyzer.analyze(url: mono).lufs
        let stereoLUFS = try await AudioAnalyzer.analyze(url: stereo).lufs

        XCTAssertGreaterThan(monoLUFS, -70, "the test signal should be well above the silence gate")
        XCTAssertEqual(stereoLUFS - monoLUFS, 10 * log10(2.0), accuracy: 0.01)
    }

    /// A stereo file whose channels differ reads what FFmpeg's `ebur128`
    /// reads. Before the fix ClipHack read it about 3 dB low.
    func testStereoMatchesFFmpegEbur128() async throws {
        let stereo = workDir.appendingPathComponent("stereo.wav")
        try IntegrationFFmpeg.run(ffmpeg: ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-filter_complex",
            "anoisesrc=color=pink:amplitude=0.25:seed=7:duration=6:sample_rate=48000[l];"
                + "sine=frequency=440:duration=6:sample_rate=48000,volume=-6dB[r];"
                + "[l][r]amerge=inputs=2",
            "-c:a", "pcm_s24le",
            stereo.path
        ])

        let ours = try await AudioAnalyzer.analyze(url: stereo).lufs
        let theirs = try IntegrationFFmpeg.ebur128IntegratedLoudness(ffmpeg: ffmpeg, url: stereo, directory: workDir)

        XCTAssertEqual(ours, theirs, accuracy: 0.1, "ClipHack \(ours) LUFS, ebur128 \(theirs) LUFS")
    }

    /// Mono was right before the fix, and stays so.
    func testMonoMatchesFFmpegEbur128() async throws {
        let mono = try makePinkNoise(name: "mono.wav")

        let ours = try await AudioAnalyzer.analyze(url: mono).lufs
        let theirs = try IntegrationFFmpeg.ebur128IntegratedLoudness(ffmpeg: ffmpeg, url: mono, directory: workDir)

        XCTAssertEqual(ours, theirs, accuracy: 0.1, "ClipHack \(ours) LUFS, ebur128 \(theirs) LUFS")
    }

    private func makePinkNoise(name: String) throws -> URL {
        let out = workDir.appendingPathComponent(name)
        try IntegrationFFmpeg.run(ffmpeg: ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "anoisesrc=color=pink:amplitude=0.25:seed=3:duration=6:sample_rate=48000",
            "-c:a", "pcm_s24le",
            out.path
        ])
        return out
    }
}
