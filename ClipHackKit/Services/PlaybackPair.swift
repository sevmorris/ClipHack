import Foundation

/// Which file of a row playback is heard from: the source, or the output it is
/// compared with.
nonisolated enum PlaybackSide: Sendable, Equatable {
    case source
    case output
}

/// One file as playback plays it.
nonisolated struct PlaybackItem: Sendable, Equatable {
    let url: URL
    /// The channel heard on its own, in both speakers; nil to hear every
    /// channel. Set on a source whose output was made from one channel.
    let channel: Int?
    /// Integrated loudness as heard, on ClipHack's scale (see
    /// `LoudnessMatch.heard`). nil when it is not known yet, or cannot be
    /// compared (silence, more than two channels).
    let loudness: Double?
    /// Length in seconds, from the file's header. nil until it has been read.
    let duration: TimeInterval?
    /// Changes when the file's audio was replaced under the same name.
    var revision = 0

    /// Whether `other` plays the same audio, whatever is known about it.
    /// Playback reopens a file only when this changes.
    func playsSameAudio(as other: PlaybackItem?) -> Bool {
        guard let other else { return false }
        return url == other.url && channel == other.channel && revision == other.revision
    }
}

/// What playback plays for the row the detail pane shows: its source, its
/// output once there is one, and which of the two is heard.
nonisolated struct PlaybackPair: Equatable, Sendable {
    let fileID: UUID
    let source: PlaybackItem
    let output: PlaybackItem?
    let audible: PlaybackSide
    /// Where in the source the output starts, once it has been cut; nil while
    /// the two share a timeline.
    var outputStart: TimeInterval? = nil

    /// `time` on this pair's side heard, as a time in the source.
    func sourceTime(_ time: TimeInterval) -> TimeInterval {
        audible == .output ? time + (outputStart ?? 0) : time
    }

    /// The same moment on this pair's side heard, or its start when the cut
    /// left that moment out.
    func time(atSourceTime time: TimeInterval) -> TimeInterval {
        guard audible == .output, let outputStart else { return time }
        let own = time - outputStart
        return own >= 0 && own <= (output?.duration ?? .infinity) ? own : 0
    }

    /// The pair for `file` as the detail pane shows it. The source is read
    /// from the Trash once it has been moved there.
    @MainActor
    static func make(for file: FileItem) -> PlaybackPair {
        let outputURL = file.outputURL
        let channel = outputURL == nil ? nil : file.outputSourceChannel
        let stats = file.stats
        let sourceLoudness: Double?
        if let channel {
            let lufs = stats?.channelLUFS.flatMap { $0.indices.contains(channel) ? $0[channel] : nil }
            sourceLoudness = LoudnessMatch.heard(lufs: lufs, channels: 1)
        } else {
            sourceLoudness = LoudnessMatch.heard(lufs: stats?.lufs, channels: file.fileInfo?.channelCount)
        }
        let source = PlaybackItem(
            url: file.sourceAudioURL,
            channel: channel,
            loudness: sourceLoudness,
            duration: file.fileInfo?.duration
        )
        let output = outputURL.map {
            PlaybackItem(
                url: $0,
                channel: nil,
                loudness: LoudnessMatch.heard(lufs: file.outputCut == nil ? file.outputStats?.lufs : file.outputCut?.uncutLUFS, channels: file.outputFileInfo?.channelCount),
                duration: file.outputFileInfo?.duration,
                revision: file.outputRevision
            )
        }
        return PlaybackPair(
            fileID: file.id,
            source: source,
            output: output,
            audible: output == nil || file.showingSource ? .source : .output,
            outputStart: file.outputCut?.range.start
        )
    }

    func item(_ side: PlaybackSide) -> PlaybackItem? {
        side == .source ? source : output
    }
}

/// Matching the loudness of the source and the output, so a comparison is not
/// won by whichever plays louder.
nonisolated enum LoudnessMatch {
    /// How much louder a channel sounds from both speakers than it measures
    /// alone: 10·log10(2), the second speaker's energy.
    static let dualMonoOffset = 10 * log10(2.0)

    /// Integrated loudness as heard, from ClipHack's measurement of a file of
    /// `channels` channels. nil when there is nothing to compare: no
    /// measurement yet, silence (the −70 LUFS absolute gate, or the −144
    /// sentinel for a file too short to gate), or more than two channels,
    /// which playback folds down without a measurement to match.
    ///
    /// ClipHack's analyzer sums its channels' energy, as BS.1770 does, so a
    /// stereo file's figure is how loud it is from two speakers. Playback plays
    /// a mono file, and a lone channel, in both speakers, where it sounds 3 dB
    /// above its figure. Only the difference between the two sides is ever
    /// used.
    static func heard(lufs: Double?, channels: Int?) -> Double? {
        guard let lufs, let channels, lufs > -70 else { return nil }
        switch channels {
        case 1: return lufs + dualMonoOffset
        case 2: return lufs
        default: return nil
        }
    }

    /// The gain (dB, never above 0) for each side: the louder one is turned
    /// down to the quieter, and nothing is ever turned up, so a match cannot
    /// clip. Unity for both when matching is off or either loudness is
    /// unknown.
    static func gains(source: Double?, output: Double?, enabled: Bool) -> (source: Double, output: Double) {
        guard enabled, let source, let output else { return (0, 0) }
        let difference = output - source
        return difference > 0 ? (0, -difference) : (difference, 0)
    }

    /// Linear amplitude for a gain in dB.
    static func amplitude(dB: Double) -> Float {
        Float(pow(10, dB / 20))
    }
}
