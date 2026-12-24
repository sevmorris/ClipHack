import XCTest
@testable import ClipHackKit

/// The built-in presets, and what retiring others must not break.
@MainActor
final class ClipHackPresetTests: XCTestCase {

    override func setUpWithError() throws {
        try super.setUpWithError()
        try ScratchDefaults.install()
    }

    override func tearDown() {
        ScratchDefaults.uninstall()
        super.tearDown()
    }

    func testBuiltInPresetsInMenuOrder() {
        XCTAssertEqual(ClipHackPreset.builtIn.map(\.name),
                       ["Clips", "Voicemail"])
        XCTAssertEqual(ClipHackPreset.builtIn.map(\.id.uuidString), [
            "00000000-0000-0000-0000-000000000006",
            "00000000-0000-0000-0000-000000000005",
        ])
    }

    /// Clips and Voicemail process alike and differ only in the episode folder
    /// each saves in. No other preset, built in or saved, names one.
    func testClipsAndVoicemailProcessAlikeAndNameTheirFolders() throws {
        let clips = try XCTUnwrap(ClipHackPreset.builtIn.first { $0.name == "Clips" })
        let voicemail = try XCTUnwrap(ClipHackPreset.builtIn.first { $0.name == "Voicemail" })
        XCTAssertEqual(clips.settings, ClipHackSettings(
            sampleRate: .s44100, limitDb: -1.0, hpfCutoff: .standard,
            loudnormEnabled: true, loudnormTarget: -24.0,
            stereoOutput: false, channel: .left, outputDirectoryPath: nil
        ))
        XCTAssertEqual(clips.settings, voicemail.settings)
        XCTAssertEqual(ClipHackPreset.builtIn.map(\.outputSubfolder), ["clips", "vm"])
        XCTAssertNil(ClipHackPreset(name: "Clips", settings: clips.settings).outputSubfolder)
    }

    /// Their ids stay retired, so nothing could ever resolve to a different
    /// preset under an old one's id.
    func testRetiredIDsAreNotBuiltInAndResolveToNothing() {
        XCTAssertEqual(ClipHackPreset.retiredIDs.count, 4)
        let store = ClipHackPresetStore()
        for retired in ClipHackPreset.retiredIDs {
            XCTAssertFalse(ClipHackPreset.builtIn.contains { $0.id == retired })
            store.selectedPresetID = retired
            XCTAssertNil(store.selectedPreset, "the picker shows Custom rather than a preset that is gone")
        }
    }

    /// Saved presets are the only presets persisted, each with its own id and
    /// a full copy of its settings, so they load unchanged — including one
    /// saved from the retired preset's settings.
    func testSavedPresetsLoadUnchanged() throws {
        // What Broadcast Conform held.
        let settings = ClipHackSettings(
            sampleRate: .s44100, limitDb: -1.0, hpfCutoff: .standard,
            loudnormEnabled: true, loudnormTarget: -18.0,
            stereoOutput: false, channel: .left, outputDirectoryPath: nil
        )
        let saved = ClipHackPreset(name: "My Conform", settings: settings)
        ClipHackSettings.store.set(try JSONEncoder().encode([saved]), forKey: "ClipHackUserPresets")

        let store = ClipHackPresetStore()
        XCTAssertEqual(store.presets, [saved])
        XCTAssertEqual(store.allPresets.count, ClipHackPreset.builtIn.count + 1)
    }
}
