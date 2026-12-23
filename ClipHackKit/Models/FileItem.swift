import Foundation

struct FileInfo: Equatable, Sendable {
    let format: String
    let sampleRate: Double
    let channelCount: Int
    let bitDepth: Int?
    let duration: Double
    let bitRate: Double?
}

struct AudioStats: Equatable, Sendable {
    let rms: Double
    let peak: Double
    let crest: Double
    let lufs: Double
    let noiseFloor: Double?
    /// Integrated loudness (LUFS) of each channel on its own, for a file with
    /// two or more channels; nil for a mono file. Playback uses it to match
    /// the loudness of one channel of a source against the mono output made
    /// from it.
    let channelLUFS: [Double]?
    /// Short-term loudness across the file, which colours its waveform. nil
    /// for a file shorter than 3 s, or with nothing loud enough to measure.
    let loudness: LoudnessMap?

    init(
        rms: Double,
        peak: Double,
        crest: Double,
        lufs: Double,
        noiseFloor: Double? = nil,
        channelLUFS: [Double]? = nil,
        loudness: LoudnessMap? = nil
    ) {
        self.rms = rms
        self.peak = peak
        self.crest = crest
        self.lufs = lufs
        self.noiseFloor = noiseFloor
        self.channelLUFS = channelLUFS
        self.loudness = loudness
    }

    var hasHighNoiseFloor: Bool {
        guard let nf = noiseFloor else { return false }
        return nf > -50.0
    }
}

enum FileStatus: Equatable, Sendable {
    case pending
    case analyzing
    case processing
    case ready(AudioStats)
    case processed(outputURL: URL)
    case error(String)
}

/// The cut made on a processed clip.
struct OutputCut: Equatable, Sendable {
    /// The part kept, on the uncut clip's timeline, which the source shares.
    let range: CutRange
    let uncutDuration: TimeInterval
    /// The loudness of the uncut clip. Playback matches the source against
    /// this one, since both measure the whole clip.
    let uncutLUFS: Double?
}

struct FileItem: Identifiable, Equatable {
    let id: UUID
    /// Mutable to support rename-on-disk; row identity is `id`.
    var url: URL
    var status: FileStatus
    var fileInfo: FileInfo?
    var waveform: WaveformData?
    var outputWaveform: WaveformData?
    var analysisStats: AudioStats?
    var outputStats: AudioStats?
    var outputFileInfo: FileInfo?
    /// The part of the clip to keep, "1:13 to :55", as the session's notes file
    /// records it. nil when none was entered.
    var cut: String?
    /// Set once the source file has been moved to the Trash after processing.
    /// `url` still names where it used to be, so the row keeps its identity.
    var originalTrashed: Bool = false
    /// Where the Trash put the source, when the volume said. Playback and the
    /// waveform's closest zoom read the source from here, so it can still be
    /// compared with its output. nil when it was not trashed, or the volume
    /// gave no location.
    var trashedURL: URL?
    /// The channel of the source the output was made from, when it was made
    /// from one channel alone (Mono from a stereo source). nil when it was
    /// made from every channel. Playback plays the source the same way, so a
    /// comparison is of like with like.
    var outputSourceChannel: Int?
    /// The detail pane shows (and plays) the source rather than the output,
    /// once there is an output to choose.
    var showingSource = false
    /// The clip was processed with the Voicemail preset.
    var isVoicemail = false
    /// The uncut copy of the output in its `orig` folder, once there is one.
    var uncutURL: URL?
    /// Set while the output is a cut of the processed clip.
    var outputCut: OutputCut?
    /// Counts the times the output's audio was replaced under the same name,
    /// so whatever read the file before knows to read it again.
    var outputRevision = 0
    /// The row goes by its output's name: it was renamed after processing, or
    /// is a clip cut from another row's.
    var isNamedByOutput = false
    /// Per-clip channel handling. nil — the default — follows the settings
    /// panel, so a queue with no overrides behaves exactly as it always has.
    ///
    /// Held here rather than in `ClipHackSettings` because it is a property of
    /// the clip, not of the batch: whether a clip's content sits on one channel
    /// is a fact about that recording.
    var channelMode: ClipChannelMode?

    init(url: URL) {
        self.id = UUID()
        self.url = url
        self.status = .pending
        self.fileInfo = nil
        self.waveform = nil
        self.analysisStats = nil
    }

    var stats: AudioStats? {
        if case .ready(let stats) = status { return stats }
        return analysisStats
    }

    var hasHighNoiseFloor: Bool {
        stats?.hasHighNoiseFloor ?? false
    }

    var isProcessed: Bool {
        if case .processed = status { return true }
        return false
    }

    /// Analysis failed, so no waveform is coming for the source.
    var hasFailed: Bool {
        if case .error = status { return waveform == nil }
        return false
    }

    var displayName: String {
        (isNamedByOutput ? outputURL ?? url : url).lastPathComponent
    }

    var outputURL: URL? {
        if case .processed(let url) = status { return url }
        return nil
    }

    /// Where the source's audio can be read now: in the Trash once it has
    /// been moved there, else where it was added from.
    var sourceAudioURL: URL { trashedURL ?? url }

    /// Whether the detail pane shows the output: processed, and not switched
    /// to the source. Everything shown falls back to the source otherwise.
    var isShowingOutput: Bool { outputURL != nil && !showingSource }

    /// The waveform the detail pane shows. The output's until its waveform
    /// lands, the source's meanwhile.
    var displayedWaveform: WaveformData? {
        isShowingOutput ? (outputWaveform ?? waveform) : waveform
    }

    var displayedStats: AudioStats? {
        isShowingOutput ? (outputStats ?? stats) : stats
    }

    /// The short-term loudness that colours the waveform shown: the source's
    /// while the source's waveform is drawn, and the output's once its own
    /// is. nil until that file has been measured, rather than the other
    /// file's, whose figures the hover readout would give as this one's.
    var displayedLoudness: LoudnessMap? {
        isShowingOutput && outputWaveform != nil ? outputStats?.loudness : stats?.loudness
    }

    var displayedFileInfo: FileInfo? {
        isShowingOutput ? (outputFileInfo ?? fileInfo) : fileInfo
    }

    /// The file the waveform reads samples from at its closest zoom, which is
    /// the one whose waveform it draws.
    var displayedAudioURL: URL {
        if isShowingOutput, outputWaveform != nil, let outputURL { return outputURL }
        return sourceAudioURL
    }

    static func == (lhs: FileItem, rhs: FileItem) -> Bool {
        lhs.id == rhs.id && lhs.url == rhs.url && lhs.status == rhs.status
            && lhs.analysisStats == rhs.analysisStats
            && lhs.waveform == rhs.waveform && lhs.outputWaveform == rhs.outputWaveform
            && lhs.fileInfo == rhs.fileInfo && lhs.outputStats == rhs.outputStats
            && lhs.outputFileInfo == rhs.outputFileInfo
            && lhs.originalTrashed == rhs.originalTrashed
            && lhs.trashedURL == rhs.trashedURL
            && lhs.outputSourceChannel == rhs.outputSourceChannel
            && lhs.showingSource == rhs.showingSource
            && lhs.channelMode == rhs.channelMode
            && lhs.cut == rhs.cut && lhs.uncutURL == rhs.uncutURL
            && lhs.isVoicemail == rhs.isVoicemail
            && lhs.outputCut == rhs.outputCut
            && lhs.outputRevision == rhs.outputRevision
            && lhs.isNamedByOutput == rhs.isNamedByOutput
    }
}
