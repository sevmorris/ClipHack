import Foundation
import Observation

struct ClipHackPreset: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var settings: ClipHackSettings

    init(id: UUID = UUID(), name: String, settings: ClipHackSettings) {
        self.id = id
        self.name = name
        self.settings = settings
    }

    /// The ids the retired presets had: Broadcast Conform, Clean & Limit,
    /// Normalize & Limit (retired in 1.33.1) and Zoom 48 kHz. Never reuse one.
    ///
    /// Nothing stores a built-in preset's id — the selection lives in memory
    /// and a saved preset keeps its own id and a full copy of its settings —
    /// so there is nothing to migrate.
    static let retiredIDs = [
        UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
        UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
        UUID(uuidString: "00000000-0000-0000-0000-000000000003")!,
        UUID(uuidString: "00000000-0000-0000-0000-000000000004")!,
    ]

    /// The two presets that also say where output goes, so they are known by id.
    static let voicemailID = UUID(uuidString: "00000000-0000-0000-0000-000000000005")!
    static let clipsID = UUID(uuidString: "00000000-0000-0000-0000-000000000006")!

    /// The episode's subfolder this preset saves in, whatever Output Dir says;
    /// nil for every preset that leaves the folder alone.
    var outputSubfolder: String? {
        switch id {
        case Self.clipsID: ClipSessionStore.clipsSubfolder
        case Self.voicemailID: ClipSessionStore.voicemailSubfolder
        default: nil
        }
    }

    static let builtIn: [ClipHackPreset] = [
        // The show's own clips: mono at the level its session is mixed at.
        // While it is selected, output goes to the episode's clips folder.
        ClipHackPreset(
            id: clipsID,
            name: "Clips",
            settings: ClipHackSettings(
                sampleRate: .s44100,
                limitDb: -1.0,
                hpfCutoff: .standard,
                loudnormEnabled: true,
                loudnormTarget: -24.0,
                stereoOutput: false,
                channel: .left,
                outputDirectoryPath: nil
            )
        ),
        // Listener voicemails, dropped in: processed as Clips are.
        // While it is selected, output goes to the episode's vm folder.
        ClipHackPreset(
            id: voicemailID,
            name: "Voicemail",
            settings: ClipHackSettings(
                sampleRate: .s44100,
                limitDb: -1.0,
                hpfCutoff: .standard,
                loudnormEnabled: true,
                loudnormTarget: -24.0,
                stereoOutput: false,
                channel: .left,
                outputDirectoryPath: nil
            )
        )
    ]
}

@Observable
final class ClipHackPresetStore {
    var presets: [ClipHackPreset] = []
    var selectedPresetID: UUID?

    private let userDefaultsKey = "ClipHackUserPresets"

    // Under SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor this deinit would be
    // MainActor-isolated, and macOS 15's isolated-deinit runtime malloc-aborts
    // in task-local scope teardown when the last release happens outside a
    // task — e.g. ContentViewModel deallocating (see its deinit comment).
    // Stored properties need no isolated teardown, so opt out.
    nonisolated deinit {}

    init() {
        loadPresets()
    }

    var allPresets: [ClipHackPreset] {
        ClipHackPreset.builtIn + presets
    }

    var selectedPreset: ClipHackPreset? {
        guard let id = selectedPresetID else { return nil }
        return allPresets.first { $0.id == id }
    }

    func savePreset(name: String, settings: ClipHackSettings) {
        let preset = ClipHackPreset(name: name, settings: settings)
        presets.append(preset)
        saveToUserDefaults()
    }

    func deletePreset(_ preset: ClipHackPreset) {
        presets.removeAll { $0.id == preset.id }
        if selectedPresetID == preset.id {
            selectedPresetID = nil
        }
        saveToUserDefaults()
    }

    func isBuiltIn(_ preset: ClipHackPreset) -> Bool {
        ClipHackPreset.builtIn.contains { $0.id == preset.id }
    }

    private func loadPresets() {
        guard let data = ClipHackSettings.store.data(forKey: userDefaultsKey) else { return }
        presets = (try? JSONDecoder().decode([ClipHackPreset].self, from: data)) ?? []
    }

    private func saveToUserDefaults() {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        ClipHackSettings.store.set(data, forKey: userDefaultsKey)
    }
}
