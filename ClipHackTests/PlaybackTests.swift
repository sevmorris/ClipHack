import XCTest
import AVFoundation
@testable import ClipHackKit

/// Waveform playback: loudness matching on ClipHack's scale, the source and
/// output a row plays (from the Trash too), the switch between them, the
/// per-channel loudness the match relies on, what a stream actually plays
/// (rendered offline, so no audio device is needed), and how the controller
/// follows the detail pane.
@MainActor
final class PlaybackTests: XCTestCase {

    private var workDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cliphack-playback-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        // PlaybackController keeps Match Loudness in ClipHackSettings.store.
        try ScratchDefaults.install()
    }

    override func tearDownWithError() throws {
        ScratchDefaults.uninstall()
        try? FileManager.default.removeItem(at: workDir)
        try super.tearDownWithError()
    }

    // MARK: - Loudness match

    /// ClipHack's analyzer sums its channels' energy, as BS.1770 does, so a
    /// stereo file plays at its figure from two speakers, and a mono file,
    /// played from both, 3 dB above its figure.
    func testMonoIsHeardThreeDecibelsAboveItsFigure() throws {
        XCTAssertEqual(try XCTUnwrap(LoudnessMatch.heard(lufs: -20, channels: 1)), -20 + 10 * log10(2.0), accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(LoudnessMatch.heard(lufs: -20, channels: 2)), -20, accuracy: 1e-9)
    }

    /// The scale the match assumes is the analyzer's: a stereo file of two
    /// identical channels reads 3 dB above a mono file of one of them, which is
    /// how that mono file sounds from both speakers. Heard, the two are alike.
    func testIdenticalStereoAndItsMonoAreHeardAlike() async throws {
        let stereo = workDir.appendingPathComponent("dual.wav")
        try writeWAV(at: stereo, seconds: 2, channels: [(440, 0.3), (440, 0.3)])
        let mono = workDir.appendingPathComponent("mono.wav")
        try writeWAV(at: mono, seconds: 2, channels: [(440, 0.3)])

        let stereoLUFS = try await AudioAnalyzer.analyze(url: stereo).lufs
        let monoLUFS = try await AudioAnalyzer.analyze(url: mono).lufs
        XCTAssertEqual(stereoLUFS, monoLUFS + 10 * log10(2.0), accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(LoudnessMatch.heard(lufs: stereoLUFS, channels: 2)),
                       try XCTUnwrap(LoudnessMatch.heard(lufs: monoLUFS, channels: 1)), accuracy: 0.01)
    }

    /// Nothing to match: no measurement, silence, or a channel layout playback
    /// folds down without one.
    func testHeardLoudnessIsUnknownWhenItCannotBeCompared() {
        XCTAssertNil(LoudnessMatch.heard(lufs: nil, channels: 2))
        XCTAssertNil(LoudnessMatch.heard(lufs: -20, channels: nil))
        XCTAssertNil(LoudnessMatch.heard(lufs: -70, channels: 2))
        XCTAssertNil(LoudnessMatch.heard(lufs: -144, channels: 1))
        XCTAssertNil(LoudnessMatch.heard(lufs: -20, channels: 6))
    }

    /// The louder side comes down to the quieter; nothing goes up.
    func testGainsTurnTheLouderSideDown() {
        let louderOutput = LoudnessMatch.gains(source: -30, output: -18, enabled: true)
        XCTAssertEqual(louderOutput.source, 0)
        XCTAssertEqual(louderOutput.output, -12, accuracy: 1e-9)

        let louderSource = LoudnessMatch.gains(source: -16, output: -19.5, enabled: true)
        XCTAssertEqual(louderSource.source, -3.5, accuracy: 1e-9)
        XCTAssertEqual(louderSource.output, 0)
    }

    func testGainsAreUnityWhenOffOrUnknown() {
        XCTAssertTrue(LoudnessMatch.gains(source: -30, output: -18, enabled: false) == (0, 0))
        XCTAssertTrue(LoudnessMatch.gains(source: nil, output: -18, enabled: true) == (0, 0))
        XCTAssertTrue(LoudnessMatch.gains(source: -30, output: nil, enabled: true) == (0, 0))
    }

    // MARK: - What a row plays

    private func processedFile(sourceChannel: Int?) -> FileItem {
        var file = FileItem(url: URL(fileURLWithPath: "/tmp/clips/talk.mp3"))
        file.fileInfo = FileInfo(format: "MP3", sampleRate: 48000, channelCount: 2, bitDepth: nil, duration: 60, bitRate: 192_000)
        file.analysisStats = AudioStats(rms: -20, peak: -3, crest: 17, lufs: -21, channelLUFS: [-24, -27])
        file.status = .processed(outputURL: URL(fileURLWithPath: "/tmp/clips/talk-44kclipped-1dB.wav"))
        file.outputSourceChannel = sourceChannel
        file.outputStats = AudioStats(rms: -18, peak: -1, crest: 17, lufs: -19)
        file.outputFileInfo = FileInfo(format: "WAV", sampleRate: 44100, channelCount: sourceChannel == nil ? 2 : 1, bitDepth: 24, duration: 60, bitRate: nil)
        return file
    }

    func testPairBeforeProcessingIsTheSourceAlone() {
        var file = FileItem(url: URL(fileURLWithPath: "/tmp/raw.wav"))
        file.fileInfo = FileInfo(format: "WAV", sampleRate: 48000, channelCount: 2, bitDepth: 24, duration: 30, bitRate: nil)
        file.status = .ready(AudioStats(rms: -20, peak: -3, crest: 17, lufs: -23))

        let pair = PlaybackPair.make(for: file)
        XCTAssertNil(pair.output)
        XCTAssertNil(pair.source.channel)
        XCTAssertEqual(try XCTUnwrap(pair.source.loudness), -23, accuracy: 1e-9, "a stereo file plays at its figure")
        XCTAssertEqual(pair.source.duration, 30)
        XCTAssertEqual(pair.audible, .source)
    }

    /// Mono, right, from a stereo clip: the source plays its right channel
    /// alone, matched by that channel's own loudness.
    func testPairForOneChannelOfASource() throws {
        var file = processedFile(sourceChannel: 1)

        let pair = PlaybackPair.make(for: file)
        XCTAssertEqual(pair.source.channel, 1)
        XCTAssertEqual(try XCTUnwrap(pair.source.loudness), -27 + LoudnessMatch.dualMonoOffset, accuracy: 1e-9)
        XCTAssertEqual(pair.output?.url.lastPathComponent, "talk-44kclipped-1dB.wav")
        XCTAssertEqual(try XCTUnwrap(pair.output?.loudness), -19 + LoudnessMatch.dualMonoOffset, accuracy: 1e-9)
        XCTAssertEqual(pair.output?.duration, 60)
        XCTAssertEqual(pair.audible, .output)

        file.showingSource = true
        XCTAssertEqual(PlaybackPair.make(for: file).audible, .source)
    }

    func testPairForAStereoOutputPlaysEverySourceChannel() throws {
        let pair = PlaybackPair.make(for: processedFile(sourceChannel: nil))
        XCTAssertNil(pair.source.channel)
        XCTAssertEqual(try XCTUnwrap(pair.source.loudness), -21, accuracy: 1e-9, "a stereo file plays at its figure")
    }

    /// Trash Originals, on by default, moves the source after processing; it
    /// still plays from where the Trash put it.
    func testTheSourcePlaysFromTheTrash() {
        var file = processedFile(sourceChannel: nil)
        let inTrash = URL(fileURLWithPath: "/Users/someone/.Trash/talk.mp3")
        file.originalTrashed = true
        file.trashedURL = inTrash

        XCTAssertEqual(PlaybackPair.make(for: file).source.url, inTrash)
        file.showingSource = true
        XCTAssertEqual(file.displayedAudioURL, inTrash, "the closest zoom reads the source from the Trash too")
    }

    /// What the pane shows follows the switch: the output's waveform, stats
    /// and format once they land, the source's while SOURCE is selected.
    func testThePaneShowsTheSideSelected() {
        let sourceWave = WaveformData(peaks: [0.5], channelPeaks: [[0.5], [0.5]], channelCount: 2)
        let outputWave = WaveformData(peaks: [0.9], channelPeaks: [[0.9]], channelCount: 1)
        var file = processedFile(sourceChannel: 0)
        file.waveform = sourceWave

        XCTAssertTrue(file.isShowingOutput)
        XCTAssertEqual(file.displayedWaveform, sourceWave, "the source's until the output's lands")
        XCTAssertEqual(file.displayedAudioURL, file.url, "and its samples with it")

        file.outputWaveform = outputWave
        XCTAssertEqual(file.displayedWaveform, outputWave)
        XCTAssertEqual(file.displayedStats?.lufs, -19)
        XCTAssertEqual(file.displayedFileInfo?.format, "WAV")
        XCTAssertEqual(file.displayedAudioURL, file.outputURL)

        file.showingSource = true
        XCTAssertFalse(file.isShowingOutput)
        XCTAssertEqual(file.displayedWaveform, sourceWave)
        XCTAssertEqual(file.displayedStats?.lufs, -21)
        XCTAssertEqual(file.displayedFileInfo?.format, "MP3")
    }

    /// The colours and the hover readout's loudness come from the file whose
    /// waveform is drawn. The output's stats and waveform land in either
    /// order, and neither may show with the source's.
    func testTheColoursFollowTheWaveformDrawn() {
        func stats(_ lufs: Float) -> AudioStats {
            AudioStats(rms: -20, peak: -3, crest: 17, lufs: Double(lufs), loudness: LoudnessMap(
                shortTerm: [lufs], integrated: lufs, bucketSeconds: 60, loudestStart: 0
            ))
        }
        let wave = WaveformData(peaks: [0.5], channelPeaks: [[0.5]], channelCount: 1)
        var file = processedFile(sourceChannel: nil)
        file.waveform = wave
        file.analysisStats = stats(-21)
        file.outputStats = stats(-19)
        XCTAssertEqual(file.displayedLoudness?.integrated, -21, "the source's waveform is still drawn")

        file.outputWaveform = wave
        XCTAssertEqual(file.displayedLoudness?.integrated, -19)

        file.outputStats = nil
        XCTAssertNil(file.displayedLoudness, "the output is drawn and not measured yet")

        file.showingSource = true
        XCTAssertEqual(file.displayedLoudness?.integrated, -21)
    }

    func testTheViewModelSwitchesBetweenSourceAndOutput() {
        let vm = ContentViewModel()
        let processed = processedFile(sourceChannel: nil)
        let pending = FileItem(url: URL(fileURLWithPath: "/tmp/clips/other.wav"))
        vm.files = [processed, pending]

        vm.toggleSource(id: processed.id)
        XCTAssertTrue(vm.files[0].showingSource)
        vm.toggleSource(id: processed.id)
        XCTAssertFalse(vm.files[0].showingSource)
        vm.showSource(id: processed.id)
        XCTAssertTrue(vm.files[0].showingSource)
        vm.showOutput(id: processed.id)
        XCTAssertFalse(vm.files[0].showingSource)

        vm.toggleSource(id: pending.id)
        vm.showSource(id: pending.id)
        XCTAssertFalse(vm.files[1].showingSource, "a clip with no output has nothing to switch from")
    }

    // MARK: - Controller

    /// What reloads and what carries on, without playing anything.
    func testControllerKeepsItsPlaceForTheSameFileAndResetsForAnother() {
        let playback = PlaybackController()
        let source = PlaybackItem(url: URL(fileURLWithPath: "/tmp/a.wav"), channel: nil, loudness: -24, duration: 100)
        let output = PlaybackItem(url: URL(fileURLWithPath: "/tmp/a-out.wav"), channel: nil, loudness: -18, duration: 100)
        let id = UUID()

        playback.load(PlaybackPair(fileID: id, source: source, output: output, audible: .output))
        playback.seek(toFraction: 0.25)
        XCTAssertEqual(playback.anchor, 25, accuracy: 1e-9)

        // Switching sides, or a measurement landing, keeps the place.
        playback.load(PlaybackPair(fileID: id, source: source, output: output, audible: .source))
        XCTAssertEqual(playback.anchor, 25, accuracy: 1e-9)
        XCTAssertEqual(playback.audible, .source)

        // So does the source moving to the Trash.
        let trashed = PlaybackItem(url: URL(fileURLWithPath: "/Users/someone/.Trash/a.wav"), channel: nil, loudness: -24, duration: 100)
        playback.load(PlaybackPair(fileID: id, source: trashed, output: output, audible: .output))
        XCTAssertEqual(playback.anchor, 25, accuracy: 1e-9)

        // Another file starts from the top.
        playback.load(PlaybackPair(fileID: UUID(), source: output, output: nil, audible: .source))
        XCTAssertEqual(playback.anchor, 0)
        XCTAssertFalse(playback.isPlaying)

        playback.load(nil)
        XCTAssertNil(playback.pair)
    }

    func testControllerMatchesLoudnessAndRemembersTheChoice() {
        let playback = PlaybackController()
        XCTAssertTrue(playback.matchLoudness, "on by default")
        let source = PlaybackItem(url: URL(fileURLWithPath: "/tmp/a.wav"), channel: nil, loudness: -24, duration: 10)
        let output = PlaybackItem(url: URL(fileURLWithPath: "/tmp/a-out.wav"), channel: nil, loudness: -18, duration: 10)
        playback.load(PlaybackPair(fileID: UUID(), source: source, output: output, audible: .output))

        XCTAssertTrue(playback.canMatchLoudness)
        XCTAssertEqual(playback.gains.output, -6, accuracy: 1e-9)

        playback.matchLoudness = false
        XCTAssertEqual(playback.gains.output, 0)
        XCTAssertFalse(PlaybackController().matchLoudness, "kept in the settings store")
    }

    func testPairsPlayTheSameAudioRegardlessOfWhatIsKnownAboutIt() {
        let id = UUID()
        let a = PlaybackPair(
            fileID: id,
            source: PlaybackItem(url: URL(fileURLWithPath: "/tmp/a.wav"), channel: 0, loudness: nil, duration: nil),
            output: nil,
            audible: .source
        )
        let measured = PlaybackPair(
            fileID: id,
            source: PlaybackItem(url: URL(fileURLWithPath: "/tmp/a.wav"), channel: 0, loudness: -20, duration: 9),
            output: nil,
            audible: .source
        )
        let otherChannel = PlaybackPair(
            fileID: id,
            source: PlaybackItem(url: URL(fileURLWithPath: "/tmp/a.wav"), channel: 1, loudness: -20, duration: 9),
            output: nil,
            audible: .source
        )
        XCTAssertTrue(PlaybackController.playSameAudio(a, measured))
        XCTAssertFalse(PlaybackController.playSameAudio(a, otherChannel))
        XCTAssertFalse(PlaybackController.playSameAudio(a, nil))
    }

    // MARK: - Per-channel loudness

    /// Each channel of a stereo file is measured on its own, and measures as a
    /// mono file of that channel would.
    func testAnalyzerMeasuresEachChannelOfAStereoFile() async throws {
        let stereo = workDir.appendingPathComponent("stereo.wav")
        // The level is spelled out as a Float: Xcode 26.3's compiler cannot
        // infer it inside the tuple, and stops on "cannot convert Double".
        let tenDecibelsDown = Float(0.3 * pow(10.0, -10.0 / 20))
        try writeWAV(at: stereo, seconds: 2, channels: [(440, 0.3), (440, tenDecibelsDown)])
        let left = workDir.appendingPathComponent("left.wav")
        try writeWAV(at: left, seconds: 2, channels: [(440, 0.3)])

        let stats = try await AudioAnalyzer.analyze(url: stereo)
        let perChannel = try XCTUnwrap(stats.channelLUFS)
        XCTAssertEqual(perChannel.count, 2)
        let monoLeft = try await AudioAnalyzer.analyze(url: left)
        XCTAssertNil(monoLeft.channelLUFS)
        XCTAssertEqual(perChannel[0], monoLeft.lufs, accuracy: 0.01)
        XCTAssertEqual(perChannel[0] - perChannel[1], 10, accuracy: 0.01)
    }

    // MARK: - What a stream plays

    func testStereoPlaysAsItIs() throws {
        let url = workDir.appendingPathComponent("lr.wav")
        try writeWAV(at: url, seconds: 1, channels: [(440, 0.5), (1000, 0.25)])

        let out = try render(PlaybackItem(url: url, channel: nil, loudness: nil, duration: nil), seconds: 1)

        XCTAssertEqual(rms(out, channel: 0), 0.5 / sqrt(2), accuracy: 0.01)
        XCTAssertEqual(rms(out, channel: 1), 0.25 / sqrt(2), accuracy: 0.01)
    }

    /// The channel an output was made from plays alone, at full level, in both
    /// speakers.
    func testOneChannelPlaysInBothSpeakers() throws {
        let url = workDir.appendingPathComponent("lr.wav")
        try writeWAV(at: url, seconds: 1, channels: [(440, 0.5), (1000, 0.25)])

        let out = try render(PlaybackItem(url: url, channel: 1, loudness: nil, duration: nil), seconds: 1)

        XCTAssertEqual(rms(out, channel: 0), 0.25 / sqrt(2), accuracy: 0.01)
        XCTAssertEqual(rms(out, channel: 1), 0.25 / sqrt(2), accuracy: 0.01)
        XCTAssertEqual(maxDifference(out), 0, accuracy: 1e-6)
    }

    /// A mono file plays at full level in both speakers, which is what the
    /// dual-mono offset assumes.
    func testMonoPlaysAsDualMonoAtFullLevel() throws {
        let url = workDir.appendingPathComponent("mono.wav")
        try writeWAV(at: url, seconds: 1, channels: [(440, 0.5)])

        let out = try render(PlaybackItem(url: url, channel: nil, loudness: nil, duration: nil), seconds: 1)

        XCTAssertEqual(rms(out, channel: 0), 0.5 / sqrt(2), accuracy: 0.01)
        XCTAssertEqual(maxDifference(out), 0, accuracy: 1e-6)
    }

    /// The node's volume is the gain a match applies, in amplitude.
    func testVolumeScalesWhatIsHeard() throws {
        let url = workDir.appendingPathComponent("mono.wav")
        try writeWAV(at: url, seconds: 1, channels: [(440, 0.5)])

        let out = try render(PlaybackItem(url: url, channel: nil, loudness: nil, duration: nil), seconds: 1,
                             volume: LoudnessMatch.amplitude(dB: -6))

        XCTAssertEqual(rms(out, channel: 0), 0.5 / sqrt(2) * pow(10, -6.0 / 20), accuracy: 0.01)
    }

    /// A stream starts where it is asked to, says when it has played to the
    /// end, and has nothing to queue past it.
    func testStreamStartsWhereAskedAndReportsTheEnd() throws {
        let url = workDir.appendingPathComponent("mono.wav")
        try writeWAV(at: url, seconds: 1, channels: [(440, 0.5)])
        let stream = try PlaybackStream(item: PlaybackItem(url: url, channel: nil, loudness: nil, duration: nil))
        XCTAssertEqual(stream.duration, 1, accuracy: 1e-9)
        XCTAssertFalse(stream.prepare(at: 1.5))

        let ended = expectation(description: "played to the end")
        stream.onFinished = { ended.fulfill() }
        let out = try render(stream, startAt: 0.5, seconds: 1)

        // Half a second of tone, then silence.
        XCTAssertEqual(rms(out, channel: 0, frames: 2_400..<21_600), 0.5 / sqrt(2), accuracy: 0.01)
        XCTAssertEqual(rms(out, channel: 0, frames: 26_400..<48_000), 0, accuracy: 1e-6)
        wait(for: [ended], timeout: 2)
    }

    // MARK: - Helpers

    private func writeWAV(at url: URL, seconds: Double, sampleRate: Double = 48_000, channels: [(Double, Float)]) throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: AVAudioChannelCount(channels.count)))
        let frames = AVAudioFrameCount(seconds * sampleRate)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        let data = try XCTUnwrap(buffer.floatChannelData)
        for (ch, (hz, amplitude)) in channels.enumerated() {
            for i in 0..<Int(frames) {
                data[ch][i] = amplitude * Float(sin(2 * .pi * hz * Double(i) / sampleRate))
            }
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
    }

    private func render(_ item: PlaybackItem, seconds: Double, volume: Float = 1) throws -> AVAudioPCMBuffer {
        let stream = try PlaybackStream(item: item)
        return try render(stream, startAt: 0, seconds: seconds, volume: volume)
    }

    /// Renders `seconds` of `stream` through an engine like the controller's,
    /// offline, at the file's own rate.
    private func render(_ stream: PlaybackStream, startAt start: TimeInterval, seconds: Double, volume: Float = 1) throws -> AVAudioPCMBuffer {
        let engine = AVAudioEngine()
        let format = stream.format
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        engine.attach(stream.node)
        engine.connect(stream.node, to: engine.mainMixerNode, format: format)
        try engine.start()
        defer { engine.stop() }

        XCTAssertTrue(stream.prepare(at: start))
        stream.node.volume = volume
        stream.node.play()

        let total = AVAudioFrameCount(seconds * format.sampleRate)
        let out = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: total))
        let chunk = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096))
        while out.frameLength < total {
            let want = min(4096, total - out.frameLength)
            let status = try engine.renderOffline(want, to: chunk)
            XCTAssertEqual(status, .success)
            for ch in 0..<Int(out.format.channelCount) {
                (out.floatChannelData![ch] + Int(out.frameLength)).update(from: chunk.floatChannelData![ch], count: Int(chunk.frameLength))
            }
            out.frameLength += chunk.frameLength
        }
        return out
    }

    /// RMS over the middle of the render by default, clear of any edge.
    private func rms(_ buffer: AVAudioPCMBuffer, channel: Int, frames: Range<Int>? = nil) -> Double {
        let n = Int(buffer.frameLength)
        let range = frames ?? (n / 10)..<(n * 9 / 10)
        let data = buffer.floatChannelData![channel]
        let sum = range.reduce(0.0) { $0 + Double(data[$1] * data[$1]) }
        return sqrt(sum / Double(range.count))
    }

    private func maxDifference(_ buffer: AVAudioPCMBuffer) -> Double {
        let l = buffer.floatChannelData![0], r = buffer.floatChannelData![1]
        return (0..<Int(buffer.frameLength)).reduce(0.0) { max($0, Double(abs(l[$1] - r[$1]))) }
    }
}
