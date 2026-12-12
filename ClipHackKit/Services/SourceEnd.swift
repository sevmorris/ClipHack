import Foundation

/// Whether a file stops inside something its own container says is longer,
/// which is what an incomplete copy or download leaves.
///
/// FFmpeg reads such a file to where it stops. A cut WAV, CAF, Ogg, Opus or
/// fragmented MP4 then claims only the length that is left, so comparing
/// lengths does not show it. FFmpeg's log is no better: it mentions a partial
/// last packet, which a cut between two packets does not leave, and which a
/// complete file with a placeholder size does.
///
/// Answers false when the file can't be read or isn't one of these. A file cut
/// exactly between two pages or fragments can't be told from a whole one.
///
/// The WAV, Wave64 and MP4 parts are WaxOn/WaxOff's, with RF64 and RIFX added.
nonisolated enum SourceEnd {

    static func isCutShort(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), size > 16 else { return false }
        let file = Reader(handle: handle, size: size)
        let head = file.bytes(at: 0, count: 16)
        guard head.count == 16 else { return false }

        let form = id(head[0..<4])
        if ["RIFF", "RIFX", "RF64", "BW64"].contains(form), id(head[8..<12]) == "WAVE" {
            return wavDataIsCut(file, form: form)
        }
        if form == "OggS" { return lastOggPageIsCut(file) }
        if form == "caff" { return cafDataIsCut(file) }
        if head == w64HeaderID { return w64DataIsCut(file) }
        if head == asfHeaderID { return asfFileIsCut(file) }
        if mp4Boxes.contains(id(head[4..<8])) { return mp4FragmentIsCut(file) }
        return false
    }

    // MARK: - Formats

    /// More chunks than any real file has, so a crafted one can't hold a batch up.
    private static let maxChunks = 1_000_000

    /// RIFX has its sizes big-endian. RF64, and BW64 after it, keep the real
    /// size of the audio in a `ds64` chunk, which comes first.
    private static func wavDataIsCut(_ file: Reader, form: String) -> Bool {
        var longSize: UInt64?
        if form == "RF64" || form == "BW64", let ds64 = file.header(at: 12, count: 32), id(ds64[0..<4]) == "ds64" {
            longSize = littleEndian(ds64[16..<24])
        }
        var at: UInt64 = 12
        for _ in 0..<maxChunks {
            guard let header = file.header(at: at, count: 8) else { return false }
            let length = form == "RIFX" ? bigEndian(header[4..<8]) : littleEndian(header[4..<8])
            let left = file.size - at - 8
            if id(header[0..<4]) == "data" {
                if length == 0xFFFF_FFFF, let longSize { return longSize > left && longSize < UInt64(Int64.max) }
                return length > left && !isPlaceholder(length)
            }
            guard length < left else { return false }
            at += 8 + length + length % 2
        }
        return false
    }

    /// What recorders and pipes write for a size they don't know yet, and leave
    /// there when they never learn it: the most the field or a signed reader of
    /// it can hold, less a little for the header or a block. Some write 0,
    /// which is never longer than the file.
    private static func isPlaceholder(_ length: UInt64) -> Bool {
        length >= 0xFFFF_F000 || (0x7FFF_F000...0x8000_0000).contains(length)
    }

    /// Sony Wave64: each chunk has a 16-byte ID, then a size that counts the
    /// 24-byte header, and starts on a multiple of 8. FFmpeg writes the largest
    /// signed size when it can't come back to fill in the real one.
    private static func w64DataIsCut(_ file: Reader) -> Bool {
        var at: UInt64 = 40
        for _ in 0..<maxChunks {
            guard let header = file.header(at: at, count: 24) else { return false }
            let length = littleEndian(header[16..<24])
            let left = file.size - at
            if id(header[0..<4]) == "data" { return length > left && length < UInt64(Int64.max) }
            guard length >= 24, length < left else { return false }
            at += (length + 7) / 8 * 8
        }
        return false
    }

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
        for _ in 0..<maxChunks {
            guard let header = file.header(at: at, count: 12) else { return false }
            let length = bigEndian(header[4..<12])
            if Int64(bitPattern: length) < 0 { return false }
            let left = file.size - at - 12
            if id(header[0..<4]) == "data" { return length > left }
            guard length < left else { return false }
            at += 12 + length
        }
        return false
    }

    /// Only a file in fragments: an ordinary one has a table of all its audio,
    /// so its length is right, and what it lost may be only picture.
    private static func mp4FragmentIsCut(_ file: Reader) -> Bool {
        var at: UInt64 = 0
        var hasFragments = false
        for _ in 0..<maxChunks {
            guard let header = file.header(at: at, count: 8) else { return false }
            let type = id(header[4..<8])
            var length = bigEndian(header[0..<4])
            if length == 1 {
                guard let long = file.header(at: at + 8, count: 8) else { return false }
                length = bigEndian(long[0..<8])
            }
            // A size of 0 runs to the end of the file.
            guard length >= 8 else { return false }
            hasFragments = hasFragments || type == "moof"
            // Junk after the last box can read as a huge one, so only these count.
            if length > file.size - at { return hasFragments && ["moof", "mdat"].contains(type) }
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
    /// "riff" and the tail every Wave64 ID has.
    private static let w64HeaderID: [UInt8] = [
        0x72, 0x69, 0x66, 0x66, 0x2E, 0x91, 0xCF, 0x11, 0xA5, 0xD6, 0x28, 0xDB, 0x04, 0xC1, 0x00, 0x00,
    ]
    private static let asfHeaderID: [UInt8] = [
        0x30, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11, 0xA6, 0xD9, 0x00, 0xAA, 0x00, 0x62, 0xCE, 0x6C,
    ]
    private static let asfFilePropertiesID: [UInt8] = [
        0xA1, 0xDC, 0xAB, 0x8C, 0x47, 0xA9, 0xCF, 0x11, 0x8E, 0xE4, 0x00, 0xC0, 0x0C, 0x20, 0x53, 0x65,
    ]

    private static func id(_ bytes: ArraySlice<UInt8>) -> String {
        String(decoding: bytes, as: UTF8.self)
    }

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
