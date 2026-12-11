import AudioToolbox
import AVFoundation
import Foundation

/// An audio file read on the timeline FFmpeg gives it, which is the timeline
/// of every output ClipHack makes from it. What the app draws and plays of a
/// source then lines up, sample for sample, with its output.
///
/// Core Audio and FFmpeg agree on where a file's audio starts for every format
/// but MPEG audio, whose decoders run late and whose encoders pad the start:
/// - An MP3 with a LAME tag (most of them) says how much its encoder padded.
///   FFmpeg trims that and its decoder's delay. Core Audio reads the tag only
///   in an MPEG-1 stereo file; in a mono one, or one at 24 kHz or below, it
///   trims its decoder's delay alone, and every sample comes late by the
///   encoder's padding (576 frames from LAME).
/// - An MP3 with no tag: FFmpeg trims nothing, Core Audio its decoder's 529
///   frames, so Core Audio is that much early.
/// - MP2: FFmpeg trims nothing, Core Audio 241 frames.
///
/// `lead` is that difference, worked out when the file is opened. Every frame
/// position here is FFmpeg's: frame `n` here is frame `n + lead` of Core
/// Audio's decode, and a frame before Core Audio's first reads as silence.
/// For anything that is not MPEG audio, `lead` is 0 and this is the file as
/// Core Audio reads it.
nonisolated final class AlignedAudioFile {
    /// Frames by which Core Audio's decode puts a sample later than FFmpeg's;
    /// negative when it puts it earlier.
    let lead: Int
    /// Frames on FFmpeg's timeline. Where the file says how long it is (a LAME
    /// tag), the encoder's padding at the end is left out too.
    let length: AVAudioFramePosition
    /// The next frame `read` returns.
    var framePosition: AVAudioFramePosition = 0

    var processingFormat: AVAudioFormat { file.processingFormat }
    var fileFormat: AVAudioFormat { file.fileFormat }

    private let file: AVAudioFile

    init(forReading url: URL) throws {
        file = try AVAudioFile(forReading: url)
        let timeline = MPEGAudioTimeline.read(url: url, format: file.fileFormat)
        lead = timeline?.lead ?? 0
        var length = file.length - AVAudioFramePosition(lead)
        if let stated = timeline?.length { length = min(length, stated) }
        self.length = max(0, length)
    }

    /// Reads as much as `buffer` holds, as `AVAudioFile.read(into:)` does.
    func read(into buffer: AVAudioPCMBuffer) throws {
        try read(into: buffer, frameCount: buffer.frameCapacity)
    }

    /// Reads up to `frameCount` frames from `framePosition`, fewer at the end.
    func read(into buffer: AVAudioPCMBuffer, frameCount: AVAudioFrameCount) throws {
        let remaining = max(0, length - framePosition)
        let wanted = Int(min(AVAudioFramePosition(min(frameCount, buffer.frameCapacity)), remaining))
        guard wanted > 0 else {
            buffer.frameLength = 0
            return
        }
        // Frames before the first Core Audio decodes, when it starts early.
        let silent = Int(min(AVAudioFramePosition(wanted), max(0, -(framePosition + AVAudioFramePosition(lead)))))
        var decoded = 0
        if wanted > silent {
            let position = framePosition + AVAudioFramePosition(silent + lead)
            if file.framePosition != position { file.framePosition = position }
            try file.read(into: buffer, frameCount: AVAudioFrameCount(wanted - silent))
            decoded = Int(buffer.frameLength)
        }
        if silent > 0, let data = buffer.floatChannelData {
            for channel in 0..<Int(buffer.format.channelCount) {
                let samples = data[channel]
                if decoded > 0 {
                    memmove(samples + silent, samples, decoded * MemoryLayout<Float>.size)
                }
                samples.update(repeating: 0, count: silent)
            }
        }
        buffer.frameLength = AVAudioFrameCount(silent + decoded)
        framePosition += AVAudioFramePosition(silent + decoded)
    }
}

/// Where FFmpeg and Core Audio each start an MPEG audio file, from its first
/// frame and Core Audio's own reading of it.
nonisolated enum MPEGAudioTimeline {
    struct Timeline: Equatable {
        /// As `AlignedAudioFile.lead`.
        let lead: Int
        /// The length FFmpeg decodes, when a LAME tag states it.
        let length: AVAudioFramePosition?
    }

    /// The decoder delay each decoder trims from a Layer III stream: FFmpeg's
    /// only when a LAME tag says to (as 528 + 1), Core Audio's always.
    static let layer3DecoderDelay = 529
    /// What Core Audio trims from a Layer II stream. FFmpeg trims nothing.
    static let coreAudioLayer2Delay = 241

    /// nil for anything but a plain MPEG audio stream of Layer II or III, and
    /// for one whose first frame cannot be found, which is then read as Core
    /// Audio reads it.
    static func read(url: URL, format: AVAudioFormat) -> Timeline? {
        let formatID = format.streamDescription.pointee.mFormatID
        guard formatID == kAudioFormatMPEGLayer3 || formatID == kAudioFormatMPEGLayer2 else { return nil }
        // Core Audio's file type, so that MPEG audio inside another container
        // (a WAV, a QuickTime movie), whose frames are not where a plain
        // stream's are, is left alone.
        guard let coreAudio = CoreAudioReading(url: url),
              coreAudio.fileType == kAudioFileMP3Type || coreAudio.fileType == kAudioFileMP2Type,
              let bytes = firstFrameBytes(url: url),
              let frame = FrameHeader.first(in: bytes)
        else { return nil }
        return timeline(frame: frame, in: bytes, coreAudioPriming: coreAudio.priming)
    }

    /// The timeline for a stream whose first frame is `frame`, at its
    /// offset in `bytes`.
    static func timeline(frame: FrameHeader, in bytes: [UInt8], coreAudioPriming: Int) -> Timeline? {
        let coreAudioSkip: Int
        switch frame.layer {
        case 3: coreAudioSkip = layer3DecoderDelay + coreAudioPriming
        case 2: coreAudioSkip = coreAudioLayer2Delay + coreAudioPriming
        default: return nil
        }
        var ffmpegSkip = 0
        var length: AVAudioFramePosition?
        if frame.layer == 3, let tag = LAMETag(frame: frame, in: bytes) {
            ffmpegSkip = tag.startPadding + layer3DecoderDelay
            if tag.frames > 0 {
                length = AVAudioFramePosition(tag.frames * frame.samplesPerFrame - tag.startPadding - tag.endPadding)
            }
        }
        return Timeline(lead: ffmpegSkip - coreAudioSkip, length: length)
    }

    // MARK: - Reading the file

    /// What Core Audio makes of the file: its type, and the encoder padding it
    /// trims, which it knows only when it has read a LAME tag.
    private struct CoreAudioReading {
        let fileType: AudioFileTypeID
        let priming: Int

        init?(url: URL) {
            var fileID: AudioFileID?
            guard AudioFileOpenURL(url as CFURL, .readPermission, 0, &fileID) == noErr, let fileID else { return nil }
            defer { AudioFileClose(fileID) }
            var type: AudioFileTypeID = 0
            var size = UInt32(MemoryLayout<AudioFileTypeID>.size)
            guard AudioFileGetProperty(fileID, kAudioFilePropertyFileFormat, &size, &type) == noErr else { return nil }
            fileType = type
            var table = AudioFilePacketTableInfo()
            size = UInt32(MemoryLayout<AudioFilePacketTableInfo>.size)
            let status = AudioFileGetProperty(fileID, kAudioFilePropertyPacketTableInfo, &size, &table)
            priming = status == noErr ? Int(table.mPrimingFrames) : 0
        }
    }

    /// The bytes from the end of any ID3v2 tags (which can hold cover art, so
    /// are skipped rather than read) to 64 KB past it, where FFmpeg also stops
    /// looking for the first frame.
    private static func firstFrameBytes(url: URL) -> [UInt8]? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var offset: UInt64 = 0
        while true {
            guard (try? handle.seek(toOffset: offset)) != nil,
                  let header = try? handle.read(upToCount: 10), header.count == 10
            else { return nil }
            let h = [UInt8](header)
            guard h[0] == 0x49, h[1] == 0x44, h[2] == 0x33,
                  h[6] < 0x80, h[7] < 0x80, h[8] < 0x80, h[9] < 0x80
            else { break }
            let size = UInt64(h[6]) << 21 | UInt64(h[7]) << 14 | UInt64(h[8]) << 7 | UInt64(h[9])
            let footer: UInt64 = h[5] & 0x10 != 0 ? 10 : 0
            offset += 10 + size + footer
        }
        guard (try? handle.seek(toOffset: offset)) != nil,
              let data = try? handle.read(upToCount: 64 * 1024)
        else { return nil }
        return [UInt8](data)
    }

    // MARK: - Parsing

    /// An MPEG audio frame header.
    struct FrameHeader: Equatable {
        /// Where it starts in the bytes it was found in.
        let offset: Int
        /// 1 for MPEG-1, 2 for MPEG-2, 25 for MPEG-2.5.
        let version: Int
        /// 1, 2 or 3.
        let layer: Int
        let sampleRate: Int
        let isMono: Bool
        /// Its whole length in bytes, header included.
        let byteCount: Int

        var samplesPerFrame: Int {
            switch layer {
            case 1: return 384
            case 2: return 1152
            default: return version == 1 ? 1152 : 576
            }
        }

        /// The first header in `bytes` that the next frame's header follows,
        /// as FFmpeg finds it: a lone false sync in leftover tag data is passed
        /// over. A frame that runs to the end of `bytes` is taken on its own.
        static func first(in bytes: [UInt8]) -> FrameHeader? {
            var offset = 0
            while offset + 4 <= bytes.count {
                if let header = FrameHeader(bytes: bytes, at: offset) {
                    let next = offset + header.byteCount
                    if next + 4 > bytes.count { return header }
                    if let following = FrameHeader(bytes: bytes, at: next),
                       following.version == header.version,
                       following.layer == header.layer,
                       following.sampleRate == header.sampleRate {
                        return header
                    }
                }
                offset += 1
            }
            return nil
        }

        init?(bytes: [UInt8], at offset: Int) {
            guard offset + 4 <= bytes.count, bytes[offset] == 0xFF, bytes[offset + 1] & 0xE0 == 0xE0 else { return nil }
            let b1 = bytes[offset + 1], b2 = bytes[offset + 2], b3 = bytes[offset + 3]
            let versionBits = Int(b1 >> 3) & 3
            let layerBits = Int(b1 >> 1) & 3
            let bitrateIndex = Int(b2 >> 4)
            let rateIndex = Int(b2 >> 2) & 3
            // Reserved values, and free format, which has no length to check.
            guard versionBits != 1, layerBits != 0, bitrateIndex != 0, bitrateIndex != 15, rateIndex != 3 else { return nil }
            let version = versionBits == 3 ? 1 : (versionBits == 2 ? 2 : 25)
            let layer = 4 - layerBits
            let rates = version == 1 ? [44100, 48000, 32000] : (version == 2 ? [22050, 24000, 16000] : [11025, 12000, 8000])
            let sampleRate = rates[rateIndex]
            let kbps = Self.bitrates(version: version, layer: layer)[bitrateIndex]
            let padding = Int(b2 >> 1) & 1
            let bitrate = kbps * 1000
            let byteCount: Int
            switch layer {
            case 1: byteCount = (12 * bitrate / sampleRate + padding) * 4
            case 3 where version != 1: byteCount = 72 * bitrate / sampleRate + padding
            default: byteCount = 144 * bitrate / sampleRate + padding
            }
            guard byteCount > 4 else { return nil }
            self.offset = offset
            self.version = version
            self.layer = layer
            self.sampleRate = sampleRate
            self.isMono = (b3 >> 6) == 3
            self.byteCount = byteCount
        }

        private static func bitrates(version: Int, layer: Int) -> [Int] {
            switch (version == 1, layer) {
            case (true, 1): return [0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448]
            case (true, 2): return [0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384]
            case (true, _): return [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320]
            case (false, 1): return [0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256]
            case (false, _): return [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160]
            }
        }
    }

    /// The padding a LAME tag records, read where FFmpeg reads it: a Xing or
    /// Info header just past the first frame's side information, whose
    /// encoder is LAME or FFmpeg's own (the only ones FFmpeg trusts).
    struct LAMETag: Equatable {
        let startPadding: Int
        let endPadding: Int
        /// Frames of audio the tag counts; 0 when it does not say.
        let frames: Int

        init?(frame: FrameHeader, in bytes: [UInt8]) {
            let sideInformation = frame.version == 1 ? (frame.isMono ? 17 : 32) : (frame.isMono ? 9 : 17)
            var cursor = frame.offset + 4 + sideInformation
            func take(_ count: Int) -> ArraySlice<UInt8>? {
                guard cursor + count <= bytes.count else { return nil }
                defer { cursor += count }
                return bytes[cursor..<cursor + count]
            }
            func bigEndian(_ slice: ArraySlice<UInt8>) -> Int {
                slice.reduce(0) { $0 << 8 | Int($1) }
            }
            guard let id = take(4), Array(id) == Array("Xing".utf8) || Array(id) == Array("Info".utf8),
                  let flags = take(4).map(bigEndian)
            else { return nil }
            var frames = 0
            if flags & 1 != 0 {
                guard let count = take(4) else { return nil }
                frames = bigEndian(count)
            }
            if flags & 2 != 0 { guard take(4) != nil else { return nil } }
            if flags & 4 != 0 { guard take(100) != nil else { return nil } }
            if flags & 8 != 0 { guard take(4) != nil else { return nil } }
            guard let encoder = take(9),
                  ["LAME", "Lavf", "Lavc"].contains(where: { Array(encoder.prefix(4)) == Array($0.utf8) }),
                  take(12) != nil,
                  let delays = take(3).map(bigEndian)
            else { return nil }
            startPadding = delays >> 12
            endPadding = delays & 0xFFF
            self.frames = frames
        }
    }
}
