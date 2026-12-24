import AVFoundation
import XCTest
@testable import ClipHackKit

/// Cuts made through the view model, on real files with the bundled FFmpeg.
@MainActor
final class ContentViewModelCuttingTests: XCTestCase {
    private var root: URL!
    private var clips: URL!
    private let fm = FileManager.default
    private let outputName = "Drill 0.08 to .05-44knorm-clipped-1dB.wav"

    override func setUp() async throws {
        _ = try IntegrationFFmpeg.locate()
        try ScratchDefaults.install()
        root = fm.temporaryDirectory.appendingPathComponent("cutting-\(UUID().uuidString)", isDirectory: true)
        clips = try makePreppedEpisode("HT_0400 2027-01-12", in: root).clipsFolder
    }

    override func tearDown() async throws {
        try? fm.removeItem(at: root)
        ScratchDefaults.uninstall()
    }

    /// A processed row over a 10 s, 24-bit file whose every sample differs from
    /// its neighbours, so a cut a sample out shows.
    private func makeRow(cut: String? = nil) async throws -> (vm: ContentViewModel, id: UUID, output: URL) {
        let output = clips.appendingPathComponent(outputName)
        try IntegrationFFmpeg.run(ffmpeg: IntegrationFFmpeg.locate().ffmpeg, args: [
            "-nostdin", "-loglevel", "error", "-f", "lavfi",
            "-i", "anoisesrc=duration=10:sample_rate=44100:amplitude=0.3:seed=7",
            "-c:a", "pcm_s24le", output.path,
        ])
        let vm = ContentViewModel()
        var item = FileItem(url: clips.appendingPathComponent("Drill 0.08 to .05.m4a"))
        item.originalTrashed = true
        item.cut = cut
        item.status = .processed(outputURL: output)
        item.outputFileInfo = try await AudioAnalyzer.info(url: output)
        item.outputStats = try await AudioAnalyzer.analyze(url: output)
        vm.files = [item]
        return (vm, item.id, output)
    }

    private func samples(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: try XCTUnwrap(buffer.floatChannelData)[0], count: Int(buffer.frameLength)))
    }

    private func names(_ folder: URL) throws -> [String] {
        try fm.contentsOfDirectory(atPath: folder.path).sorted()
    }

    func testSavingACutKeepsTheNameAndEverySampleOfWhatItKeeps() async throws {
        let (vm, id, output) = try await makeRow()
        let uncut = try samples(output)
        let uncutLUFS = vm.files[0].outputStats?.lufs
        vm.cuts.set(CutRange(start: 2, end: 5.5), for: id, duration: 10)

        await vm.saveCut(id)

        XCTAssertNil(vm.alertMessage)
        XCTAssertEqual(try samples(output), Array(uncut[88_200..<242_550]))
        let file = vm.files[0]
        XCTAssertEqual(file.outputURL, output)
        XCTAssertEqual(file.outputFileInfo?.duration ?? 0, 3.5, accuracy: 1e-6)
        XCTAssertEqual(file.outputFileInfo?.bitDepth, 24)
        XCTAssertNotNil(file.outputWaveform)
        XCTAssertEqual(file.outputCut?.uncutLUFS, uncutLUFS)
        XCTAssertNil(vm.cuts.range(id))
        XCTAssertEqual(try samples(XCTUnwrap(file.uncutURL)), uncut, "the uncut copy was made first")
        XCTAssertEqual(try names(clips), [outputName, "orig"], "no temporary file is left")
    }

    func testUndoBringsTheClipBackWithTheCutMarked() async throws {
        let (vm, id, output) = try await makeRow()
        let uncut = try Data(contentsOf: output)
        vm.cuts.set(CutRange(start: 2, end: 8), for: id, duration: 10)
        await vm.saveCut(id)
        // A second cut is on the first one's timeline.
        vm.cuts.set(CutRange(start: 1, end: 4), for: id, duration: 6)
        await vm.saveCut(id)
        XCTAssertEqual(vm.files[0].outputCut?.range, CutRange(start: 3, end: 6))
        XCTAssertEqual(vm.files[0].outputFileInfo?.duration ?? 0, 3, accuracy: 1e-6)

        await vm.undoCut(id)

        XCTAssertNil(vm.alertMessage)
        XCTAssertEqual(try Data(contentsOf: output), uncut)
        XCTAssertNil(vm.files[0].outputCut)
        XCTAssertEqual(vm.cuts.range(id), CutRange(start: 3, end: 6))
    }

    func testANewClipIsNamedByItsCutAndLeavesTheFirstAlone() async throws {
        let (vm, id, output) = try await makeRow(cut: "0:08 to :05")
        let uncut = try Data(contentsOf: output)
        vm.cuts.set(CutRange(start: 6, end: 9), for: id, duration: 10)

        await vm.saveCutAsNewClip(id)

        XCTAssertNil(vm.alertMessage)
        XCTAssertEqual(try Data(contentsOf: output), uncut)
        XCTAssertEqual(vm.files.count, 2)
        let clip = vm.files[1]
        let name = "Drill .04 to .01-44knorm-clipped-1dB.wav"
        XCTAssertEqual(clip.displayName, name)
        XCTAssertEqual(clip.outputFileInfo?.duration ?? 0, 3, accuracy: 1e-6)
        XCTAssertEqual(try names(clips.appendingPathComponent("orig")), [name], "the skill pairs the copy by name")

        await vm.undoCut(clip.id)
        XCTAssertEqual(vm.files[1].outputFileInfo?.duration ?? 0, 10, accuracy: 1e-6)
    }

    func testAFileChangedElsewhereIsLeftAlone() async throws {
        let (vm, id, output) = try await makeRow()
        try await ClipTrimmer.trim(output, to: CutRange(start: 0, end: 4), output: clips.appendingPathComponent("x.wav"))
        _ = try fm.replaceItemAt(output, withItemAt: clips.appendingPathComponent("x.wav"))
        let changed = try Data(contentsOf: output)
        vm.cuts.set(CutRange(start: 1, end: 3), for: id, duration: 10)

        await vm.saveCut(id)

        XCTAssertEqual(vm.alertTitle, "Cut Not Saved")
        XCTAssertEqual(try Data(contentsOf: output), changed)
        XCTAssertNotNil(vm.cuts.range(id), "the marks stay")
    }

    func testRenamingAProcessedClipKeepsItsEndingAndTakesTheCopyAlong() async throws {
        let (vm, id, output) = try await makeRow()
        vm.files[0].uncutURL = try ProcessedBackup.copy(output)

        vm.beginRename(id)
        XCTAssertEqual(vm.renameField, "Drill 0.08 to .05")
        vm.renameField = "Trump drill"
        vm.confirmRename()

        let name = "Trump drill-44knorm-clipped-1dB.wav"
        XCTAssertNil(vm.alertMessage)
        XCTAssertEqual(vm.files[0].displayName, name)
        XCTAssertEqual(try names(clips), [name, "orig"])
        XCTAssertEqual(try names(clips.appendingPathComponent("orig")), [name])
    }

    func testChangingAProcessedClipsCutRenamesAndMarksIt() async throws {
        let (vm, id, _) = try await makeRow(cut: "0:08 to :05")
        vm.setCut(":07 to :03", for: id)
        XCTAssertNil(vm.alertMessage)
        XCTAssertEqual(vm.files[0].displayName, "Drill .07 to .03-44knorm-clipped-1dB.wav")
        XCTAssertEqual(vm.cuts.range(id)?.start ?? 0, 3, accuracy: 1e-6)
        XCTAssertEqual(vm.cuts.range(id)?.end ?? 0, 7, accuracy: 1e-6)
    }

    // MARK: - Processing

    private func waitUntil(_ what: String, _ condition: () -> Bool) async throws {
        for _ in 0..<600 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(condition(), what)
    }

    private func process(_ source: URL, preset: String, outputTo chosen: URL? = nil) async throws -> ContentViewModel {
        let vm = ContentViewModel()
        vm.trashOriginalsEnabled = false
        vm.openSession(try XCTUnwrap(ClipSessionStore.newestEpisode(inRoot: root)))
        if let chosen { vm.settings.outputDirectoryPath = chosen.path }
        vm.applyPreset(try XCTUnwrap(ClipHackPreset.builtIn.first { $0.name == preset }))
        vm.addFiles([source])
        try await waitUntil("analyzed") { vm.hasProcessableFiles }
        vm.process()
        if vm.isProcessing { try await waitUntil("processed") { !vm.isProcessing } }
        return vm
    }

    /// The folder's name alone: a scan spells the temporary folder's path
    /// /private/var, and the test /var.
    private func savedFolder(_ settings: ClipHackSettings) -> String? {
        settings.outputDirectoryPath.map { URL(fileURLWithPath: $0).lastPathComponent }
    }

    private func dropped(_ name: String) throws -> URL {
        try IntegrationFFmpeg.makeSineWAV(
            ffmpeg: IntegrationFFmpeg.locate().ffmpeg, directory: root, name: name,
            durationSeconds: 5, sampleRate: 44_100)
    }

    func testVoicemailsGoToTheEpisodesVMFolderAndTakeAPlainName() async throws {
        let vmFolder = clips.deletingLastPathComponent().appendingPathComponent("vm", isDirectory: true)
        try fm.createDirectory(at: vmFolder, withIntermediateDirectories: true)

        let vm = try await process(dropped("voicemail-123.wav"), preset: "Voicemail")

        XCTAssertNil(vm.alertMessage)
        XCTAssertEqual(try names(vmFolder), ["voicemail-123-44knorm-clipped-1dB.wav"], "and no orig folder")
        XCTAssertEqual(try names(clips), [])
        XCTAssertEqual(savedFolder(vm.settings), clips.lastPathComponent, "the saved folder is not touched")

        XCTAssertEqual(vm.renameFile(id: vm.files[0].id, to: "Bob from Ohio"), .renamed)
        XCTAssertEqual(try names(vmFolder), ["Bob from Ohio.wav"])

        vm.applyPreset(ClipHackPreset(name: "Mine", settings: vm.settings))
        XCTAssertEqual(savedFolder(vm.processingSettings), clips.lastPathComponent)
    }

    func testVoicemailWithNoVMFolderSaysSoAndProcessesNothing() async throws {
        let vm = try await process(dropped("voicemail.wav"), preset: "Voicemail")
        XCTAssertEqual(vm.alertTitle, "No Voicemail Folder")
        XCTAssertFalse(vm.files[0].isProcessed)
        XCTAssertEqual(try names(clips), [])
    }

    func testTheClipsPresetSavesInTheClipsFolderWhateverOutputDirSays() async throws {
        let elsewhere = root.appendingPathComponent("elsewhere", isDirectory: true)
        try fm.createDirectory(at: elsewhere, withIntermediateDirectories: true)

        let vm = try await process(dropped("drill.wav"), preset: "Clips", outputTo: elsewhere)

        XCTAssertNil(vm.alertMessage)
        XCTAssertEqual(try names(clips), ["drill-44knorm-clipped-1dB.wav", "orig"], "with its uncut copy")
        XCTAssertEqual(try names(elsewhere), [])
        XCTAssertFalse(vm.files[0].isVoicemail)

        vm.applyPreset(ClipHackPreset(name: "Mine", settings: vm.settings))
        XCTAssertEqual(savedFolder(vm.processingSettings), "elsewhere", "the chosen folder comes back with another preset")
    }

    func testClipsWithNoClipsFolderSaysSoAndProcessesNothing() async throws {
        try fm.removeItem(at: clips)
        let vm = try await process(dropped("drill.wav"), preset: "Clips")
        XCTAssertEqual(vm.alertTitle, "No Clips Folder")
        XCTAssertFalse(vm.files[0].isProcessed)
    }

    func testAClipsCutIsMarkedOnceItIsProcessed() async throws {
        let source = try dropped("clip.wav")
        let vm = ContentViewModel()
        vm.trashOriginalsEnabled = false
        vm.openSession(try XCTUnwrap(ClipSessionStore.newestEpisode(inRoot: root)))
        vm.addFiles([source])
        try await waitUntil("analyzed") { vm.hasProcessableFiles }
        let id = vm.files[0].id
        vm.setCut(":04 to :01", for: id)
        vm.process()
        try await waitUntil("marked") { vm.cuts.range(id) != nil }
        XCTAssertEqual(vm.cuts.range(id)?.start ?? 0, 1, accuracy: 0.01)
        XCTAssertEqual(vm.cuts.range(id)?.end ?? 0, 4, accuracy: 0.01)
        XCTAssertNotNil(vm.files[0].uncutURL)
    }
}

final class CutPlaybackTests: XCTestCase {
    /// After a cut, one moment has two times, and switching sides converts it.
    func testSwitchingSidesAfterACutLandsOnTheSameMoment() {
        func pair(_ side: PlaybackSide) -> PlaybackPair {
            PlaybackPair(
                fileID: UUID(),
                source: PlaybackItem(url: URL(fileURLWithPath: "/tmp/a.m4a"), channel: nil, loudness: nil, duration: 100),
                output: PlaybackItem(url: URL(fileURLWithPath: "/tmp/a.wav"), channel: nil, loudness: nil, duration: 20),
                audible: side, outputStart: 30)
        }
        XCTAssertEqual(pair(.source).time(atSourceTime: pair(.output).sourceTime(5)), 35)
        XCTAssertEqual(pair(.output).time(atSourceTime: pair(.source).sourceTime(35)), 5)
        XCTAssertEqual(pair(.output).time(atSourceTime: 60), 0, "a moment that was cut")
        XCTAssertFalse(PlaybackController.playSameAudio(pair(.source), pair(.output)))
    }

    func testAStretchPlaysOnlyItself() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("stretch-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        // Silent but for the second from 1 s, so anything past the end shows.
        try TestAudio.write16BitWAV(at: url, seconds: 3) { $0 >= 1 && $0 < 2 ? 0 : 0.5 }
        let stream = try PlaybackStream(item: PlaybackItem(url: url, channel: nil, loudness: nil, duration: nil))
        let finished = expectation(description: "finished")
        stream.onFinished = { finished.fulfill() }

        let engine = AVAudioEngine()
        try engine.enableManualRenderingMode(.offline, format: stream.format, maximumFrameCount: 4096)
        engine.attach(stream.node)
        engine.connect(stream.node, to: engine.mainMixerNode, format: stream.format)
        XCTAssertTrue(stream.prepare(at: 1, until: 2))
        try engine.start()
        stream.node.play()
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096))
        var peak: Float = 0
        for _ in 0..<36 {
            _ = try engine.renderOffline(4096, to: buffer)
            let data = try XCTUnwrap(buffer.floatChannelData)
            for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(data[0][i])) }
            Thread.sleep(forTimeInterval: 0.005)
        }
        XCTAssertEqual(peak, 0, "nothing outside the stretch is heard")
        wait(for: [finished], timeout: 5)
        stream.stop()
        engine.stop()
    }
}
