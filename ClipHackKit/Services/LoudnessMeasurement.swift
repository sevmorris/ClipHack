import Foundation

/// What a `loudnorm=print_format=json` run measured of a clip: what Loudness
/// Norm needs to set its one gain, and to see whether a peak would pass the
/// ceiling.
nonisolated struct LoudnessMeasurement: Equatable, Sendable {
    /// Integrated loudness in LUFS.
    let loudness: Double
    /// The highest true peak in dBTP.
    let truePeak: Double

    /// nil for a silent clip or one too short to have a loudness, for which
    /// `loudnorm` prints `-inf`: there is no gain to apply.
    init?(json: [String: String]) {
        guard let loudness = json["input_i"].flatMap(Double.init), loudness.isFinite,
              let truePeak = json["input_tp"].flatMap(Double.init), truePeak.isFinite else { return nil }
        self.loudness = loudness
        self.truePeak = truePeak
    }
}
