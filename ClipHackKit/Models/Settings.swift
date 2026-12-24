import Foundation

/// How one clip's channels are handled, overriding the settings panel for that
/// clip alone.
///
/// One enum rather than a `Bool` plus a channel, because the two are not
/// independent: a stereo output has no left/right to choose, and holding them
/// separately makes "stereo, right" representable and meaningless.
///
/// `nil` on a `FileItem` is the third state and the default — follow the
/// settings panel — which is why the override is an `Optional<ClipChannelMode>`
/// rather than a fourth case here. A case would have to be kept in sync with
/// the panel; an absent value simply defers to it.
enum ClipChannelMode: String, CaseIterable, Codable, Sendable {
    case stereo
    case monoLeft
    case monoRight

    /// Menu wording. Matches the settings panel's own labels.
    var label: String {
        switch self {
        case .stereo:    return "Stereo"
        case .monoLeft:  return "Mono — Left"
        case .monoRight: return "Mono — Right"
        }
    }

    /// The short form shown on the row, where space is tight.
    var badge: String {
        switch self {
        case .stereo:    return "stereo"
        case .monoLeft:  return "mono L"
        case .monoRight: return "mono R"
        }
    }

    /// What a clip's override — or its absence — means against the batch
    /// settings.
    ///
    /// Pure and separate from the processor so the precedence rule can be
    /// tested without running FFmpeg, which is where this used to be decided
    /// inline and therefore only reachable through a real encode.
    ///
    /// `.stereo` keeps the panel's channel: it is unused while stereo, and
    /// discarding it would silently rewrite the fallback for a clip later set
    /// back to Follow Settings.
    ///
    /// `nonisolated` because AudioProcessor, an actor, calls it per job.
    nonisolated static func resolve(
        _ override: ClipChannelMode?,
        settings: ClipHackSettings
    ) -> (stereo: Bool, channel: ClipHackSettings.MonoChannel) {
        switch override {
        case .stereo:    return (true, settings.channel)
        case .monoLeft:  return (false, .left)
        case .monoRight: return (false, .right)
        case nil:        return (settings.stereoOutput, settings.channel)
        }
    }
}

struct ClipHackSettings: Codable, Equatable, Sendable {
    enum SampleRate: Int, CaseIterable, Codable, Sendable {
        case s44100 = 44100
        case s48000 = 48000
    }

    enum MonoChannel: String, CaseIterable, Codable, Sendable {
        case left
        case right
    }

    enum HPFCutoff: Int, CaseIterable, Codable, Sendable {
        case dcBlock  = 20
        case lowCut   = 40
        case standard = 80
    }

    var sampleRate: SampleRate = .s44100
    var limitDb: Double = -1.0
    var hpfCutoff: HPFCutoff = .standard
    var dynamicLevelingEnabled: Bool = false
    var dynamicLevelingAmount: Double = 0.5
    /// Loud Spots: turns down stretches well above the clip's typical speech
    /// level, and nothing else. See `LoudSpotLeveler`.
    var loudSpotsEnabled: Bool = false
    /// How far above typical, in LU, a stretch may be before Loud Spots turns
    /// it down. Kept within `LoudSpotLeveler.thresholdRange`.
    var loudSpotsThreshold: Double = LoudSpotLeveler.defaultThreshold
    var loudnormEnabled: Bool = false
    var loudnormTarget: Double = -18.0
    var stereoOutput: Bool = false
    var channel: MonoChannel = .left
    var outputDirectoryPath: String? = nil
    /// User-chosen folder for downloaded source audio; nil ⇒ ~/Music/ClipHack.
    var downloadDirectoryPath: String? = nil
    /// The show folder holding one subfolder per episode — the session list is
    /// read from here. nil until a session folder is chosen, at which point it
    /// is inferred from that folder's parent.
    var sessionRootPath: String? = nil

    private static let storageKey = "ClipHackSettings"

    /// Where preferences persist.
    ///
    /// Overridable because the view model writes on every change (`settings`
    /// has a saving `didSet`), so any test that constructs one and touches a
    /// setting would otherwise rewrite the real user's folders. Tests point
    /// this at a scratch suite of their own (`ScratchDefaults`); the app never
    /// reassigns it.
    static var store: UserDefaults = .app

    static func load() -> ClipHackSettings {
        guard let data = store.data(forKey: storageKey),
              let settings = try? JSONDecoder().decode(ClipHackSettings.self, from: data)
        else {
            return ClipHackSettings()
        }
        return settings
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Self.store.set(data, forKey: Self.storageKey)
    }
}

extension ClipHackSettings {
    /// The leveling stage's three choices. The two levelers are stored as
    /// separate settings, so settings and presets saved before Loud Spots keep
    /// their Dynamic Leveling, but only one runs: Dynamic Leveling already
    /// turns loud stretches down.
    enum Leveling: String, CaseIterable, Sendable {
        case off
        case loudSpots
        case dynamic
    }

    /// `nonisolated` because AudioProcessor, an actor, reads it per job.
    nonisolated var leveling: Leveling {
        get {
            if dynamicLevelingEnabled { return .dynamic }
            if loudSpotsEnabled { return .loudSpots }
            return .off
        }
        set {
            dynamicLevelingEnabled = newValue == .dynamic
            loudSpotsEnabled = newValue == .loudSpots
        }
    }
}

extension UserDefaults {
    /// Where ClipHack keeps its preferences: the app's own domain — except in a
    /// test run, where a scratch suite takes its place, so a test that forgets
    /// `ScratchDefaults` still cannot reach a real one. Nothing names
    /// `.standard`; it goes through here, by way of `ClipHackSettings.store`.
    ///
    /// The tests run host-less, in the xctest runner, where `.standard` is the
    /// runner's own domain, shared by every host-less test bundle on the Mac.
    /// Hosted by the app, as they were until July 2026, it would be the
    /// developer's own settings. XCTest is loaded in any test run and never
    /// linked into the app; the session identifier is Xcode's own mark of a
    /// test launch.
    ///
    /// The scratch suite is named by a path in the temporary folder, which
    /// keeps its file out of ~/Library/Preferences, where Magic Backup
    /// Machine's App Preferences source backs up io.github.sevmorris.*.
    nonisolated static let app: UserDefaults =
        NSClassFromString("XCTestCase") != nil
            || ProcessInfo.processInfo.environment["XCTestSessionIdentifier"] != nil
        ? UserDefaults(suiteName: FileManager.default.temporaryDirectory
            .appendingPathComponent("io.github.sevmorris.ClipHack.tests").path)!
        : .standard
}

// Custom decoder lives in an extension so the synthesized memberwise initializer
// remains available. Any missing key falls back to the property default — adding
// a new field to a persisted struct won't invalidate existing UserDefaults blobs.
extension ClipHackSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ClipHackSettings()
        self.init(
            sampleRate:             try c.decodeIfPresent(SampleRate.self,  forKey: .sampleRate)             ?? d.sampleRate,
            limitDb:                try c.decodeIfPresent(Double.self,      forKey: .limitDb)                ?? d.limitDb,
            hpfCutoff:              try c.decodeIfPresent(HPFCutoff.self,   forKey: .hpfCutoff)              ?? d.hpfCutoff,
            dynamicLevelingEnabled: try c.decodeIfPresent(Bool.self,        forKey: .dynamicLevelingEnabled) ?? d.dynamicLevelingEnabled,
            dynamicLevelingAmount:  try c.decodeIfPresent(Double.self,      forKey: .dynamicLevelingAmount)  ?? d.dynamicLevelingAmount,
            loudSpotsEnabled:       try c.decodeIfPresent(Bool.self,        forKey: .loudSpotsEnabled)       ?? d.loudSpotsEnabled,
            loudSpotsThreshold:     try c.decodeIfPresent(Double.self,      forKey: .loudSpotsThreshold)     ?? d.loudSpotsThreshold,
            loudnormEnabled:        try c.decodeIfPresent(Bool.self,        forKey: .loudnormEnabled)        ?? d.loudnormEnabled,
            loudnormTarget:         try c.decodeIfPresent(Double.self,      forKey: .loudnormTarget)         ?? d.loudnormTarget,
            stereoOutput:           try c.decodeIfPresent(Bool.self,        forKey: .stereoOutput)           ?? d.stereoOutput,
            channel:                try c.decodeIfPresent(MonoChannel.self, forKey: .channel)                ?? d.channel,
            outputDirectoryPath:    try c.decodeIfPresent(String.self,      forKey: .outputDirectoryPath)    ?? d.outputDirectoryPath,
            downloadDirectoryPath:  try c.decodeIfPresent(String.self,      forKey: .downloadDirectoryPath)  ?? d.downloadDirectoryPath,
            sessionRootPath:        try c.decodeIfPresent(String.self,      forKey: .sessionRootPath)        ?? d.sessionRootPath
        )
    }
}
