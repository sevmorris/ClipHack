import XCTest
@testable import ClipHackKit

/// Ways a batch could lose audio and still report a success, each run through
/// the real processor and the bundled FFmpeg. Nothing here reaches the real
/// Trash: the move is injected.
@MainActor
final class AudioLossTests: XCTestCase {
    private var workDir: URL!
    private var tools: (ffmpeg: String, ffprobe: String)!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tools = try IntegrationFFmpeg.locate()
        workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cliphack-loss-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let workDir { try? FileManager.default.removeItem(at: workDir) }
        try super.tearDownWithError()
    }

    private func folder(_ name: String) throws -> URL {
        let url = workDir.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// `seconds` of a stereo tone, encoded by `codec`.
    private func makeTone(_ url: URL, seconds: Double, hertz: Int = 300, codec: [String]) throws {
        try IntegrationFFmpeg.run(ffmpeg: tools.ffmpeg, args: [
            "-nostdin", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "sine=f=\(hertz):d=\(seconds):r=48000", "-ac", "2",
        ] + codec + [url.path])
    }

    private func process(_ inputs: [URL], into out: URL, configure: (inout ClipHackSettings) -> Void = { _ in }) async throws -> ClipHackBatchRunResult {
        var settings = ClipHackSettings()
        settings.loudnormEnabled = false
        settings.outputDirectoryPath = out.path
        configure(&settings)
        return try await AudioProcessor(settings: settings).run(inputs: inputs.map { JobInput(id: UUID(), url: $0) })
    }

    private func length(_ url: URL) async throws -> Double {
        let seconds = await FFmpegRunner.audioStreamDuration(ffprobe: tools.ffprobe, url: url)
        return try XCTUnwrap(seconds, url.lastPathComponent)
    }

    // MARK: Length

    /// A variable-bitrate MP3 with no Xing header and a raw AAC file claim a
    /// length guessed from their bitrate. A loud noisy start and a long quiet
    /// rest put the guess far from the 40 s that are there. Leveling trims to
    /// a length, so it must be the measured one.
    func testDynamicLevelingKeepsTheWholeFileWhenItsLengthIsAGuess() async throws {
        let out = try folder("out")
        for (name, codec) in [
            ("guess.mp3", ["-c:a", "libmp3lame", "-q:a", "4", "-write_xing", "0"]),
            ("guess.aac", ["-c:a", "aac", "-q:a", "1", "-f", "adts"]),
        ] {
            let input = workDir.appendingPathComponent(name)
            try IntegrationFFmpeg.run(ffmpeg: tools.ffmpeg, args: [
                "-nostdin", "-loglevel", "error", "-y",
                "-f", "lavfi", "-i", "anoisesrc=d=8:a=0.4:seed=1:r=44100",
                "-f", "lavfi", "-i", "sine=f=300:d=32:r=44100",
                "-filter_complex", "[0:a][1:a]concat=n=2:v=0:a=1",
            ] + codec + [input.path])
            let claimed = try await length(input)
            XCTAssertGreaterThan(abs(claimed - 40), 5, "\(name) must claim a wrong length to test anything")

            let batch = try await process([input], into: out) { $0.dynamicLevelingEnabled = true }
            let result = try XCTUnwrap(batch.successes.first, batch.failures.map(\.message).joined())
            let measured = try await length(result.output)
            XCTAssertEqual(measured, 40, accuracy: 0.2, name)
            XCTAssertNil(result.sourceIssue, "nothing is wrong with \(name)")
        }
    }

    // MARK: Names that differ only in case

    /// `Interview` and `interview` are one file on APFS. Both renders wrote the
    /// same temporary file, so one output held both recordings mixed up, and
    /// its original went to the Trash.
    func testFilesWhoseNamesDifferOnlyInCaseEachGetTheirOwnOutput() async throws {
        let out = try folder("out"), trash = try folder("Trash")
        let first = try folder("guestA").appendingPathComponent("Interview.wav")
        let second = try folder("guestB").appendingPathComponent("interview.wav")
        try makeTone(first, seconds: 30, codec: ["-c:a", "pcm_s16le"])
        try makeTone(second, seconds: 29, hertz: 3000, codec: ["-c:a", "pcm_s16le"])

        let batch = try await process([first, second], into: out)

        XCTAssertEqual(batch.failures.map(\.message), [])
        XCTAssertEqual(batch.successes.count, 2)
        let names = batch.successes.map(\.output.lastPathComponent)
        XCTAssertFalse(names.contains { $0.contains("(1)") }, "two jobs were given one name: \(names)")
        for (input, seconds) in [(first, 30.0), (second, 29.0)] {
            let result = try XCTUnwrap(batch.successes.first { $0.input == input })
            let measured = try await length(result.output)
            XCTAssertEqual(measured, seconds, accuracy: 0.05, "each output holds its own recording")
            // Trashing is safe once each has an output of its own.
            let outcome = OriginalFileTrash.trash(original: input, output: result.output, trashItem: { url in
                let target = trash.appendingPathComponent(UUID().uuidString)
                try FileManager.default.moveItem(at: url, to: target)
                return target
            })
            guard case .success = outcome else { return XCTFail("\(outcome)") }
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: trash.path).count, 2)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path).count, 2)
    }

    // MARK: Damaged sources

    /// Every format a clip may be added in, with how to make one. Fragmented
    /// MP4 is how a stream arrives.
    private static let formats: [(file: String, codec: [String])] = [
        ("a.wav", ["-c:a", "pcm_s16le"]),
        ("a.aif", ["-c:a", "pcm_s16be"]),
        ("a.aiff", ["-c:a", "pcm_s24be"]),
        ("a.mp3", ["-c:a", "libmp3lame", "-b:a", "128k"]),
        ("a.flac", ["-c:a", "flac"]),
        ("a.m4a", ["-c:a", "aac", "-movflags", "+faststart"]),
        ("fragments.m4a", ["-c:a", "aac", "-movflags", "frag_keyframe+empty_moov+default_base_moof", "-frag_duration", "2000000"]),
        ("a.ogg", ["-c:a", "vorbis", "-strict", "-2"]),
        ("a.opus", ["-c:a", "opus", "-strict", "-2", "-b:a", "96k"]),
        ("a.caf", ["-c:a", "pcm_s24le"]),
        ("a.wma", ["-c:a", "wmav2", "-b:a", "128k"]),
        ("a.mp4", ["-c:a", "aac", "-movflags", "+faststart"]),
        ("a.mov", ["-c:a", "pcm_s16le", "-movflags", "+faststart"]),
    ]

    /// The second half of its bytes gone, as an incomplete copy leaves it. Raw
    /// AAC is not here: it says nothing about its length, so it is only seen
    /// to end inside a frame, which the next test covers.
    func testACutFileIsReported() async throws {
        let out = try folder("out")
        for (file, codec) in Self.formats {
            let whole = workDir.appendingPathComponent("whole-\(file)")
            try makeTone(whole, seconds: 20, codec: codec)
            let data = try Data(contentsOf: whole)
            let cut = workDir.appendingPathComponent("cut-\(file)")
            // A multiple of four bytes, so 16-bit stereo is not given away by
            // a split sample.
            try data.prefix(data.count / 8 * 4).write(to: cut)

            let batch = try await process([cut], into: out)
            let result = try XCTUnwrap(batch.successes.first, "\(file): what is there is still worth having")
            guard case .audioMissing = result.sourceIssue else {
                XCTFail("\(file): \(String(describing: result.sourceIssue))")
                continue
            }
        }
    }

    /// A cut between two packets leaves FFmpeg nothing to remark on, and the
    /// file claims only what is left. Only its header shows the loss.
    func testAWAVCutBetweenTwoPacketsIsReported() async throws {
        let out = try folder("out")
        for (codec, packet) in [("pcm_s16le", 16_384), ("pcm_s24le", 24_576)] {
            let whole = workDir.appendingPathComponent("whole-\(codec).wav")
            try makeTone(whole, seconds: 10, codec: ["-c:a", codec])
            let data = try Data(contentsOf: whole)
            let audio = try XCTUnwrap(data.range(of: Data("data".utf8))).upperBound + 4
            let cut = workDir.appendingPathComponent("cut-\(codec).wav")
            try data.prefix(audio + 20 * packet).write(to: cut)
            let log = try await FFmpegRunner.captureLog(exe: tools.ffmpeg, args:
                ["-nostdin", "-hide_banner"] + FFmpegRunner.readLogFlags + ["-i", cut.path, "-f", "null", "-"])
            XCTAssertFalse(log.contains("[error]") || log.contains("corrupt"), "\(codec) must be cut where FFmpeg can't tell: \(log)")

            let batch = try await process([cut], into: out)
            XCTAssertEqual(batch.successes.first?.sourceIssue, .audioMissing(seconds: nil), codec)
        }
    }

    /// SoX, arecord and others leave a placeholder for the size when they write
    /// to a pipe. The audio is all there.
    func testACompleteWAVWithAPlaceholderSizeHasNoIssue() async throws {
        let out = try folder("out")
        let whole = workDir.appendingPathComponent("whole.wav")
        try makeTone(whole, seconds: 3.1, codec: ["-c:a", "pcm_s16le"])
        let data = try Data(contentsOf: whole)
        let size = try XCTUnwrap(data.range(of: Data("data".utf8))).upperBound
        for placeholder: UInt32 in [0x7FFF_F000, 0x7FFF_FFFF, 0x8000_0000, 0xFFFF_FFDB, 0xFFFF_FFFF] {
            let name = String(placeholder, radix: 16)
            var piped = data
            piped.replaceSubrange(size..<(size + 4), with: withUnsafeBytes(of: placeholder.littleEndian) { Data($0) })
            let input = workDir.appendingPathComponent("piped-\(name).wav")
            try piped.write(to: input)
            let batch = try await process([input], into: out)
            let result = try XCTUnwrap(batch.successes.first, batch.failures.map(\.message).joined())
            XCTAssertNil(result.sourceIssue, name)
            let measured = try await length(result.output)
            XCTAssertEqual(measured, 3.1, accuracy: 0.01, name)
        }
    }

    /// FFmpeg reads no audio from an RF64 whose `ds64` sizes are 0, which a
    /// recorder that never closed the file leaves, and FFmpeg itself when it
    /// writes to a pipe. It exits 0 and writes a WAV that is only a header.
    /// That came out as a success with no notice, so the original went to the
    /// Trash. The source is read by the resampler, by the channel pick or by
    /// the high pass, whichever comes first.
    func testAFileNoAudioIsReadFromFails() async throws {
        let blank = workDir.appendingPathComponent("blank-size.wav")
        try makeTone(blank, seconds: 5, codec: ["-c:a", "pcm_s24le", "-rf64", "always"])
        var data = try Data(contentsOf: blank)
        // After the chunk's own size: the file's, the audio's and the sample count.
        let sizes = try XCTUnwrap(data.range(of: Data("ds64".utf8))).upperBound + 4
        data.replaceSubrange(sizes..<(sizes + 24), with: Data(count: 24))
        try data.write(to: blank)
        let empty = workDir.appendingPathComponent("empty.wav")
        try makeTone(empty, seconds: 1, codec: ["-t", "0", "-c:a", "pcm_s16le"])

        for input in [blank, empty] {
            for (rate, stereo) in [(ClipHackSettings.SampleRate.s44100, false), (.s48000, false), (.s48000, true)] {
                let name = "\(input.lastPathComponent) at \(rate), stereo \(stereo)"
                let out = try folder("out-\(UUID().uuidString)")
                let batch = try await process([input], into: out) {
                    $0.sampleRate = rate
                    $0.stereoOutput = stereo
                }
                // Only a success has its original moved to the Trash.
                XCTAssertEqual(batch.successes.map(\.output.lastPathComponent), [], name)
                XCTAssertEqual(batch.failures.map(\.message), ["No audio could be read from this file, so no output was written. It may be empty, or a recording that was never finished."], name)
                XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path), [], name)
            }
        }
    }

    /// Silence is audio: it must not be taken for a file that gave none.
    func testASilentFileStillSucceeds() async throws {
        let input = workDir.appendingPathComponent("silent.wav")
        try IntegrationFFmpeg.run(ffmpeg: tools.ffmpeg, args: [
            "-nostdin", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo", "-t", "2", "-c:a", "pcm_s24le", input.path,
        ])
        let batch = try await process([input], into: try folder("out"))
        let result = try XCTUnwrap(batch.successes.first, batch.failures.map(\.message).joined())
        XCTAssertNil(result.sourceIssue)
        let measured = try await length(result.output)
        XCTAssertEqual(measured, 2, accuracy: 0.01)
    }

    /// Its audio ends before its picture, and the cut falls in what is left:
    /// nothing a clip is made from is gone.
    func testAVideoThatLostOnlyPictureHasNoIssue() async throws {
        let whole = workDir.appendingPathComponent("whole.mp4")
        try IntegrationFFmpeg.run(ffmpeg: tools.ffmpeg, args: [
            "-nostdin", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "testsrc2=d=10:s=320x180:r=25", "-f", "lavfi", "-i", "sine=f=300:d=4:r=48000",
            "-c:v", "mpeg4", "-b:v", "1M", "-c:a", "aac", "-movflags", "+faststart", whole.path,
        ])
        let data = try Data(contentsOf: whole)
        let cut = workDir.appendingPathComponent("cut.mp4")
        try data.prefix(data.count * 9 / 10).write(to: cut)
        let batch = try await process([cut], into: try folder("out"))
        let result = try XCTUnwrap(batch.successes.first, batch.failures.map(\.message).joined())
        XCTAssertNil(result.sourceIssue)
        let measured = try await length(result.output)
        XCTAssertEqual(measured, 4, accuracy: 0.05)
    }

    /// 20,000 bytes zeroed in the middle, as a bad sector or a lost block
    /// leaves them. PCM has no way to show it, so only coded formats are here.
    func testAFileWithADamagedMiddleIsReported() async throws {
        let out = try folder("out")
        let coded = Self.formats.filter { !$0.codec.contains { $0.hasPrefix("pcm_") } }
            + [("a.aac", ["-c:a", "aac", "-b:a", "128k", "-f", "adts"])]
        for (file, codec) in coded {
            let url = workDir.appendingPathComponent("hole-\(file)")
            // Noise, since a tone packs a FLAC too small to damage the middle of.
            try IntegrationFFmpeg.run(ffmpeg: tools.ffmpeg, args: [
                "-nostdin", "-loglevel", "error", "-y",
                "-f", "lavfi", "-i", "anoisesrc=d=20:a=0.3:seed=1:r=48000", "-ac", "2",
            ] + codec + [url.path])
            var data = try Data(contentsOf: url)
            let middle = data.count / 2
            data.replaceSubrange(middle..<(middle + 20_000), with: Data(count: 20_000))
            try data.write(to: url)

            let batch = try await process([url], into: out)
            let result = try XCTUnwrap(batch.successes.first, file)
            XCTAssertNotNil(result.sourceIssue, file)
        }
    }

    /// The other half of the rule: a healthy file of every kind passes clean,
    /// however the chain starts. The source is read by the resampler, by the
    /// channel pick or by the high pass, whichever comes first.
    func testHealthyFilesHaveNoIssue() async throws {
        let out = try folder("out")
        let healthy = Self.formats + [
            ("a.aac", ["-c:a", "aac", "-f", "adts"]),
            ("noxing.mp3", ["-c:a", "libmp3lame", "-q:a", "4", "-write_xing", "0"]),
            ("alac.m4a", ["-c:a", "alac"]),
            ("float.wav", ["-c:a", "pcm_f32le"]),
            ("rf64.wav", ["-c:a", "pcm_s24le", "-rf64", "always"]),
            ("wave64.wav", ["-c:a", "pcm_s16le", "-f", "w64"]),
        ]
        for (file, codec) in healthy {
            let input = workDir.appendingPathComponent("healthy-\(file)")
            try makeTone(input, seconds: 5, codec: codec)
            for (rate, stereo) in [(ClipHackSettings.SampleRate.s44100, false), (.s48000, false), (.s48000, true)] {
                let batch = try await process([input], into: out) {
                    $0.sampleRate = rate
                    $0.stereoOutput = stereo
                }
                let result = try XCTUnwrap(batch.successes.first, "\(file): \(batch.failures.map(\.message))")
                XCTAssertNil(result.sourceIssue, "\(file) at \(rate), stereo \(stereo)")
            }
        }
    }

    /// FFmpeg prefers the track marked default. The probes read the first one,
    /// so the steps must too, or a whole file looks cut short.
    func testAFileWithTwoAudioTracksIsReadFromTheFirst() async throws {
        let input = workDir.appendingPathComponent("two.mp4")
        try IntegrationFFmpeg.run(ffmpeg: tools.ffmpeg, args: [
            "-nostdin", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "sine=f=300:d=10:r=48000", "-f", "lavfi", "-i", "sine=f=500:d=4:r=48000",
            "-map", "0:a", "-map", "1:a", "-c:a", "aac", "-ac", "2",
            "-disposition:a:0", "0", "-disposition:a:1", "default", input.path,
        ])
        let batch = try await process([input], into: try folder("out"))
        let result = try XCTUnwrap(batch.successes.first, batch.failures.map(\.message).joined())
        let measured = try await length(result.output)
        XCTAssertEqual(measured, 10, accuracy: 0.1)
        XCTAssertNil(result.sourceIssue)
    }

    // MARK: Past 4 GB

    /// A file that long is too slow to render here. What makes FFmpeg able to
    /// switch to RF64 is the space it reserves in the header, which shows in a
    /// file of any length.
    func testTheOutputReservesRoomForAnRF64Header() async throws {
        let input = workDir.appendingPathComponent("short.wav")
        try makeTone(input, seconds: 1, codec: ["-c:a", "pcm_s16le"])
        let batch = try await process([input], into: try folder("out"))
        let header = try Data(contentsOf: try XCTUnwrap(batch.successes.first?.output)).prefix(4096)
        XCTAssertEqual(header.prefix(4), Data("RIFF".utf8), "a short file stays a plain WAV")
        XCTAssertNotNil(header.range(of: Data("JUNK".utf8)))
    }
}
