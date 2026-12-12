import XCTest
@testable import ClipHackKit

/// Covers the row bookkeeping around trashing. The trash operation is injected,
/// so nothing reaches the tester's real Trash.
@MainActor
final class ContentViewModelTrashTests: XCTestCase {

    private let input = URL(fileURLWithPath: "/tmp/clips/take.wav")
    private let output = URL(fileURLWithPath: "/tmp/clips/take-44kclipped-1dB.wav")

    override func setUpWithError() throws {
        try super.setUpWithError()
        try ScratchDefaults.install()
    }

    override func tearDown() {
        ScratchDefaults.uninstall()
        super.tearDown()
    }

    private func makeViewModel(files: [FileItem]) -> ContentViewModel {
        let vm = ContentViewModel()
        vm.files = files
        return vm
    }

    func testMarksRowWhenOriginalIsTrashed() {
        let item = FileItem(url: input)
        let vm = makeViewModel(files: [item])

        let refusals = vm.trashOriginals(
            for: [JobResult(id: item.id, input: input, output: output)],
            trash: { _, _ in .success(nil) }
        )

        XCTAssertTrue(refusals.isEmpty)
        XCTAssertTrue(vm.files[0].originalTrashed)
    }

    /// The source stays playable from the Trash, for SOURCE beside OUTPUT.
    func testRecordsWhereTheTrashPutTheSource() {
        let item = FileItem(url: input)
        let vm = makeViewModel(files: [item])
        let inTrash = URL(fileURLWithPath: "/Users/someone/.Trash/take.wav")

        _ = vm.trashOriginals(
            for: [JobResult(id: item.id, input: input, output: output)],
            trash: { _, _ in .success(inTrash) }
        )

        XCTAssertEqual(vm.files[0].trashedURL, inTrash)
        XCTAssertEqual(vm.files[0].sourceAudioURL, inTrash)
        XCTAssertEqual(vm.files[0].url, input, "The row keeps the name it was added under.")
    }

    /// An original that vanished on its own is still gone — the row should say so,
    /// and the user should not be told about it.
    func testTreatsMissingOriginalAsTrashedAndStaysSilent() {
        let item = FileItem(url: input)
        let vm = makeViewModel(files: [item])

        let refusals = vm.trashOriginals(
            for: [JobResult(id: item.id, input: input, output: output)],
            trash: { _, _ in .failure(.originalMissing) }
        )

        XCTAssertTrue(refusals.isEmpty)
        XCTAssertTrue(vm.files[0].originalTrashed)
    }

    func testLeavesRowUnmarkedAndReportsWhenTrashFails() {
        let item = FileItem(url: input)
        let vm = makeViewModel(files: [item])

        let refusals = vm.trashOriginals(
            for: [JobResult(id: item.id, input: input, output: output)],
            trash: { _, _ in .failure(.trashFailed("The volume doesn't support a Trash.")) }
        )

        XCTAssertEqual(refusals.count, 1)
        XCTAssertTrue(refusals[0].contains("take.wav"))
        XCTAssertTrue(refusals[0].contains("The volume doesn't support a Trash."))
        XCTAssertFalse(vm.files[0].originalTrashed, "The file is still on disk — the row must not claim otherwise.")
    }

    func testReportsWhenOutputCouldNotBeConfirmed() {
        let item = FileItem(url: input)
        let vm = makeViewModel(files: [item])

        let refusals = vm.trashOriginals(
            for: [JobResult(id: item.id, input: input, output: output)],
            trash: { _, _ in .failure(.outputNotUsable) }
        )

        XCTAssertEqual(refusals.count, 1)
        XCTAssertTrue(refusals[0].contains("take.wav"))
        XCTAssertFalse(vm.files[0].originalTrashed)
    }

    /// One bad file must not stop the rest of the batch being tidied up.
    func testTrashesEveryRowIndependently() {
        let good = FileItem(url: URL(fileURLWithPath: "/tmp/clips/good.wav"))
        let bad = FileItem(url: URL(fileURLWithPath: "/tmp/clips/bad.wav"))
        let vm = makeViewModel(files: [good, bad])

        let refusals = vm.trashOriginals(
            for: [
                JobResult(id: good.id, input: good.url, output: output),
                JobResult(id: bad.id, input: bad.url, output: output)
            ],
            trash: { original, _ in
                original.lastPathComponent == "bad.wav" ? .failure(.trashFailed("nope")) : .success(nil)
            }
        )

        XCTAssertEqual(refusals.count, 1)
        XCTAssertTrue(vm.files[0].originalTrashed)
        XCTAssertFalse(vm.files[1].originalTrashed)
    }

    /// The output of a damaged source can be missing audio, so the original is
    /// the only copy of it.
    func testKeepsAnOriginalThatMayBeDamaged() {
        let damaged = FileItem(url: URL(fileURLWithPath: "/tmp/clips/cut.mp3"))
        let suspect = FileItem(url: URL(fileURLWithPath: "/tmp/clips/errors.mp3"))
        let good = FileItem(url: URL(fileURLWithPath: "/tmp/clips/good.wav"))
        let vm = makeViewModel(files: [damaged, suspect, good])
        let successes = [
            JobResult(id: damaged.id, input: damaged.url, output: output, sourceIssue: .audioMissing(seconds: 30)),
            JobResult(id: suspect.id, input: suspect.url, output: output, sourceIssue: .readErrors),
            JobResult(id: good.id, input: good.url, output: output),
        ]

        var trashed: [URL] = []
        _ = vm.trashOriginals(for: successes, trash: { original, _ in
            trashed.append(original)
            return .success(nil)
        })

        XCTAssertEqual(trashed, [good.url])
        XCTAssertEqual(vm.files.map(\.originalTrashed), [false, false, true])

        let notice = ContentViewModel.damagedSourcesNotice(for: successes) ?? ""
        XCTAssertTrue(notice.contains("cut.mp3 — about 30 s"), notice)
        XCTAssertTrue(notice.contains("errors.mp3 — FFmpeg reported errors"), notice)
        XCTAssertFalse(notice.contains("good.wav"), notice)
        XCTAssertNil(ContentViewModel.damagedSourcesNotice(for: [successes[2]]))
    }

    func testIgnoresResultsWithNoMatchingRow() {
        let vm = makeViewModel(files: [])

        let refusals = vm.trashOriginals(
            for: [JobResult(id: UUID(), input: input, output: output)],
            trash: { _, _ in XCTFail("Should not trash a file with no row"); return .success(nil) }
        )

        XCTAssertTrue(refusals.isEmpty)
    }

    // MARK: - Preference

    /// The preference ships on. `UserDefaults.bool(forKey:)` returns false when a
    /// key is absent, so reading it that way would silently invert this default.
    ///
    /// These two used to save, clear and restore the key in
    /// `UserDefaults.standard`. The scratch suite starts empty, so there is
    /// nothing to clear and nothing to put back.
    func testTrashOriginalsDefaultsToOnWhenNeverSet() {
        XCTAssertNil(ClipHackSettings.store.object(forKey: "trashOriginalsAfterProcessing"))
        XCTAssertTrue(ContentViewModel().trashOriginalsEnabled)
    }

    func testTrashOriginalsPreferenceSurvivesAReload() {
        let vm = ContentViewModel()
        vm.trashOriginalsEnabled = false
        XCTAssertFalse(ContentViewModel().trashOriginalsEnabled)
    }

    // MARK: - Rename interaction

    func testTrashedOriginalIsNotRenamable() {
        var item = FileItem(url: input)
        item.originalTrashed = true
        let vm = makeViewModel(files: [item])

        XCTAssertFalse(vm.isRenamable(vm.files[0]), "There is nothing left at the row's path to rename.")
    }

    func testUntrashedRowStaysRenamable() {
        let vm = makeViewModel(files: [FileItem(url: input)])
        XCTAssertTrue(vm.isRenamable(vm.files[0]))
    }
}
