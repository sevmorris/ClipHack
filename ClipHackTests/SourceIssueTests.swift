import XCTest
@testable import ClipHackKit

/// The rules for telling a damaged source from a healthy one. Each log is what
/// the bundled FFmpeg printed for a file damaged that way, or for a harmless
/// file that looks like one.
final class SourceIssueTests: XCTestCase {
    private let decodeErrors = """
    [mp3float @ 0x766db80700] [error] Header missing
    [aist#0:0/mp3 @ 0x766db80380] [dec:mp3float @ 0x766d828140] [error] Error submitting packet to decoder: Invalid data found when processing input
    """
    private let estimated = "[in#0/mp3 @ 0x7c5980] [warning] Estimating duration from bitrate, this may be inaccurate"
    private let truncatedWAV = """
    [in#0/wav @ 0x7a5b020600] [warning] Packet corrupt (stream = 0, dts = NOPTS).
    [in#0/wav @ 0x7a5b020600] [warning] Estimating duration from bitrate, this may be inaccurate
    [in#0/wav @ 0x7a5b020600] [warning] corrupt input packet in stream 0
    """

    private func assess(_ log: String, _ source: TimeInterval?, _ output: TimeInterval?, endsEarly: Bool = false) -> SourceIssue? {
        SourceIssue.assess(readLog: log, sourceDuration: source, outputDuration: output, endsEarly: endsEarly)
    }

    func testACleanReadHasNoIssue() {
        XCTAssertNil(assess("", 60, 60))
        XCTAssertNil(assess("[aist#0:0/pcm_s16le @ 0x1] [warning] Guessed Channel Layout: stereo", 60, 59.98))
        XCTAssertNil(assess("", nil, 60), "a source may give its stream no length")
    }

    func testATruncatedMP3IsCaughtByLengthAlone() {
        XCTAssertEqual(assess("[in#0 @ 0x1] [warning] filesize and duration do not match (growing file?)", 60, 30),
                       .audioMissing(seconds: 30))
    }

    func testASmallLossCountsOnlyWithReadErrors() {
        XCTAssertNil(assess("", 60, 59.7))
        XCTAssertEqual(assess(decodeErrors, 60, 59.75), .audioMissing(seconds: 0.25))
    }

    func testJunkAfterTheLastFrameIsNotMissingAudio() {
        XCTAssertEqual(assess(decodeErrors, 60, 60), .readErrors)
    }

    func testAnOggPageThatFailsItsChecksumIsAReadError() {
        XCTAssertEqual(assess("[in#0/ogg @ 0x1] [error] CRC mismatch!", 20, 18), .audioMissing(seconds: 2))
    }

    func testAnEstimatedLengthIsNotHeldAgainstTheFile() {
        XCTAssertNil(assess(estimated, 60.4, 60.0))
        XCTAssertNil(assess(estimated, 180, 98.7), "a wrong estimate with a clean read is not a loss")
        XCTAssertEqual(assess(estimated + "\n" + decodeErrors, 120.1, 120.0), .readErrors, "two MP3s joined end to end")
        guard case .audioMissing = assess(estimated + "\n" + decodeErrors, 60.4, 48) else {
            return XCTFail("a fifth of the file gone, with errors, is a loss")
        }
    }

    func testATruncatedWAVIsCaughtThoughItsLengthAgrees() {
        XCTAssertEqual(assess(truncatedWAV, 30, 30), .audioMissing(seconds: nil))
    }

    /// What a recorder that lost power leaves: a blank size, and all the audio.
    func testAWAVWithABlankSizeIsNotTruncated() {
        XCTAssertNil(assess("[in#0 @ 0x1] [warning] Ignoring maximum wav data size, file may be invalid\n" + truncatedWAV, 60, 60))
    }

    /// FFmpeg reads a cut Opus file with no complaint, at the length it has.
    func testAFileThatEndsEarlyIsCaughtWithNothingInTheLog() {
        XCTAssertEqual(assess("", 10, 10, endsEarly: true), .audioMissing(seconds: nil))
        XCTAssertEqual(assess("", 20, 10, endsEarly: true), .audioMissing(seconds: 10), "the amount, when it is known")
    }

    func testTheExplanationSaysHowMuchIsMissing() {
        XCTAssertTrue(SourceIssue.audioMissing(seconds: 2.5).explanation.contains("about 2.5 s"))
        XCTAssertTrue(SourceIssue.audioMissing(seconds: 30.2).explanation.contains("about 30 s"))
        XCTAssertTrue(SourceIssue.audioMissing(seconds: 59.7).explanation.contains("about 1 min 0 s"))
    }

    func testAFailureMessageHasOnlyTheErrors() {
        let log = "[in#0 @ 0x1] [warning] Estimating duration\n[in#0 @ 0x1] [error] Error opening input: End of file"
        XCTAssertEqual(FFmpegRunner.errorLines(fromTaggedLog: log), "[in#0 @ 0x1] Error opening input: End of file")
        XCTAssertEqual(FFmpegRunner.errorLines(fromTaggedLog: "no tags here"), "no tags here")
    }
}

/// What each container says of its own end. `AudioLossTests` cuts real files;
/// these are the healthy ones that could be taken for a cut one.
final class SourceEndTests: XCTestCase {
    private var workDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cliphack-end-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let workDir { try? FileManager.default.removeItem(at: workDir) }
        try super.tearDownWithError()
    }

    private func isCut(_ bytes: [UInt8]) throws -> Bool {
        let url = workDir.appendingPathComponent(UUID().uuidString)
        try Data(bytes).write(to: url)
        return SourceEnd.isCutShort(url)
    }

    private func big(_ value: UInt64, _ count: Int) -> [UInt8] {
        (0..<count).reversed().map { (byte: Int) -> UInt8 in
            UInt8(truncatingIfNeeded: value >> UInt64(8 * byte))
        }
    }

    private func text(_ string: String) -> [UInt8] { Array(string.utf8) }

    private func zeros(_ count: Int) -> [UInt8] { [UInt8](repeating: 0, count: count) }

    /// Joins the parts of a file. Chains of `+` over array literals take
    /// Xcode 26.3's type checker too long, and it gives up.
    private func join(_ parts: [UInt8]...) -> [UInt8] { parts.flatMap { $0 } }

    private func page(body: Int) -> [UInt8] {
        join(text("OggS"), zeros(22), [1, UInt8(body)], [UInt8](repeating: 7, count: body))
    }

    func testAnOggFileEndsWithItsLastPage() throws {
        let whole = join(page(body: 200), page(body: 100))
        XCTAssertFalse(try isCut(whole))
        XCTAssertTrue(try isCut(Array(whole.dropLast())), "in the page's audio")
        XCTAssertTrue(try isCut(Array(whole.dropLast(110))), "in the page's header")
        XCTAssertFalse(try isCut(join(whole, text("TAG"), zeros(125))), "a tag after the last page")
    }

    /// The last page is found in a file longer than the stretch read for it.
    func testOnlyTheLastOggPageCounts() throws {
        let long = (0..<400).flatMap { _ in page(body: 250) }
        XCTAssertFalse(try isCut(long))
        XCTAssertTrue(try isCut(Array(long.dropLast(5))))
    }

    private func caf(size: UInt64, audio: Int) -> [UInt8] {
        join(text("caff"), [0, 1, 0, 0], text("desc"), big(32, 8), zeros(32), text("data"), big(size, 8), zeros(audio))
    }

    func testACAFIsCutWhenItsDataChunkIsLongerThanTheFile() throws {
        XCTAssertFalse(try isCut(caf(size: 1000, audio: 1000)))
        XCTAssertTrue(try isCut(caf(size: 1000, audio: 600)))
        XCTAssertFalse(try isCut(caf(size: .max, audio: 600)), "a recording that was never closed leaves the size blank")
    }

    private func box(_ type: String, _ count: Int) -> [UInt8] {
        join(big(UInt64(count + 8), 4), text(type), zeros(count))
    }

    func testAnMP4IsCutWhenItsLastBoxIsLongerThanTheFile() throws {
        let whole = join(box("ftyp", 20), box("moov", 100), box("moof", 50), box("mdat", 500))
        XCTAssertFalse(try isCut(whole))
        XCTAssertTrue(try isCut(Array(whole.dropLast(100))), "in the audio")
        XCTAssertTrue(try isCut(Array(whole.dropLast(530))), "in the fragment's index")
        XCTAssertFalse(try isCut(join(whole, text("some junk after the end"))), "junk reads as a box, but not as audio")
        XCTAssertFalse(try isCut(join(box("ftyp", 20), big(0, 4), text("mdat"), [1, 2, 3])), "a size of 0 means to the end")
        let long = join(big(1, 4), text("mdat"), big(516, 8), zeros(500))
        XCTAssertFalse(try isCut(join(box("ftyp", 20), long)), "a 64-bit size")
        XCTAssertTrue(try isCut(join(box("ftyp", 20), Array(long.dropLast(9)))))
    }

    private func asf(claims size: UInt64, broadcast: Bool, total: Int) -> [UInt8] {
        let headerID: [UInt8] = [0x30, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11, 0xA6, 0xD9, 0x00, 0xAA, 0x00, 0x62, 0xCE, 0x6C]
        let propertiesID: [UInt8] = [0xA1, 0xDC, 0xAB, 0x8C, 0x47, 0xA9, 0xCF, 0x11, 0x8E, 0xE4, 0x00, 0xC0, 0x0C, 0x20, 0x53, 0x65]
        let flags: [UInt8] = [broadcast ? 1 : 2, 0, 0, 0]
        let littleEndianSize: [UInt8] = big(size, 8).reversed()
        let start = join(headerID, zeros(14), propertiesID, zeros(24), littleEndianSize, zeros(40), flags, zeros(12))
        return join(start, zeros(total - start.count))
    }

    func testAWMAIsCutWhenItsHeaderGivesALargerFile() throws {
        XCTAssertFalse(try isCut(asf(claims: 4000, broadcast: false, total: 4000)))
        XCTAssertTrue(try isCut(asf(claims: 4000, broadcast: false, total: 2000)))
        XCTAssertFalse(try isCut(asf(claims: 4000, broadcast: true, total: 2000)), "a live recording's size means nothing")
    }

    func testOtherFilesAreNotJudged() throws {
        XCTAssertFalse(try isCut([]))
        XCTAssertFalse(try isCut(Array("ID3 and then some frames of an MP3".utf8)))
        XCTAssertFalse(SourceEnd.isCutShort(workDir.appendingPathComponent("missing")))
    }
}
