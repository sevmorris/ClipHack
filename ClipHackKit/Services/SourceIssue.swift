import Foundation

/// What a finished run says about its source: FFmpeg exits 0 after skipping
/// audio it could not decode, or after reaching the end of a truncated file, so
/// a damaged clip comes out short and looks like a success.
///
/// FFmpeg's error lines alone do not answer it. Harmless files print them too,
/// such as an MP3 with junk after its last frame, and a truncated MP3 prints
/// none. So the length of what came out is compared with the length the source
/// claims, and the log says how far that claim can be trusted.
///
/// The rules are WaxOn/WaxOff's. `endsEarly` is ClipHack's own, for the formats
/// a clip is downloaded in.
nonisolated enum SourceIssue: Equatable, Sendable {
    /// Audio is missing from the output: how many seconds, or nil when the
    /// source only shows that it ends before it should.
    case audioMissing(seconds: TimeInterval?)
    /// The decoder reported errors, and the length does not show a loss.
    case readErrors

    /// - Parameters:
    ///   - readLog: stderr of the run that decoded the source, from
    ///     `FFmpegRunner.captureLog`, with its `[warning]` and `[error]` tags.
    ///   - sourceDuration: the length the source claims for its audio stream.
    ///   - outputDuration: the measured length of the WAV that run wrote.
    ///   - endsEarly: what `SourceEnd.isCutShort` says of the source.
    static func assess(
        readLog: String,
        sourceDuration: TimeInterval?,
        outputDuration: TimeInterval?,
        endsEarly: Bool
    ) -> SourceIssue? {
        let lines = readLog.split(whereSeparator: \.isNewline)

        // Only the audio stream is mapped, so a `dec:` line is about its
        // decoder and an `in#` line about the file. Artwork is neither.
        let hasReadErrors = lines.contains {
            $0.contains("[error]") && ($0.contains("[dec:") || $0.contains("[in#"))
        }

        // Raw AAC, and MP3 with no Xing header, carry no length. FFmpeg then
        // divides the file size by a bitrate, which can be off by half.
        let isEstimate = readLog.contains("Estimating duration from bitrate")
            || readLog.contains("using bitrate for duration")

        if let sourceDuration, let outputDuration {
            let missing = sourceDuration - outputDuration
            if isEstimate {
                if hasReadErrors, missing > max(0.5, sourceDuration * 0.05) {
                    return .audioMissing(seconds: missing)
                }
            } else if missing > (hasReadErrors ? 0.05 : 0.5) {
                return .audioMissing(seconds: missing)
            }
        }

        // A truncated WAV claims only what is left of it, so its length agrees
        // with the output. The last packet gives it away. A recorder that was
        // streaming, or that lost power, leaves the size blank instead; FFmpeg
        // says it ignores that size, and the audio is all there.
        let wavEndsEarly = lines.contains {
            $0.contains("corrupt input packet") && ($0.contains("/wav") || $0.contains("/w64"))
        } && !readLog.contains("Ignoring maximum wav data size")
        if endsEarly || wavEndsEarly {
            return .audioMissing(seconds: nil)
        }

        return hasReadErrors ? .readErrors : nil
    }

    /// What is wrong, for the file's line in the notice after a batch.
    var explanation: String {
        switch self {
        case .audioMissing(let seconds?):
            return "about \(Self.describe(seconds)) of its audio could not be read, and the output is shorter by that much."
        case .audioMissing(nil):
            return "it is cut short. The output has only the audio that is there."
        case .readErrors:
            return "FFmpeg reported errors while reading it, so some of its audio may be missing or damaged."
        }
    }

    private static func describe(_ seconds: TimeInterval) -> String {
        if seconds < 10 { return String(format: "%.1f s", seconds) }
        let whole = Int(seconds.rounded())
        return whole < 60 ? "\(whole) s" : "\(whole / 60) min \(whole % 60) s"
    }
}
