import XCTest
@testable import ClipHackKit

/// Loudness Norm promises one gain for the whole clip. It used to ask
/// `loudnorm` for that, which changed the level from moment to moment instead
/// when the loudness range was over 20 LU or a peak would have gone past the
/// ceiling. These are the two cases, and the ceiling that still has to hold.
@MainActor
final class ConstantGainTests: XCTestCase {
    private var workDir: URL!
    private var tools: (ffmpeg: String, ffprobe: String)!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tools = try IntegrationFFmpeg.locate()
        workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cliphack-gain-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let workDir { try? FileManager.default.removeItem(at: workDir) }
        try super.tearDownWithError()
    }

    private func source(_ name: String, _ expression: String, seconds: Double) throws -> URL {
        let url = workDir.appendingPathComponent("\(name).wav")
        try IntegrationFFmpeg.run(ffmpeg: tools.ffmpeg, args: [
            "-nostdin", "-loglevel", "error", "-y", "-f", "lavfi",
            "-i", "aevalsrc='\(expression)|\(expression)':s=48000:d=\(seconds)",
            "-c:a", "pcm_s24le", url.path,
        ])
        return url
    }

    private func normalize(_ url: URL, to target: Double, sampleRate: ClipHackSettings.SampleRate = .s48000) async throws -> URL {
        var settings = ClipHackSettings()
        settings.outputDirectoryPath = workDir.path
        settings.sampleRate = sampleRate
        settings.stereoOutput = true
        settings.loudnormEnabled = true
        settings.loudnormTarget = target
        let batch = try await AudioProcessor(settings: settings).run(inputs: [JobInput(id: UUID(), url: url)])
        return try XCTUnwrap(batch.successes.first?.output, batch.failures.map(\.message).joined())
    }

    /// `loudnorm`'s measurements of the file, after `filters`.
    private func measure(_ url: URL, after filters: String = "anull") async throws -> (json: [String: String], clip: LoudnessMeasurement) {
        let log = try await FFmpegRunner.capture(exe: tools.ffmpeg, args: [
            "-nostdin", "-hide_banner", "-i", url.path, "-af", "\(filters),loudnorm=print_format=json", "-f", "null", "-",
        ])
        let json = try XCTUnwrap(FFmpegRunner.parseLoudnormJSON(from: log), log)
        return (json, try XCTUnwrap(LoudnessMeasurement(json: json)))
    }

    /// What the processor measures: the clip after its first filters.
    private static let chain = "\(FFmpegFilters.floatInput),highpass=f=80,\(FFmpegFilters.phaseRotation)"

    /// The target at which the clip's highest peak would land `excess` dB over
    /// a ceiling of −1.
    private func target(for url: URL, excess: Double) async throws -> Double {
        let clip = try await measure(url, after: Self.chain).clip
        return clip.loudness + (-1 + excess - clip.truePeak)
    }

    /// `astats`' overall `label` for part of a file, in dBFS.
    private func level(_ label: String, of url: URL, from start: Double = 0, seconds: Double = 1000) async throws -> Double {
        let log = try await FFmpegRunner.capture(exe: tools.ffmpeg, args: [
            "-nostdin", "-hide_banner", "-nostats", "-i", url.path, "-af",
            "atrim=start=\(start):duration=\(seconds),astats=measure_perchannel=none", "-f", "null", "-",
        ])
        let line = try XCTUnwrap(log.split(separator: "\n").last { $0.contains(label) }, log)
        return try XCTUnwrap(line.split(separator: " ").last.flatMap { Double($0) }, String(line))
    }

    /// How far apart the gains at different places in the clip are, in dB.
    private func gainSpread(from source: URL, to output: URL, at starts: [Double]) async throws -> Double {
        var gains: [Double] = []
        for start in starts {
            gains.append(try await level("RMS level dB", of: output, from: start, seconds: 1)
                - level("RMS level dB", of: source, from: start, seconds: 1))
        }
        return try XCTUnwrap(gains.max()) - XCTUnwrap(gains.min())
    }

    /// Two voices, one far from the microphone, ten seconds each in turn. The
    /// quiet one is under the gate that integrated loudness uses but over the
    /// one loudness range does.
    func testAWideLoudnessRangeGetsOneGain() async throws {
        let clip = try source("wide", "0.3*sin(2*PI*1000*t)*if(lt(mod(t,20),10),1,0.08)", seconds: 60)
        let json = try await measure(clip).json
        let range = try XCTUnwrap(json["input_lra"].flatMap(Double.init))
        XCTAssertGreaterThan(range, 20, "the fixture has to be past the old limit")

        let output = try await normalize(clip, to: -18)
        let spread = try await gainSpread(from: clip, to: output, at: [4, 14, 24, 34, 44, 54])
        XCTAssertLessThan(spread, 0.05)
        let loudness = try await measure(output).clip.loudness
        XCTAssertEqual(loudness, -18, accuracy: 0.1)
    }

    /// A quiet voice with a short laugh every five seconds. Only the laugh is
    /// limited; the voice around it keeps the one gain.
    func testPeaksPastTheCeilingLeaveTheRestAlone() async throws {
        let clip = try source("laughs", "0.05*sin(2*PI*1000*t)*if(lt(mod(t,5),0.2),8,1)", seconds: 30)
        let output = try await normalize(clip, to: target(for: clip, excess: 4))
        let spread = try await gainSpread(from: clip, to: output, at: [1, 3.5, 6, 12, 18, 23, 28])
        XCTAssertLessThan(spread, 0.05)
        let peak = try await measure(output).clip.truePeak
        XCTAssertLessThanOrEqual(peak, -0.95)
    }

    /// Bursts of noise are the hardest case for a limiter. The sample peaks
    /// must stay at the ceiling. With the native limiter alone the true peaks
    /// land about 3 dB over it, and with the oversampled one alone the samples do.
    func testSharpTransientsStayNearTheCeiling() async throws {
        let clip = try source("hits", "0.1*sin(2*PI*300*t)+0.5*(random(0)*2-1)*exp(-60*mod(t,0.5))", seconds: 12)
        for rate in ClipHackSettings.SampleRate.allCases {
            let output = try await normalize(clip, to: target(for: clip, excess: 8), sampleRate: rate)
            let samplePeak = try await level("Peak level dB", of: output)
            XCTAssertLessThan(samplePeak, -0.999, "samples at \(rate.rawValue) Hz")
            let truePeak = try await measure(output).clip.truePeak
            XCTAssertLessThan(truePeak, 0, "true peak at \(rate.rawValue) Hz")
        }
    }

    /// With every peak under the ceiling, the limiters change nothing.
    /// The tone fades in and out, since the filters ring where one starts cold.
    func testAnOrdinaryClipOnlyChangesLevel() async throws {
        let clip = try source("plain", "0.1*sin(2*PI*1000*t)*min(1,t)*min(1,8-t)", seconds: 8)
        let output = try await normalize(clip, to: -18)
        let before = try await measure(clip).clip, after = try await measure(output).clip
        XCTAssertEqual(after.loudness, -18, accuracy: 0.05)
        XCTAssertEqual(after.truePeak - before.truePeak, after.loudness - before.loudness, accuracy: 0.05)
    }

    /// No loudness can be measured in a clip under 400 ms, so it keeps its level.
    func testAClipTooShortToMeasureKeepsItsLevel() async throws {
        let clip = try source("short", "0.05*sin(2*PI*1000*t)", seconds: 0.3)
        let output = try await normalize(clip, to: -18)
        let before = try await level("RMS level dB", of: clip), after = try await level("RMS level dB", of: output)
        XCTAssertEqual(after, before, accuracy: 0.3)
    }
}
