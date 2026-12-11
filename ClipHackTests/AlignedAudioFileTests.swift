import AVFoundation
import XCTest
@testable import ClipHackKit

/// The claim `AlignedAudioFile` makes: a file read through it lines up with
/// FFmpeg's decode of it, whatever Core Audio makes of it, so a source and the
/// output made from it play and draw on one timeline. Each source holds one
/// click at exactly one second; the click has to be found at the same frame
/// both ways. Needs the bundled FFmpeg (`./scripts/fetch-ffmpeg.sh`).
@MainActor
final class AlignedAudioFileTests: XCTestCase {
    private var tools: (ffmpeg: String, ffprobe: String)!
    private var workDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tools = try IntegrationFFmpeg.locate()
        workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cliphack-aligned-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: workDir)
        try super.tearDownWithError()
    }

    // MARK: - Against FFmpeg's decode

    /// The cases that differ: Core Audio reads a LAME tag only in an MPEG-1
    /// stereo MP3, trims a decoder delay FFmpeg keeps when there is no tag,
    /// and trims part of MP2's. The rest are there to show nothing else moves.
    func testEveryFormatLinesUpWithFFmpeg() throws {
        let cases: [(name: String, rate: Int, channels: Int, codec: [String])] = [
            ("mono-lame.mp3", 48000, 1, ["-c:a", "libmp3lame", "-b:a", "128k"]),
            ("stereo-lame.mp3", 44100, 2, ["-c:a", "libmp3lame", "-b:a", "192k"]),
            ("low-rate-lame.mp3", 24000, 2, ["-c:a", "libmp3lame", "-b:a", "64k"]),
            ("vbr-lame.mp3", 44100, 1, ["-c:a", "libmp3lame", "-q:a", "2"]),
            ("untagged.mp3", 48000, 1, ["-c:a", "libmp3lame", "-b:a", "128k", "-write_xing", "0"]),
            ("mono.mp2", 48000, 1, ["-c:a", "mp2", "-b:a", "128k"]),
            ("stereo.m4a", 48000, 2, ["-c:a", "aac", "-b:a", "128k"]),
            ("mono.flac", 44100, 1, ["-c:a", "flac"]),
            ("stereo.wav", 48000, 2, ["-c:a", "pcm_s16le"]),
        ]
        for c in cases {
            let source = try makeClick(c.name, rate: c.rate, channels: c.channels, codec: c.codec)
            let decoded = try ffmpegDecode(source)

            let aligned = try AlignedAudioFile(forReading: source)
            let expected = try loudestFrame(AVAudioFile(forReading: decoded))
            // One second, or a decoder's delay past it where FFmpeg keeps that
            // (MP2, and an MP3 with no tag): every output made from the file
            // keeps it too.
            XCTAssert((c.rate...c.rate + 1105).contains(expected), "\(c.name): FFmpeg puts the click at \(expected)")
            XCTAssertEqual(try loudestFrame(aligned), expected, "\(c.name): read aligned, the click is where FFmpeg puts it")
        }
    }

    /// A LAME tag says how long the audio is, so the encoder's padding at the
    /// end is not counted either: the length is FFmpeg's.
    func testTaggedMP3IsFFmpegsLength() throws {
        for (name, channels) in [("mono.mp3", 1), ("stereo.mp3", 2)] {
            let source = try makeClick(name, rate: 48000, channels: channels, codec: ["-c:a", "libmp3lame", "-b:a", "128k"])
            let decoded = try AVAudioFile(forReading: ffmpegDecode(source))
            XCTAssertEqual(try AlignedAudioFile(forReading: source).length, decoded.length, name)
        }
    }

    /// The first frame is looked for after the ID3 tag, which cover art or a
    /// long comment can make far longer than the window searched.
    func testLongID3TagIsSkipped() throws {
        let comment = String(repeating: "Lorem ipsum dolor sit amet. ", count: 4_000)
        let source = try makeClick("long-tag.mp3", rate: 48000, channels: 1, codec: [
            "-c:a", "libmp3lame", "-b:a", "128k", "-metadata", "comment=\(comment)",
        ])
        let size = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: source.path)[.size] as? Int)
        XCTAssertGreaterThan(size, 3 * 16_000 + 64 * 1024, "the tag is longer than the window")
        let timeline = MPEGAudioTimeline.read(url: source, format: try AVAudioFile(forReading: source).fileFormat)
        XCTAssertNotNil(timeline?.length, "the LAME tag behind the ID3 tag was found")
        XCTAssertEqual(try loudestFrame(AlignedAudioFile(forReading: source)), 48000)
    }

    /// Where Core Audio starts early, the frames before its first are silence,
    /// and reading in small pieces, or from a seek, gives what one read does.
    func testSilentHeadReadsTheSameInPieces() throws {
        let source = try makeClick("untagged.mp3", rate: 48000, channels: 1, codec: [
            "-c:a", "libmp3lame", "-b:a", "128k", "-write_xing", "0",
        ])
        let whole = try samples(AlignedAudioFile(forReading: source), chunk: 1 << 20)
        let pieces = try samples(AlignedAudioFile(forReading: source), chunk: 100)
        XCTAssertLessThan(try AlignedAudioFile(forReading: source).lead, 0, "Core Audio starts early here")
        XCTAssertEqual(whole, pieces)

        let file = try AlignedAudioFile(forReading: source)
        file.framePosition = 300
        let format = file.processingFormat
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1000))
        try file.read(into: buffer, frameCount: 1000)
        XCTAssertEqual(buffer.frameLength, 1000)
        XCTAssertEqual(Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: 1000)), Array(whole[300..<1300]))
        XCTAssertEqual(file.framePosition, 1300)
    }

    // MARK: - Through the processing chain

    /// The output keeps time with its source: a click at one second in the
    /// source is at one second in the output, at the output's own rate. The
    /// limiter's look-ahead used to put every output 5 ms late.
    func testOutputKeepsTimeWithItsSource() async throws {
        let sources = [
            try makeClick("process.wav", rate: 48000, channels: 2, codec: ["-c:a", "pcm_s24le"]),
            try makeClick("process-mono.mp3", rate: 48000, channels: 1, codec: ["-c:a", "libmp3lame", "-b:a", "128k"]),
            try makeClick("process-untagged.mp3", rate: 44100, channels: 1, codec: ["-c:a", "libmp3lame", "-b:a", "128k", "-write_xing", "0"]),
        ]
        for leveling in [false, true] {
            let outputs = workDir.appendingPathComponent(leveling ? "leveled" : "plain", isDirectory: true)
            try FileManager.default.createDirectory(at: outputs, withIntermediateDirectories: true)
            var settings = ClipHackSettings()
            settings.dynamicLevelingEnabled = leveling
            settings.outputDirectoryPath = outputs.path
            let inputs = sources.map { JobInput(id: UUID(), url: $0) }
            let batch = try await AudioProcessor(settings: settings).run(inputs: inputs)
            XCTAssertEqual(batch.failures.count, 0, batch.failures.map(\.message).joined(separator: "; "))

            for input in inputs {
                let output = try XCTUnwrap(batch.successes.first { $0.id == input.id }?.output)
                let source = try AlignedAudioFile(forReading: input.url)
                let made = try AlignedAudioFile(forReading: output)
                let sourceTime = Double(try loudestFrame(source)) / source.processingFormat.sampleRate
                let outputRate = made.processingFormat.sampleRate
                let outputTime = Double(try loudestFrame(made)) / outputRate
                XCTAssertEqual(outputTime, sourceTime, accuracy: 1.5 / outputRate,
                               "\(input.url.lastPathComponent), leveling \(leveling): the click keeps its time")
            }
        }
    }

    /// What the user hears and sees when comparing: an MP3 source whose tag
    /// Core Audio ignores and its output, each played from the same seek
    /// through the player, and each drawn by the waveform at its closest
    /// zoom, put the click at the same moment.
    func testSourceAndOutputPlayAndDrawInStep() async throws {
        let source = try makeClick("compare.mp3", rate: 48000, channels: 1, codec: ["-c:a", "libmp3lame", "-b:a", "128k"])
        var settings = ClipHackSettings()
        settings.outputDirectoryPath = workDir.path
        let input = JobInput(id: UUID(), url: source)
        let batch = try await AudioProcessor(settings: settings).run(inputs: [input])
        let output = try XCTUnwrap(batch.successes.first?.output, batch.failures.map(\.message).joined(separator: "; "))

        // Played from half a second in, as after a click on the waveform.
        let heardSource = try clickTime(playing: source, from: 0.5)
        let heardOutput = try clickTime(playing: output, from: 0.5)
        XCTAssertEqual(heardSource, 0.5, accuracy: 1.5 / 48000, "the source's click plays half a second after the seek")
        XCTAssertEqual(heardOutput, heardSource, accuracy: 1.5 / 44100, "source and output play the click together")

        // The overview and zoom are built from the same reader; the closest
        // zoom reads samples straight from the file.
        let drawnSource = try clickTime(drawing: source)
        let drawnOutput = try clickTime(drawing: output)
        XCTAssertEqual(drawnSource, 1, accuracy: 1.5 / 48000)
        XCTAssertEqual(drawnOutput, drawnSource, accuracy: 1.5 / 44100, "source and output draw the click in the same place")
        let detailSource = try await WaveformGenerator.generate(url: source).detail
        let detailOutput = try await WaveformGenerator.generate(url: output).detail
        XCTAssertEqual(try XCTUnwrap(detailSource).duration, try XCTUnwrap(detailOutput).duration, accuracy: 1.5 / 44100,
                       "the waveforms span the same time")
    }

    // MARK: - Helpers

    /// Seconds into a render through `PlaybackStream`, started at `start`, at
    /// which the click is heard.
    private func clickTime(playing url: URL, from start: TimeInterval) throws -> Double {
        let stream = try PlaybackStream(item: PlaybackItem(url: url, channel: nil, loudness: nil, duration: nil))
        let engine = AVAudioEngine()
        let format = stream.format
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        engine.attach(stream.node)
        engine.connect(stream.node, to: engine.mainMixerNode, format: format)
        try engine.start()
        defer { engine.stop() }
        XCTAssertTrue(stream.prepare(at: start))
        stream.node.play()

        let chunk = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096))
        var rendered: [Float] = []
        while rendered.count < Int(format.sampleRate) {
            XCTAssertEqual(try engine.renderOffline(4096, to: chunk), .success)
            rendered.append(contentsOf: UnsafeBufferPointer(start: chunk.floatChannelData![0], count: Int(chunk.frameLength)))
        }
        return Double(loudest(rendered)) / format.sampleRate
    }

    /// Seconds into the file at which the waveform's closest zoom draws the
    /// click: one column a frame over the whole file.
    private func clickTime(drawing url: URL) throws -> Double {
        let file = try AlignedAudioFile(forReading: url)
        let frames = Int(file.length)
        let samples = try WaveformSamples.read(url: url, start: 0, count: frames)
        let high = samples.columns(channel: 0, start: 0, end: Double(frames), count: frames).high
        return Double(loudest(high)) / file.processingFormat.sampleRate
    }

    /// Three seconds of silence with one click at exactly one second.
    private func makeClick(_ name: String, rate: Int, channels: Int, codec: [String]) throws -> URL {
        let url = workDir.appendingPathComponent(name)
        try IntegrationFFmpeg.run(ffmpeg: tools.ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "aevalsrc='if(eq(n,\(rate)),0.9,0)':s=\(rate):d=3",
            "-ac", "\(channels)",
        ] + codec + [url.path])
        return url
    }

    /// FFmpeg's decode, as 32-bit float WAV.
    private func ffmpegDecode(_ url: URL) throws -> URL {
        let out = url.deletingPathExtension().appendingPathExtension("ffmpeg.wav")
        try IntegrationFFmpeg.run(ffmpeg: tools.ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-i", url.path, "-c:a", "pcm_f32le", out.path,
        ])
        return out
    }

    private func loudestFrame(_ file: AVAudioFile) throws -> Int {
        loudest(try samples(file))
    }

    private func loudestFrame(_ file: AlignedAudioFile) throws -> Int {
        loudest(try samples(file, chunk: 4096))
    }

    private func loudest(_ samples: [Float]) -> Int {
        var best = 0
        for (i, s) in samples.enumerated() where abs(s) > abs(samples[best]) { best = i }
        return best
    }

    /// Channel 0 of the whole file.
    private func samples(_ file: AVAudioFile) throws -> [Float] {
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    /// Channel 0 of the whole file, read `chunk` frames at a time.
    private func samples(_ file: AlignedAudioFile, chunk: Int) throws -> [Float] {
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(chunk)))
        var out: [Float] = []
        while file.framePosition < file.length {
            try file.read(into: buffer, frameCount: AVAudioFrameCount(chunk))
            if buffer.frameLength == 0 { break }
            out.append(contentsOf: UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        }
        XCTAssertEqual(out.count, Int(file.length), "every frame of the length is read")
        return out
    }
}
