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

    /// Whether `other` plays the same audio, whatever is known about it.
    /// Playback reopens a file only when this changes.
    func playsSameAudio(as other: PlaybackItem?) -> Bool {
        guard let other else { return false }
        return url == other.url && channel == other.channel
    }
}

/// What playback plays for the row the detail pane shows: its source, its
/// output once there is one, and which of the two is heard.
nonisolated struct PlaybackPair: Equatable, Sendable {
    let fileID: UUID
    let source: PlaybackItem
    let output: PlaybackItem?
    let audible: PlaybackSide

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
                loudness: LoudnessMatch.heard(lufs: file.outputStats?.lufs, channels: file.outputFileInfo?.channelCount),
                duration: file.outputFileInfo?.duration
            )
        }
        return PlaybackPair(
            fileID: file.id,
            source: source,
            output: output,
            audible: output == nil || file.showingSource ? .source : .output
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
    /// ClipHack's analyzer averages its channels' energy where BS.1770 sums
    /// them, so its figure for a stereo file is what one of its channels would
    /// read alone. Playback plays a mono file, and a lone channel, in both
    /// speakers, so mono and stereo alike sound 3 dB above the figure. Only the
    /// difference between the two sides is ever used.
    static func heard(lufs: Double?, channels: Int?) -> Double? {
        guard let lufs, let channels, lufs > -70 else { return nil }
        switch channels {
        case 1, 2: return lufs + dualMonoOffset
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
