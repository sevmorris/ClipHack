import XCTest
@testable import ClipHackKit

/// The integrated loudness readout against ITU-R BS.1770: channels' energy
/// summed, not averaged, and gated in 400 ms blocks that start every 100 ms,
/// so a file reads what FFmpeg's `ebur128` (and any other BS.1770 meter)
/// shows. Needs the bundled FFmpeg (`./scripts/fetch-ffmpeg.sh`) to make the
/// files and to measure them.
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

    /// BS.1770's own calibration: a full-scale 1 kHz sine in one channel
    /// reads −3.01 LKFS. With the RLB filter's numerator divided down to
    /// unity gain, ClipHack read it −3.05.
    func testFullScaleSineReadsBS1770Calibration() async throws {
        let sine = workDir.appendingPathComponent("sine.wav")
        try IntegrationFFmpeg.run(ffmpeg: ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "aevalsrc=sin(2*PI*1000*t):s=48000:d=3",
            "-c:a", "pcm_f32le",
            sine.path
        ])

        let lufs = try await AudioAnalyzer.analyze(url: sine).lufs

        XCTAssertEqual(lufs, -3.01, accuracy: 0.02)
    }

    // MARK: Gating blocks: 400 ms, one every 100 ms

    /// Four 100 ms steps make a block, and every step after makes another
    /// from the last four, so the blocks overlap by three quarters; fewer
    /// than four make none. Here the first step is loud on the left and the
    /// last on the right, so the three blocks read 1, 0 and 1. Blocks of
    /// 400 ms that did not overlap, with the last part block counted, read
    /// 1 and 2.
    func testGatingBlocksOverlapAndCountOnlyWholeBlocks() {
        var blocks = GatingBlocks(channels: 2, keepsEachChannel: true)
        let steps: [[Double]] = [[40, 0], [0, 0], [0, 0], [0, 0], [0, 0], [0, 40]]
        for (index, step) in steps.enumerated() {
            blocks.addStep(step, frames: 10)
            XCTAssertEqual(blocks.energies.count, max(0, index - 2), "after step \(index)")
        }
        XCTAssertEqual(blocks.energies, [1, 0, 1])
        XCTAssertEqual(blocks.channelEnergies, [[1, 0, 0], [0, 0, 1]])

        var mono = GatingBlocks(channels: 1, keepsEachChannel: false)
        for _ in 0..<4 { mono.addStep([2], frames: 2) }
        XCTAssertEqual(mono.energies, [1])
        XCTAssertEqual(mono.channelEnergies, [])
    }

    /// A step ends every tenth of a second, rounded to a frame, so at a rate
    /// that does not divide by ten the steps still average 100 ms.
    func testGatingStepsEndEveryTenthOfASecond() {
        XCTAssertEqual((0..<4).map { GatingBlocks.stepEnd($0, sampleRate: 48000) }, [4800, 9600, 14400, 19200])
        XCTAssertEqual((0..<4).map { GatingBlocks.stepEnd($0, sampleRate: 11025) }, [1103, 2205, 3308, 4410])
    }

    /// Speech-like material, syllables in phrases with pauses between them,
    /// is where the blocks matter, since how a block falls across a pause
    /// decides whether it passes the gates. Blocks of 400 ms that did not
    /// overlap read this signal 0.63 LU below `ebur128`.
    func testSpeechLikeSignalMatchesFFmpegEbur128() async throws {
        let speech = try makeSpeechLike(name: "speech.wav", stereo: false, duration: 5)

        let ours = try await AudioAnalyzer.analyze(url: speech).lufs
        let theirs = try IntegrationFFmpeg.ebur128IntegratedLoudness(ffmpeg: ffmpeg, url: speech, directory: workDir)

        XCTAssertEqual(ours, theirs, accuracy: 0.05, "ClipHack \(ours) LUFS, ebur128 \(theirs) LUFS")
    }

    /// An MP3 is measured on FFmpeg's timeline (`AlignedAudioFile`), where
    /// `ebur128` measures it. Core Audio's decode of this mono MP3 starts
    /// 576 samples later, enough to move where the blocks fall: read that
    /// way, it measured 0.13 LU above `ebur128`.
    func testMP3MatchesFFmpegEbur128() async throws {
        let speech = try makeSpeechLike(name: "speech.wav", stereo: false, duration: 5)
        let mp3 = workDir.appendingPathComponent("speech.mp3")
        try IntegrationFFmpeg.run(ffmpeg: ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-i", speech.path,
            "-c:a", "libmp3lame", "-b:a", "128k",
            mp3.path
        ])

        let ours = try await AudioAnalyzer.analyze(url: mp3).lufs
        let theirs = try IntegrationFFmpeg.ebur128IntegratedLoudness(ffmpeg: ffmpeg, url: mp3, directory: workDir)

        XCTAssertEqual(ours, theirs, accuracy: 0.05, "ClipHack \(ours) LUFS, ebur128 \(theirs) LUFS")
    }

    /// The file's figure and each channel's own, which playback matches a
    /// mono output against, read what `ebur128` reads for the stereo file
    /// and for each channel alone. Without the overlap the file read 0.35 LU
    /// high and its left channel 0.63 LU low.
    func testStereoSpeechAndEachChannelMatchFFmpegEbur128() async throws {
        let stereo = try makeSpeechLike(name: "stereo.wav", stereo: true, duration: 5)
        let stats = try await AudioAnalyzer.analyze(url: stereo)

        let theirs = try IntegrationFFmpeg.ebur128IntegratedLoudness(ffmpeg: ffmpeg, url: stereo, directory: workDir)
        XCTAssertEqual(stats.lufs, theirs, accuracy: 0.05, "ClipHack \(stats.lufs) LUFS, ebur128 \(theirs) LUFS")

        let channels = try XCTUnwrap(stats.channelLUFS)
        XCTAssertEqual(channels.count, 2)
        for channel in 0..<2 {
            let alone = workDir.appendingPathComponent("channel\(channel).wav")
            try IntegrationFFmpeg.run(ffmpeg: ffmpeg, args: [
                "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
                "-i", stereo.path,
                "-af", "pan=mono|c0=c\(channel)",
                "-c:a", "pcm_s24le",
                alone.path
            ])
            let theirs = try IntegrationFFmpeg.ebur128IntegratedLoudness(ffmpeg: ffmpeg, url: alone, directory: workDir)
            XCTAssertEqual(channels[channel], theirs, accuracy: 0.05,
                           "channel \(channel): ClipHack \(channels[channel]) LUFS, ebur128 \(theirs) LUFS")
        }
    }

    /// Less than 400 ms holds no whole block, so BS.1770 gives it no
    /// integrated loudness: `ebur128` stays at its −70 floor, and `loudnorm`
    /// reports −inf, so processing leaves such a clip's level alone. ClipHack
    /// reads it as unknown, −144, which the file list and the stats leave
    /// out and playback does not match by, where it used to measure the part
    /// block as if it were whole.
    func testClipShorterThanOneBlockHasNoLoudness() async throws {
        let short = workDir.appendingPathComponent("short.wav")
        try IntegrationFFmpeg.run(ffmpeg: ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "anoisesrc=color=pink:amplitude=0.25:seed=3:duration=0.35:sample_rate=48000",
            "-af", "pan=stereo|c0=c0|c1=c0",
            "-c:a", "pcm_s24le",
            short.path
        ])

        let stats = try await AudioAnalyzer.analyze(url: short)

        XCTAssertGreaterThan(stats.peak, -20, "the clip should be loud, not silent")
        XCTAssertEqual(stats.lufs, -144)
        XCTAssertEqual(stats.channelLUFS, [-144, -144])
        XCTAssertNil(LoudnessMatch.heard(lufs: stats.lufs, channels: 2))
    }

    /// 400 ms is one whole block, and reads what `ebur128` reads.
    func testOneBlockOfAudioHasLoudness() async throws {
        let oneBlock = workDir.appendingPathComponent("one-block.wav")
        try IntegrationFFmpeg.run(ffmpeg: ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "anoisesrc=color=pink:amplitude=0.25:seed=3:duration=0.4:sample_rate=48000",
            "-c:a", "pcm_s24le",
            oneBlock.path
        ])

        let ours = try await AudioAnalyzer.analyze(url: oneBlock).lufs
        let theirs = try IntegrationFFmpeg.ebur128IntegratedLoudness(ffmpeg: ffmpeg, url: oneBlock, directory: workDir)

        XCTAssertEqual(ours, theirs, accuracy: 0.05, "ClipHack \(ours) LUFS, ebur128 \(theirs) LUFS")
    }

    /// Pink noise shaped like speech: syllables about 4.7 a second in 1.3 s
    /// phrases with 0.6 s pauses, swelling and fading over a few seconds. The
    /// stereo file has a second voice on the right, with its own syllables
    /// and pauses.
    private func makeSpeechLike(name: String, stereo: Bool, duration: Double) throws -> URL {
        let out = workDir.appendingPathComponent(name)
        let left = "anoisesrc=color=pink:amplitude=0.3:seed=11:duration=\(duration):sample_rate=48000,"
            + "aeval='val(0)*pow(sin(PI*4.7*t),4)*(0.5+0.5*sin(2*PI*0.21*t))*lt(mod(t,1.9),1.3)':c=mono"
        let graph: String
        if stereo {
            let right = "anoisesrc=color=pink:amplitude=0.2:seed=12:duration=\(duration):sample_rate=48000,"
                + "aeval='val(0)*pow(sin(PI*3.9*t),2)*lt(mod(t+0.7,2.2),1.5)':c=mono"
            graph = "\(left)[l];\(right)[r];[l][r]amerge=inputs=2"
        } else {
            graph = left
        }
        try IntegrationFFmpeg.run(ffmpeg: ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-filter_complex", graph,
            "-c:a", "pcm_s24le",
            out.path
        ])
        return out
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
