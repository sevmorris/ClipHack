import XCTest
@testable import ClipHackKit

final class CutTimesTests: XCTestCase {
    private func check(
        _ text: String, _ start: Double, _ end: Double, _ direction: CutTimes.Direction,
        assumed: Bool = false, assuming: CutTimes.Direction = .down, line: UInt = #line
    ) throws {
        let reading = try XCTUnwrap(CutTimes.read(text, duration: 96, assuming: assuming), text, line: line)
        XCTAssertEqual(reading.range.start, start, accuracy: 1e-9, text, line: line)
        XCTAssertEqual(reading.range.end, end, accuracy: 1e-9, text, line: line)
        XCTAssertEqual(reading.direction, direction, text, line: line)
        XCTAssertEqual(reading.isAssumed, assumed, text, line: line)
    }

    func testTheOrderOfTwoTimesSaysWhichWayTheyCount() throws {
        try check("1:13 to :55", 23, 41, .down)
        try check(":55 to 1:13", 55, 73, .up)
        try check("1:13 to :55", 23, 41, .down, assuming: .up)
    }

    func testOneTimeIsReadAsAsked() throws {
        try check(":30 to end", 66, 96, .down, assumed: true)
        try check(":30 to end", 30, 96, .up, assumed: true, assuming: .up)
        try check("Open to .32", 0, 64, .down, assumed: true)
        try check("to 1.11", 0, 25, .down, assumed: true)
    }

    func testTheFormsHostsAndFileNamesUse() throws {
        try check("part 1, 1.17 to .27", 19, 69, .down)
        try check("1:13-:55", 23, 41, .down)
        try check("1:13 – :55.5", 23, 40.5, .down)
        try check("55 to 73", 55, 73, .up)
        try check(".60 to end", 36, 96, .down, assumed: true)
        XCTAssertEqual(CutTimes.seconds("1:02:03"), 3723)
    }

    /// A 95.6 s clip shows as 1:36 in a player.
    func testATimeJustPastTheClipIsItsEdge() throws {
        let reading = try XCTUnwrap(CutTimes.read("1:36 to 1:00", duration: 95.6))
        XCTAssertEqual(reading.range.start, 0)
        XCTAssertEqual(reading.range.end, 35.6, accuracy: 1e-9)
    }

    func testWhatIsNotACutOfTheClip() {
        for text in ["", "to", "open to end", "the good bit", ":30", "3:00 to 2:00", ":30 to :30", "1:10 to :50 to :20"] {
            XCTAssertNil(CutTimes.read(text, duration: 96), text)
        }
    }

    func testLabelsReadBackAsTheSameCut() throws {
        for (range, label) in [
            (CutRange(start: 23, end: 41), "1:13 to :55"),
            (CutRange(start: 0, end: 64), "open to :32"),
            (CutRange(start: 66, end: 96), ":30 to end"),
        ] {
            XCTAssertEqual(CutTimes.label(range, duration: 96), label)
            XCTAssertEqual(CutTimes.read(label, duration: 96)?.range, range)
        }
    }

    func testTheTwoClocksAlwaysAddUp() {
        XCTAssertEqual(TwoWayTime.strings(at: 23.44, duration: 96).up, "0:23.4")
        XCTAssertEqual(TwoWayTime.strings(at: 23.44, duration: 96).down, "−1:12.6")
        XCTAssertEqual(TwoWayTime.strings(at: 0, duration: 95.96).down, "−1:36.0")
        XCTAssertEqual(TwoWayTime.strings(at: 96, duration: 96).down, "−0:00.0")
    }
}

@MainActor
final class CutEditorTests: XCTestCase {
    private let id = UUID()

    func testEdgesNeverCross() {
        let cuts = CutEditor()
        cuts.setStart(10, for: id, duration: 60)
        cuts.setEnd(20, for: id, duration: 60)
        XCTAssertEqual(cuts.range(id), CutRange(start: 10, end: 20))

        cuts.setStart(30, for: id, duration: 60)
        XCTAssertEqual(cuts.range(id), CutRange(start: 30, end: 60), "a start past the end keeps the rest of the clip")
        cuts.setEnd(5, for: id, duration: 60)
        XCTAssertEqual(cuts.range(id), CutRange(start: 0, end: 5))

        cuts.drag(start: true, to: 50, for: id, duration: 60)
        XCTAssertEqual(cuts.range(id)?.start ?? 0, 4.95, accuracy: 1e-9, "a dragged edge stops at the other")
    }

    func testTheWholeClipIsNoCut() {
        let cuts = CutEditor()
        cuts.setStart(10, for: id, duration: 60)
        cuts.drag(start: true, to: -3, for: id, duration: 60)
        XCTAssertNil(cuts.range(id))
    }

    func testTheTypedTimesLastUntilAnEdgeMoves() {
        let cuts = CutEditor()
        XCTAssertTrue(cuts.set(times: ":30 to end", for: id, duration: 60))
        XCTAssertEqual(cuts.typed(id)?.reading.isAssumed, true)
        cuts.drag(start: true, to: 31, for: id, duration: 60)
        XCTAssertNil(cuts.typed(id))
        XCTAssertFalse(cuts.set(times: "nonsense", for: id, duration: 60))
        XCTAssertEqual(cuts.range(id)?.start, 31, "a cut that can't be read leaves the marks alone")
    }
}
