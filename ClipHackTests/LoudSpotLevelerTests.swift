import AVFoundation
import XCTest
@testable import ClipHackKit

/// Loud Spots' gain curve, worked out from made-up measurements.
@MainActor
final class LoudSpotLevelerTests: XCTestCase {
    /// A measurement of `seconds` of audio whose centred short-term loudness
    /// is `loudness(t)` at each hop's centre `t`, written the way `ebur128`
    /// reports it: each value describes the 3 s ending at its hop.
    private func measurement(seconds: Double, integrated: Double = -30, _ loudness: (Double) -> Double) -> LoudSpotLeveler.Measurement {
        let count = Int((seconds / LoudSpotLeveler.hopSeconds).rounded())
        let lead = 14
        let hops = (0..<count).map { i -> LoudSpotLeveler.Hop in
            let centred = LoudSpotLeveler.hopCentre(max(0, i - lead))
            let l = loudness(centred)
            return LoudSpotLeveler.Hop(time: Double(i) * LoudSpotLeveler.hopSeconds, momentary: l, shortTerm: l)
        }
        return LoudSpotLeveler.Measurement(hops: hops, integrated: integrated)
    }

    func testParseReadsEveryHopAndTheLastIntegratedLoudness() throws {
        let output = """
        frame:0    pts:0       pts_time:0
        lavfi.r128.M=-120.691
        lavfi.r128.S=-120.691
        lavfi.r128.I=-70.000
        lavfi.r128.LRA=0.000
        frame:1    pts:4800    pts_time:0.1
        lavfi.r128.M=-33.5
        lavfi.r128.S=-40.25
        lavfi.r128.I=-31.000
        lavfi.r128.LRA=0.000
        """
        let m = try XCTUnwrap(LoudSpotLeveler.parse(output))
        XCTAssertEqual(m.hops, [
            .init(time: 0, momentary: -120.691, shortTerm: -120.691),
            .init(time: 0.1, momentary: -33.5, shortTerm: -40.25),
        ])
        XCTAssertEqual(m.integrated, -31)
    }

    func testParseGivesNothingForNoFrames() {
        XCTAssertNil(LoudSpotLeveler.parse(""))
    }

    func testOnlyTheLoudStretchIsTurnedDown() throws {
        // 60 s at −33 LUFS with 20 s at −21 in the middle.
        let m = measurement(seconds: 60) { (20..<40).contains($0) ? -21 : -33 }
        let curve = try XCTUnwrap(LoudSpotLeveler.curve(for: m, threshold: 4))
        XCTAssertEqual(curve.typical, -33)
        XCTAssertEqual(curve.threshold, -29)
        for (i, g) in curve.gainsDB.enumerated() {
            let t = LoudSpotLeveler.hopCentre(i)
            XCTAssertLessThanOrEqual(g, 0, "never turned up, at \(t) s")
            if t < 17 || t > 43 {
                XCTAssertEqual(g, 0, accuracy: 1e-9, "left alone at \(t) s")
            }
            if (23..<37).contains(t) {
                XCTAssertEqual(g, -8, accuracy: 0.01, "down to the line at \(t) s")
            }
        }
        // The cut starts before the stretch and ends after it.
        XCTAssertLessThan(curve.gainsDB[Int(19.5 / LoudSpotLeveler.hopSeconds)], -4)
        XCTAssertLessThan(curve.gainsDB[Int(40.5 / LoudSpotLeveler.hopSeconds)], -4)
    }

    func testAFileWithNothingLoudIsLeftAlone() throws {
        let m = measurement(seconds: 30) { _ in -33 }
        let curve = try XCTUnwrap(LoudSpotLeveler.curve(for: m, threshold: 2))
        XCTAssertTrue(curve.isUnity)
    }

    func testAPauseHoldsTheCutAroundItInsteadOfPumping() throws {
        // Loud, then 6 s of silence, then loud again, inside quieter speech.
        let m = measurement(seconds: 80) { t in
            switch t {
            case 20..<30, 36..<46: return -21
            case 30..<36: return -120
            default: return -33
            }
        }
        let curve = try XCTUnwrap(LoudSpotLeveler.curve(for: m, threshold: 4))
        for t in stride(from: 30.0, to: 36.0, by: 0.5) {
            XCTAssertEqual(curve.gainsDB[Int(t / LoudSpotLeveler.hopSeconds)], -8, accuracy: 0.01, "held at \(t) s")
        }
    }

    func testSilenceIsNotTheTypicalLevel() throws {
        // Mostly silence: the speech, not the silence, sets typical.
        let m = measurement(seconds: 60) { t in t < 40 ? -120 : (t < 50 ? -33 : -25) }
        let curve = try XCTUnwrap(LoudSpotLeveler.curve(for: m, threshold: 4))
        XCTAssertEqual(curve.typical, -29, accuracy: 4)
        XCTAssertGreaterThan(curve.typical, -34)
    }

    func testNothingToMeasureGivesNoCurve() {
        XCTAssertNil(LoudSpotLeveler.curve(for: measurement(seconds: 2) { _ in -30 }, threshold: 4), "shorter than a window")
        XCTAssertNil(LoudSpotLeveler.curve(for: measurement(seconds: 30, integrated: -70) { _ in -120 }, threshold: 4), "silent")
    }

    func testMinimumFilterMatchesTheObviousOne() {
        var rng = SystemRandomNumberGenerator()
        let x = (0..<300).map { _ in Double.random(in: -10...0, using: &rng) }
        for radius in [0, 1, 4, 10, 400] {
            let expected = x.indices.map { i in x[max(0, i - radius)...min(x.count - 1, i + radius)].min()! }
            XCTAssertEqual(LoudSpotLeveler.minimumFilter(x, radius: radius), expected, "radius \(radius)")
        }
    }

    func testGaussianKeepsAConstantAndItsEnds() {
        let flat = [Double](repeating: -3, count: 50)
        for (a, b) in zip(LoudSpotLeveler.gaussianFilter(flat, sigma: 5), flat) {
            XCTAssertEqual(a, b, accuracy: 1e-12)
        }
    }

    func testTheControlSignalOutlastsTheAudioAndFollowsTheCurve() throws {
        let m = measurement(seconds: 60) { (20..<40).contains($0) ? -21 : -33 }
        let curve = try XCTUnwrap(LoudSpotLeveler.curve(for: m, threshold: 4))
        let signal = LoudSpotLeveler.controlSignal(curve, duration: 60)
        XCTAssertGreaterThanOrEqual(signal.count, 61 * LoudSpotLeveler.controlRate)
        for i in stride(from: 0, to: curve.gainsDB.count, by: 37) {
            let n = Int((LoudSpotLeveler.hopCentre(i) * Double(LoudSpotLeveler.controlRate)).rounded())
            XCTAssertEqual(Double(signal[n]), pow(10, curve.gainsDB[i] / 20), accuracy: 1e-3, "hop \(i)")
        }
        XCTAssertEqual(signal.last, 1)
    }

    func testTheGainFileIsLittleEndianFloat() {
        let data = LoudSpotLeveler.f32leData([1, 0.5])
        XCTAssertEqual(Array(data), [0x00, 0x00, 0x80, 0x3F, 0x00, 0x00, 0x00, 0x3F])
    }

    // MARK: Settings

    func testTheLevelingChoiceSetsOneLevelerAtATime() {
        var settings = ClipHackSettings()
        XCTAssertEqual(settings.leveling, .off)
        settings.leveling = .loudSpots
        XCTAssertTrue(settings.loudSpotsEnabled)
        XCTAssertFalse(settings.dynamicLevelingEnabled)
        settings.leveling = .dynamic
        XCTAssertFalse(settings.loudSpotsEnabled)
        XCTAssertTrue(settings.dynamicLevelingEnabled)
        settings.leveling = .off
        XCTAssertFalse(settings.loudSpotsEnabled || settings.dynamicLevelingEnabled)
    }

    func testSettingsSavedBeforeLoudSpotsKeepTheirLeveling() throws {
        let old = #"{"dynamicLevelingEnabled":true,"dynamicLevelingAmount":0.25}"#
        let settings = try JSONDecoder().decode(ClipHackSettings.self, from: Data(old.utf8))
        XCTAssertEqual(settings.leveling, .dynamic)
        XCTAssertEqual(settings.dynamicLevelingAmount, 0.25)
        XCTAssertEqual(settings.loudSpotsThreshold, LoudSpotLeveler.defaultThreshold)
    }

    func testTheKnobCoversTheRangeInWholeLU() {
        let range = LoudSpotLeveler.thresholdRange
        XCTAssertEqual(ClipHackControlBar.fraction(2, in: range), 0)
        XCTAssertEqual(ClipHackControlBar.fraction(8, in: range), 1)
        for lu in 2...8 {
            XCTAssertEqual(ClipHackControlBar.value(at: ClipHackControlBar.fraction(Double(lu), in: range), in: range), Double(lu))
        }
    }
}

/// Loud Spots run through `AudioProcessor` and the bundled FFmpeg.
@MainActor
final class LoudSpotProcessingTests: XCTestCase {
    private var workDir: URL!
    private var tools: (ffmpeg: String, ffprobe: String)!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tools = try IntegrationFFmpeg.locate()
        workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cliphack-loudspots-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let workDir { try? FileManager.default.removeItem(at: workDir) }
        try super.tearDownWithError()
    }

    /// Noise at a speaking level, with 12 dB more from 20 s to 30 s.
    private func recording(channels: Int = 1, seconds: Int = 50) throws -> URL {
        let url = workDir.appendingPathComponent("talk-\(channels)-\(seconds).wav")
        try IntegrationFFmpeg.run(ffmpeg: tools.ffmpeg, args: [
            "-nostdin", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "anoisesrc=d=\(seconds):c=pink:r=48000:a=0.02:seed=7",
            "-af", "volume='if(between(t,20,30),4,1)':eval=frame,pan=\(channels)C|"
                + (0..<channels).map { "c\($0)=c0" }.joined(separator: "|"),
            "-c:a", "pcm_s24le", url.path,
        ])
        return url
    }

    private func process(_ input: URL, folder: String, _ change: (inout ClipHackSettings) -> Void) async throws -> URL {
        let out = workDir.appendingPathComponent(folder, isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var settings = ClipHackSettings()
        settings.sampleRate = .s48000
        settings.outputDirectoryPath = out.path
        change(&settings)
        let batch = try await AudioProcessor(settings: settings).run(inputs: [JobInput(id: UUID(), url: input)])
        return try XCTUnwrap(batch.successes.first?.output, batch.failures.map(\.message).joined())
    }

    private func samples(_ url: URL) throws -> [[Float]] {
        let file = try AVAudioFile(forReading: url)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let data = try XCTUnwrap(buffer.floatChannelData)
        return (0..<Int(file.processingFormat.channelCount)).map { Array(UnsafeBufferPointer(start: data[$0], count: Int(buffer.frameLength))) }
    }

    private func rmsDB(_ x: ArraySlice<Float>) -> Double {
        10 * log10(x.reduce(0) { $0 + Double($1) * Double($1) } / Double(x.count))
    }

    func testTheLoudStretchComesDownAndTheRestIsUntouched() async throws {
        let input = try recording()
        let plain = try samples(await process(input, folder: "plain") { _ in })
        let leveled = try samples(await process(input, folder: "leveled") {
            $0.leveling = .loudSpots
            $0.loudSpotsThreshold = 4
        })
        let sr = 48_000
        XCTAssertEqual(leveled[0].count, plain[0].count, "as long as it was")

        // The middle of the loud stretch is turned down by about 12 − 4 dB.
        let middle = (23 * sr)..<(27 * sr)
        XCTAssertEqual(rmsDB(plain[0][middle]) - rmsDB(leveled[0][middle]), 8, accuracy: 1)

        // Well away from it, every sample is what it would have been.
        for range in [(1 * sr)..<(15 * sr), (35 * sr)..<(49 * sr)] {
            XCTAssertTrue(leveled[0][range] == plain[0][range], "\(range)")
        }
    }

    /// Stereo output keeps every channel of a source with more than two, so the
    /// one gain has to reach however many there are, whatever their layout.
    func testEveryChannelTakesTheSameGain() async throws {
        for channels in [2, 3, 4, 6, 8, 9] {
            let input = try recording(channels: channels)
            let plain = try samples(await process(input, folder: "plain-\(channels)") { $0.stereoOutput = true })
            let leveled = try samples(await process(input, folder: "leveled-\(channels)") {
                $0.stereoOutput = true
                $0.leveling = .loudSpots
            })
            XCTAssertEqual(leveled.count, channels)
            XCTAssertEqual(leveled[0].count, 50 * 48_000)
            let middle = (23 * 48_000)..<(27 * 48_000)
            // A channel the layout's remix leaves silent has no cut to compare.
            let cuts = zip(plain, leveled).compactMap { before, after -> Double? in
                let level = rmsDB(before[middle])
                return level > -100 ? level - rmsDB(after[middle]) : nil
            }
            XCTAssertGreaterThanOrEqual(cuts.count, 2)
            for cut in cuts { XCTAssertEqual(cut, 8, accuracy: 1.5, "\(channels) channels") }
            XCTAssertLessThan(try XCTUnwrap(cuts.max()) - XCTUnwrap(cuts.min()), 0.01, "\(channels) channels")
        }
    }

    /// The loud stretch peaks 4 dB past full scale on its way in, and under the
    /// ceiling once it is turned down. Nothing may cut those peaks off before
    /// that, so the clip comes out as the same audio 12 dB lower does.
    func testPeaksPastFullScaleReachTheLevelerWhole() async throws {
        var outputs: [[Float]] = []
        for (name, level) in [("hot", 0.4), ("low", 0.1)] {
            let url = workDir.appendingPathComponent("\(name).wav")
            try IntegrationFFmpeg.run(ffmpeg: tools.ffmpeg, args: [
                "-nostdin", "-loglevel", "error", "-y", "-f", "lavfi",
                "-i", "aevalsrc='\(level)*sin(2*PI*1000*t)*if(between(t,20,30),4,1)':s=48000:d=50",
                "-c:a", "pcm_f32le", url.path,
            ])
            outputs.append(try samples(await process(url, folder: name) { $0.leveling = .loudSpots })[0])
        }
        let middle = (23 * 48_000)..<(27 * 48_000)
        XCTAssertGreaterThan(outputs[0][middle].max() ?? 0, 0.5)
        let worst = middle.map { abs(outputs[0][$0] / 4 - outputs[1][$0]) }.max() ?? 1
        XCTAssertLessThan(worst, 0.0005)
    }

    /// A clip shorter than one 3 s window has nothing to level against, and
    /// comes out as it would with leveling off.
    func testAShortClipPassesThrough() async throws {
        let input = try recording(seconds: 2)
        let plain = try samples(await process(input, folder: "plain") { _ in })
        let leveled = try samples(await process(input, folder: "leveled") { $0.leveling = .loudSpots })
        XCTAssertFalse(plain[0].isEmpty)
        XCTAssertTrue(leveled == plain)
    }
}
