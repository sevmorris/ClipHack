import XCTest
@testable import ClipHackKit

/// The high-pass filter and phase rotation lift the peaks of a loud, limited
/// mix past full scale. FFmpeg ran them in integer for a 16-bit or 24-bit clip,
/// and the files between the stages were 24-bit, so those peaks were cut flat.
@MainActor
final class FloatChainTests: XCTestCase {
    private var workDir: URL!
    private var tools: (ffmpeg: String, ffprobe: String)!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tools = try IntegrationFFmpeg.locate()
        workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cliphack-float-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let workDir { try? FileManager.default.removeItem(at: workDir) }
        try super.tearDownWithError()
    }

    private func ffmpeg(_ args: [String]) throws {
        try IntegrationFFmpeg.run(ffmpeg: tools.ffmpeg, args: ["-nostdin", "-loglevel", "error", "-y"] + args)
    }

    /// A mix driven hard into a limiter: long flat tops, at −0.4 dBFS. Returned
    /// in `codec`, and as float made from that file, so both hold the same audio.
    private func loudMix(_ codec: String) throws -> (integer: URL, float: URL) {
        let integer = workDir.appendingPathComponent("mix-\(codec).wav")
        try ffmpeg([
            "-f", "lavfi", "-i",
            "aevalsrc='clip(2*sin(2*PI*150*t)+sin(2*PI*330*t),-0.95,0.95)|clip(2*sin(2*PI*140*t)+sin(2*PI*310*t),-0.95,0.95)':s=48000:d=5",
            "-c:a", codec, integer.path,
        ])
        let float = workDir.appendingPathComponent("mix-\(codec)-float.wav")
        try ffmpeg(["-i", integer.path, "-c:a", "pcm_f32le", float.path])
        return (integer, float)
    }

    /// What `astats` prints for `label` at the end of `filter` over `inputs`,
    /// in dBFS: overall, or the loudest single channel.
    private func level(_ label: String, loudestChannel: Bool = false, of inputs: [URL], filter: String = "[0:a]") async throws -> Double {
        let omit = loudestChannel ? "measure_overall=none" : "measure_perchannel=none"
        let log = try await FFmpegRunner.capture(exe: tools.ffmpeg, args:
            ["-nostdin", "-hide_banner", "-nostats"] + inputs.flatMap { ["-i", $0.path] }
            + ["-filter_complex", "\(filter)astats=\(omit)", "-f", "null", "-"])
        let values = log.split(separator: "\n").filter { $0.contains(label) }.map { line -> Double in
            let value = line.split(separator: " ").last.map(String.init) ?? ""
            return value == "-inf" ? -.infinity : Double(value) ?? .nan
        }
        return try XCTUnwrap(values.max(), log)
    }

    /// The loudest sample of the difference between two files.
    private func difference(_ a: URL, _ b: URL) async throws -> Double {
        try await level("Peak level dB", of: [a, b],
                        filter: "[0:a]aformat=sample_fmts=dblp[a];[1:a]aformat=sample_fmts=dblp,volume=-1:precision=double[b];[a][b]amix=inputs=2:normalize=0,")
    }

    private func process(_ url: URL, _ change: (inout ClipHackSettings) -> Void = { _ in }) async throws -> URL {
        var settings = ClipHackSettings()
        settings.outputDirectoryPath = workDir.path
        settings.sampleRate = .s48000
        settings.stereoOutput = true
        change(&settings)
        let batch = try await AudioProcessor(settings: settings).run(inputs: [JobInput(id: UUID(), url: url)])
        return try XCTUnwrap(batch.successes.first?.output, batch.failures.map(\.message).joined())
    }

    private static let filters = "highpass=f=80,allpass=f=200:t=q:w=0.707"

    /// Without this the tests below would pass on a file nothing ever clipped.
    func testTheFixtureGoesPastFullScaleInTheFilters() async throws {
        let mix = try loudMix("pcm_s24le").float
        let peak = try await level("Peak level dB", of: [mix], filter: "[0:a]aformat=sample_fmts=dblp,\(Self.filters),")
        XCTAssertGreaterThan(peak, 1)
    }

    /// A float clip's filters never clipped, so it is the reference for the
    /// same audio in 16 and 24 bits.
    func testIntegerAndFloatSourcesComeOutAlike() async throws {
        let cases: [(String, (inout ClipHackSettings) -> Void)] = [
            ("as it comes", { _ in }),
            ("resampled", { $0.sampleRate = .s44100 }),
            ("one channel", { $0.stereoOutput = false; $0.channel = .right }),
            ("leveling", { $0.dynamicLevelingEnabled = true }),
            ("norm", { $0.loudnormEnabled = true }),
        ]
        for codec in ["pcm_s16le", "pcm_s24le"] {
            let mix = try loudMix(codec)
            for (name, change) in cases {
                let gap = try await difference(process(mix.integer, change), process(mix.float, change))
                XCTAssertLessThan(gap, -100, "\(codec), \(name)")
            }
        }
    }

    /// The files between the stages clipped too, whatever the source. With Norm
    /// on, one constant gain brings the filtered audio down and the limiter has
    /// nothing to do, so the distance from its level to its peak must survive.
    func testPeaksSurviveTheFilesBetweenTheStages() async throws {
        let mix = try loudMix("pcm_s24le").float
        let output = try await process(mix) { $0.loudnormEnabled = true }
        let chain = "[0:a]aformat=sample_fmts=dblp,\(Self.filters),"
        let expected = try await level("Peak level dB", of: [mix], filter: chain) - level("RMS level dB", of: [mix], filter: chain)
        let actual = try await level("Peak level dB", of: [output]) - level("RMS level dB", of: [output])
        XCTAssertEqual(actual, expected, accuracy: 0.05)
    }

    /// FFmpeg gives a file of N channels the usual layout for N, so a 3.0, quad
    /// or 6.0 source is remixed on the way out. It scales that remix for integer
    /// audio and not for float, so float files between the stages would have
    /// made these up to 8 dB louder. Every channel here holds the same audio, so
    /// with the scaling the loudest one comes out at the source's own level.
    func testASourceOfManyChannelsIsNotMadeLouder() async throws {
        let layouts = [("3.0", 3), ("4.0", 4), ("quad", 4), ("5.1", 6), ("6.0", 6), ("6.1(back)", 7), ("7.1", 8)]
        for (layout, channels) in layouts {
            for codec in ["pcm_s16le", "pcm_f32le"] {
                let input = workDir.appendingPathComponent("\(layout)-\(codec).wav")
                try ffmpeg([
                    "-f", "lavfi", "-i", "sine=frequency=2000:duration=2:sample_rate=48000",
                    "-af", "pan=\(layout)|" + (0..<channels).map { "c\($0)=c0" }.joined(separator: "|"),
                    "-c:a", codec, input.path,
                ])
                // A file that doesn't say its layout is never remixed.
                let stated = try await FFmpegRunner.captureStdout(exe: tools.ffprobe, args: [
                    "-v", "error", "-show_entries", "stream=channel_layout", "-of", "csv=p=0", input.path,
                ])
                XCTAssertEqual(stated.trimmingCharacters(in: .whitespacesAndNewlines), layout)
                let source = try await level("RMS level dB", loudestChannel: true, of: [input])
                let output = try await process(input)
                let result = try await level("RMS level dB", loudestChannel: true, of: [output])
                XCTAssertEqual(result, source, accuracy: 0.1, "\(layout) \(codec)")
            }
        }
    }
}
