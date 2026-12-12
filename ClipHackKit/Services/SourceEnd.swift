import Foundation

/// Whether a file stops inside something its own container says is longer,
/// which is what an incomplete copy or download leaves.
///
/// FFmpeg reads such a file to where it stops and says little or nothing. A
/// cut Ogg or Opus file, or a cut fragmented MP4, then claims only the length
/// that is left, so comparing lengths does not show it either. A truncated WAV
/// is in FFmpeg's log, and `SourceIssue` reads it there.
///
/// Answers false when the file can't be read or isn't one of these. A file cut
/// exactly between two pages or fragments can't be told from a whole one.
nonisolated enum SourceEnd {

    static func isCutShort(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), size > 16 else { return false }
        let file = Reader(handle: handle, size: size)
        let head = file.bytes(at: 0, count: 16)
        guard head.count == 16 else { return false }

        if head.starts(with: Array("OggS".utf8)) { return lastOggPageIsCut(file) }
        if head.starts(with: Array("caff".utf8)) { return cafDataIsCut(file) }
        if head == asfHeaderID { return asfFileIsCut(file) }
        if mp4Boxes.contains(String(decoding: head[4..<8], as: UTF8.self)) { return lastMP4BoxIsCut(file) }
        return false
    }

    // MARK: - Formats

    /// Every page gives its own length. 65,307 bytes is the longest one, so the
    /// last page starts within that of the end.
    private static func lastOggPageIsCut(_ file: Reader) -> Bool {
        let start = file.size > 65_307 ? file.size - 65_307 : 0
        let tail = file.bytes(at: start, count: 65_307)
        let mark = Array("OggS".utf8)
        var at = tail.count - mark.count
        while at >= 0 {
            // The byte after the mark is the version, always 0.
            if tail[at..<(at + 4)].elementsEqual(mark), at + 4 >= tail.count || tail[at + 4] == 0 {
                guard at + 27 <= tail.count else { return true }
                let segments = Int(tail[at + 26])
                guard at + 27 + segments <= tail.count else { return true }
                let body = tail[(at + 27)..<(at + 27 + segments)].reduce(0) { $0 + Int($1) }
                return at + 27 + segments + body > tail.count
            }
            at -= 1
        }
        return false
    }

    /// A data chunk of size −1 runs to the end of the file. That is what a
    /// recorder writes while it records, so it isn't a cut.
    private static func cafDataIsCut(_ file: Reader) -> Bool {
        var at: UInt64 = 8
        while let header = file.header(at: at, count: 12) {
            let length = bigEndian(header[4..<12])
            if Int64(bitPattern: length) < 0 { return false }
            let left = file.size - at - 12
            if header[0..<4].elementsEqual(Array("data".utf8)) { return length > left }
            guard length < left else { return false }
            at += 12 + length
        }
        return false
    }

    /// Only a box that holds audio, or says where it is, counts: what follows
    /// the last real box may be junk that reads as a huge one.
    private static func lastMP4BoxIsCut(_ file: Reader) -> Bool {
        var at: UInt64 = 0
        while let header = file.header(at: at, count: 8) {
            var length = bigEndian(header[0..<4])
            if length == 0 { return false } // runs to the end of the file
            if length == 1 {
                guard let long = file.header(at: at + 8, count: 8) else { return false }
                length = bigEndian(long[0..<8])
            }
            guard length >= 8 else { return false }
            let left = file.size - at
            if length > left {
                return ["moov", "moof", "mdat"].contains(String(decoding: header[4..<8], as: UTF8.self))
            }
            at += length
        }
        return false
    }

    /// The file properties object gives the size of the whole file, unless the
    /// broadcast flag says it was written live. A twentieth of slack, as
    /// FFmpeg allows: up to there it trusts the header's length, and the
    /// missing audio shows in that.
    private static func asfFileIsCut(_ file: Reader) -> Bool {
        let header = file.bytes(at: 0, count: 64 * 1024)
        guard let found = Data(header).range(of: Data(asfFilePropertiesID)),
              found.lowerBound + 92 <= header.count else { return false }
        let at = found.lowerBound
        let claimed = littleEndian(header[(at + 40)..<(at + 48)])
        let isBroadcast = header[at + 88] & 1 == 1
        guard !isBroadcast, claimed > file.size else { return false }
        return claimed - file.size > claimed / 20
    }

    // MARK: - Reading

    private static let mp4Boxes: Set<String> = ["ftyp", "moov", "mdat", "moof", "styp", "sidx", "free", "skip", "wide"]
    private static let asfHeaderID: [UInt8] = [
        0x30, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11, 0xA6, 0xD9, 0x00, 0xAA, 0x00, 0x62, 0xCE, 0x6C,
    ]
    private static let asfFilePropertiesID: [UInt8] = [
        0xA1, 0xDC, 0xAB, 0x8C, 0x47, 0xA9, 0xCF, 0x11, 0x8E, 0xE4, 0x00, 0xC0, 0x0C, 0x20, 0x53, 0x65,
    ]

    private static func bigEndian(_ bytes: ArraySlice<UInt8>) -> UInt64 {
        bytes.reduce(0) { $0 << 8 | UInt64($1) }
    }

    private static func littleEndian(_ bytes: ArraySlice<UInt8>) -> UInt64 {
        bytes.reversed().reduce(0) { $0 << 8 | UInt64($1) }
    }

    private struct Reader {
        let handle: FileHandle
        let size: UInt64

        /// Up to `count` bytes from `offset`; fewer at the end of the file.
        func bytes(at offset: UInt64, count: Int) -> [UInt8] {
            guard (try? handle.seek(toOffset: offset)) != nil,
                  let data = try? handle.read(upToCount: count) else { return [] }
            return [UInt8](data)
        }

        /// Exactly `count` bytes, or nil when the file ends first.
        func header(at offset: UInt64, count: Int) -> [UInt8]? {
            guard offset <= size, size - offset >= UInt64(count) else { return nil }
            let read = bytes(at: offset, count: count)
            return read.count == count ? read : nil
        }
    }
}
