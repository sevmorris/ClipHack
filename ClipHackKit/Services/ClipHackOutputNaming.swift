import Foundation

enum ClipHackOutputNaming {
    /// ClipHack outputs: `{name}-{44k|48k}{norm-}clipped-{limit}dB.wav`
    nonisolated static func looksLikeClipHackOutput(_ url: URL) -> Bool {
        let base = url.deletingPathExtension().lastPathComponent
        return base.range(
            of: #"\d{2}k(norm-)?clipped-"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil
    }

    /// An output's stem as the clip's name and what processing added to it:
    /// `Clip 1.13 to .55` and `-44knorm-clipped-1dB`, with any ` (1)` after it.
    /// The second is empty when the name has no such ending.
    nonisolated static func split(_ stem: String) -> (name: String, suffix: String) {
        guard let range = stem.range(
            of: #"-\d{2}k(norm-)?clipped-[\d.]+dB( \(\d+\))?$"#,
            options: [.regularExpression, .caseInsensitive]
        ) else { return (stem, "") }
        return (String(stem[..<range.lowerBound]), String(stem[range]))
    }
}
