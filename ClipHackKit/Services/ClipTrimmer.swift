import Foundation

/// Cuts a processed WAV without changing a sample of what it keeps. The output
/// is 24-bit PCM, as the clip already is, so nothing is processed, resampled or
/// dithered a second time.
nonisolated enum ClipTrimmer {
    enum Failure: LocalizedError {
        case wrongLength

        var errorDescription: String? { "The cut file came out the wrong length." }
    }

    /// Writes `range` of `input` to `output`, and checks the length of what
    /// was written before returning.
    static func trim(_ input: URL, to range: CutRange, output: URL) async throws {
        let tools = try await FFmpegManager.shared.ensureTools()
        let rate = try await AudioAnalyzer.info(url: input).sampleRate
        let first = Int((range.start * rate).rounded())
        let last = Int((range.end * rate).rounded())
        try await FFmpegRunner.run(exe: tools.ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-i", input.path, "-map", "0:a:0",
            "-af", "atrim=start_sample=\(first):end_sample=\(last),asetpts=PTS-STARTPTS",
            "-map_metadata", "0", "-c:a", "pcm_s24le"
        ] + FFmpegFilters.wavMuxerOptions + ["-f", "wav", output.path])
        let written = try await AudioAnalyzer.info(url: output).duration * rate
        // A sample or two of slack: the clip's length is not always a whole
        // number of them once it has been through seconds.
        guard abs(written - Double(last - first)) <= 2 else { throw Failure.wrongLength }
    }
}
