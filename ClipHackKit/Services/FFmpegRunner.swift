@preconcurrency import Foundation

/// ffmpeg/ffprobe invocations for ClipHack: timeout policy, exit-code handling,
/// and the parsers for what the filters print. Running the process itself is
/// `FFmpegProcess`, which is shared verbatim with the sibling app repos and
/// knows nothing about any of this.
enum FFmpegRunner {
    static func run(exe: String, args: [String]) async throws {
        let (exitCode, stderr) = try await FFmpegProcess.launch(
            exe: exe, args: args, capture: .stderr, timeoutSeconds: processTimeoutSeconds
        )
        if exitCode != 0 {
            throw ProcessingError.ffmpegFailed(
                code: exitCode,
                message: stderr.isEmpty ? "Exit code \(exitCode)" : stderr
            )
        }
    }

    static func capture(exe: String, args: [String]) async throws -> String {
        let (exitCode, stderr) = try await FFmpegProcess.launch(
            exe: exe, args: args, capture: .stderr, timeoutSeconds: processTimeoutSeconds
        )
        if exitCode != 0 {
            throw ProcessingError.ffmpegFailed(
                code: exitCode,
                message: stderr.isEmpty ? "Exit code \(exitCode)" : stderr
            )
        }
        return stderr
    }

    /// The flags that go with `captureLog`: each stderr line tagged with its
    /// level, down to warnings.
    nonisolated static let readLogFlags = ["-loglevel", "level+warning"]

    /// Run a command whose arguments ask for level tags (`readLogFlags`) and
    /// return its stderr, so a caller can read what FFmpeg said about a run
    /// that succeeded. Throws on non-zero exit, with only the error lines in
    /// the message: it shows on the file's row.
    static func captureLog(exe: String, args: [String]) async throws -> String {
        let (exitCode, stderr) = try await FFmpegProcess.launch(
            exe: exe, args: args, capture: .stderr, timeoutSeconds: processTimeoutSeconds
        )
        if exitCode != 0 {
            let message = errorLines(fromTaggedLog: stderr)
            throw ProcessingError.ffmpegFailed(
                code: exitCode,
                message: message.isEmpty ? "Exit code \(exitCode)" : message
            )
        }
        return stderr
    }

    /// The error lines of a level-tagged log, without their tags. The whole
    /// log when it has none, so a failure never loses its only explanation.
    nonisolated static func errorLines(fromTaggedLog log: String) -> String {
        let tags = ["[error] ", "[fatal] ", "[panic] "]
        let errors = log.split(whereSeparator: \.isNewline).compactMap { line -> String? in
            guard let tag = tags.first(where: { line.contains($0) }) else { return nil }
            return line.replacingOccurrences(of: tag, with: "")
        }
        return errors.isEmpty ? log : errors.joined(separator: "\n")
    }

    /// The length in seconds of the first audio stream, or nil when the file
    /// does not say or ffprobe fails. The stream's, not the container's: a
    /// video can run on after its audio ends. For a WAV ClipHack has written it
    /// is exact; for a source it is what the file claims, or an estimate.
    static func audioStreamDuration(ffprobe: String, url: URL) async -> TimeInterval? {
        guard let output = try? await captureStdout(exe: ffprobe, args: [
            "-v", "error",
            "-select_streams", "a:0",
            "-show_entries", "stream=duration",
            "-of", "default=noprint_wrappers=1:nokey=1",
            url.path
        ]), let seconds = Double(output.trimmingCharacters(in: .whitespacesAndNewlines)),
              seconds.isFinite, seconds >= 0 else { return nil }
        return seconds
    }

    static func captureStdout(exe: String, args: [String]) async throws -> String {
        let (exitCode, stdout) = try await FFmpegProcess.launch(
            exe: exe, args: args, capture: .stdout, timeoutSeconds: processTimeoutSeconds
        )
        if exitCode != 0 {
            throw ProcessingError.ffmpegFailed(
                code: exitCode,
                message: stdout.isEmpty ? "Exit code \(exitCode)" : stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        return stdout
    }

    nonisolated static func parseLoudnormJSON(from output: String) -> [String: String]? {
        let searchStart: String.Index
        if let prefixRange = output.range(of: "[Parsed_loudnorm_", options: .backwards) {
            searchStart = prefixRange.upperBound
        } else {
            searchStart = output.startIndex
        }
        guard let braceRange = output.range(of: "{", range: searchStart..<output.endIndex) else { return nil }

        var depth = 0
        var jsonEnd: String.Index?
        outer: for idx in output[braceRange.lowerBound...].indices {
            switch output[idx] {
            case "{": depth += 1
            case "}":
                depth -= 1
                if depth == 0 { jsonEnd = idx; break outer }
            default: break
            }
        }

        guard let jsonEnd else { return nil }

        let jsonStr = String(output[braceRange.lowerBound...jsonEnd])
        guard let data = jsonStr.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data),
              let dict = json as? [String: Any] else {
            return nil
        }

        var result: [String: String] = [:]
        for (key, value) in dict {
            if let s = value as? String {
                result[key] = s
            } else if let n = value as? NSNumber {
                result[key] = n.stringValue
            }
        }
        return result.isEmpty ? nil : result
    }

    nonisolated static func loudnormMeasurementsAreFinite(_ json: [String: String]) -> Bool {
        let keys = ["input_i", "input_tp", "input_lra", "input_thresh", "target_offset"]
        for key in keys {
            guard let raw = json[key], let value = Double(raw), value.isFinite else { return false }
        }
        return true
    }

    /// Watchdog ceiling for one ffmpeg invocation. ClipHack handles short clips,
    /// so a flat ceiling is adequate; a per-file proportional timeout would only
    /// matter for long-form input.
    nonisolated static let processTimeoutSeconds: Int = 900
}
