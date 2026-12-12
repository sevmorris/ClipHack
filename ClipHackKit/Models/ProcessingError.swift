import Foundation

struct JobResult: Sendable {
    let id: UUID
    let input: URL
    let output: URL
    /// The channel of the input the output was made from, when it was made
    /// from one channel alone; nil when it kept every channel.
    var sourceChannel: Int? = nil
    /// Set when the source may be damaged. The output is written all the same,
    /// and the original is never moved to the Trash.
    var sourceIssue: SourceIssue? = nil
}

struct ClipHackJobFailure: Sendable {
    let id: UUID
    let message: String
}

/// Per-file outcomes from a batch — one file failing does not abort the rest.
struct ClipHackBatchRunResult: Sendable {
    let successes: [JobResult]
    let failures: [ClipHackJobFailure]
}

enum ProcessingError: LocalizedError {
    case invalidInput
    case tempDirectoryFailed
    case ffmpegNotFound
    case ffmpegFailed(code: Int32, message: String)
    case outputMissing
    case analysisError(String)
    /// ffprobe ran and the file has no audio stream it can read.
    case noAudioStream
    /// The file has an audio stream, and FFmpeg read nothing from it.
    case noAudioRead
    /// ffprobe itself could not run, so the file was never checked.
    case probeFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidInput:
            return "Invalid input file"
        case .tempDirectoryFailed:
            return "Failed to create temporary directory"
        case .ffmpegNotFound:
            return "FFmpeg executable not found"
        case .ffmpegFailed(let code, let message):
            return "FFmpeg failed (\(code)): \(message)"
        case .outputMissing:
            return "Processing produced no output"
        case .analysisError(let message):
            return "Audio analysis failed: \(message)"
        case .noAudioStream:
            return "No audio stream found — file may be misnamed or unsupported."
        case .noAudioRead:
            return "No audio could be read from this file, so no output was written. It may be empty, or a recording that was never finished."
        case .probeFailed(let detail):
            return "The bundled ffprobe failed to run: \(detail). The file was not checked — update or reinstall ClipHack."
        }
    }
}
