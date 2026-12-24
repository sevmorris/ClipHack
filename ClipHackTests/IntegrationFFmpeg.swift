import Foundation
import XCTest
@testable import ClipHackKit

enum IntegrationFFmpeg {
    static func locate() throws -> (ffmpeg: String, ffprobe: String) {
        let root = projectRoot()
        let ffmpeg = root.appendingPathComponent("ClipHackKit/ffmpeg")
        let ffprobe = root.appendingPathComponent("ClipHackKit/ffprobe")
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: ffmpeg.path),
              fm.isExecutableFile(atPath: ffprobe.path) else {
            throw XCTSkip("FFmpeg binaries missing — run ./scripts/fetch-ffmpeg.sh")
        }
        return (ffmpeg.path, ffprobe.path)
    }

    static func makeSineWAV(
        ffmpeg: String,
        directory: URL,
        name: String,
        durationSeconds: Double,
        sampleRate: Int,
        channels: Int = 1
    ) throws -> URL {
        let out = directory.appendingPathComponent(name)
        try run(ffmpeg: ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=\(durationSeconds)",
            "-ar", "\(sampleRate)", "-ac", "\(channels)",
            "-c:a", "pcm_s16le",
            out.path
        ])
        return out
    }

    /// Integrated loudness of `url` as FFmpeg's `ebur128` filter measures it,
    /// at full precision (its summary prints one decimal). The per-frame
    /// readings go to a file in `directory`, whose path must not hold a
    /// character the filter graph treats specially (`:` `,` `'` `\`).
    static func ebur128IntegratedLoudness(ffmpeg: String, url: URL, directory: URL) throws -> Double {
        guard let last = try ebur128Values("I", ffmpeg: ffmpeg, url: url, directory: directory).last else {
            throw NSError(domain: "IntegrationFFmpeg", code: 0, userInfo: [
                NSLocalizedDescriptionKey: "ebur128 printed no integrated loudness for \(url.lastPathComponent)"
            ])
        }
        return last
    }

    /// `ebur128`'s short-term loudness (3 s) after each 100 ms of the file.
    /// The first 29 cover less than a whole window.
    static func ebur128ShortTermLoudness(ffmpeg: String, url: URL, directory: URL) throws -> [Double] {
        try ebur128Values("S", ffmpeg: ffmpeg, url: url, directory: directory)
    }

    private static func ebur128Values(_ key: String, ffmpeg: String, url: URL, directory: URL) throws -> [Double] {
        let log = directory.appendingPathComponent("ebur128-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: log) }
        try run(ffmpeg: ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-nostats",
            "-i", url.path,
            "-af", "ebur128=metadata=1,ametadata=mode=print:key=lavfi.r128.\(key):file=\(log.path)",
            "-f", "null", "-"
        ])
        let prefix = "lavfi.r128.\(key)="
        return try String(contentsOf: log, encoding: .utf8)
            .split(separator: "\n")
            .filter { $0.hasPrefix(prefix) }
            .compactMap { Double($0.dropFirst(prefix.count)) }
    }

    /// A sine WAV titled "Café" in Latin-1, as older recorders and taggers write
    /// it: its é is the single byte 0xE9, which is not valid UTF-8. FFmpeg
    /// takes its arguments as UTF-8, so the byte is patched in afterwards.
    static func makeLatin1TitledWAV(ffmpeg: String, directory: URL, name: String) throws -> URL {
        let out = directory.appendingPathComponent(name)
        try run(ffmpeg: ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=3",
            "-ar", "44100", "-ac", "1", "-c:a", "pcm_s16le",
            "-metadata", "title=Caf#",
            out.path
        ])
        var data = try Data(contentsOf: out)
        let title = try XCTUnwrap(data.range(of: Data("Caf#".utf8)), "the WAV must carry its title")
        data[title.upperBound - 1] = 0xE9
        try data.write(to: out)
        return out
    }

    static func run(ffmpeg: String, args: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffmpeg)
        process.arguments = args
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        let err = Pipe()
        process.standardError = err
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw NSError(domain: "IntegrationFFmpeg", code: Int(process.terminationStatus), userInfo: [
                NSLocalizedDescriptionKey: msg.isEmpty ? "ffmpeg exit \(process.terminationStatus)" : msg
            ])
        }
    }

    private static func projectRoot() -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }
}
