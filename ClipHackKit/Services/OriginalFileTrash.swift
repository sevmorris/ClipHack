import Foundation

/// Moves a source file to the Trash once its processed result is safely on disk.
///
/// Trash rather than delete: processing is lossy and settings-dependent, so a
/// bad result has to stay recoverable from the Finder.
///
/// `nonisolated`: file handling only, and callers inject `trash` as a closure.
nonisolated enum OriginalFileTrash {

    enum Refusal: Error, Equatable, Sendable {
        /// The source is already gone — nothing to do, and not an error.
        case originalMissing
        /// The processed result isn't on disk (or is empty), so the source is
        /// still the only copy of this audio.
        case outputNotUsable
        /// Source and result are the same file. Trashing would destroy the output.
        case outputIsOriginal
        /// The volume refused the move — network shares and some external disks
        /// have no Trash.
        case trashFailed(String)
    }

    /// Trashes `original`, but only once `output` is proven to exist and be non-empty.
    ///
    /// Succeeds with where the Trash put the source, when the volume says, so
    /// the source can still be played beside its output. Every refusal leaves
    /// the source untouched; callers report them rather than treating them as
    /// processing failures, since the audio itself came out fine.
    static func trash(
        original: URL,
        output: URL,
        fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) },
        fileSize: (URL) -> Int = { url in
            (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)??.intValue ?? 0
        },
        trashItem: (URL) throws -> URL? = { url in
            var resulting: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
            return resulting as URL?
        }
    ) -> Result<URL?, Refusal> {
        guard fileExists(original) else { return .failure(.originalMissing) }

        // Symlinks and /tmp-style aliases mean two different-looking URLs can name
        // one file, and so do two that differ only in case; compare resolved
        // paths, without case, before destroying anything.
        let originalKey = ClipHackFilename.fileKey(original.resolvingSymlinksInPath())
        let outputKey = ClipHackFilename.fileKey(output.resolvingSymlinksInPath())
        guard originalKey != outputKey else { return .failure(.outputIsOriginal) }

        guard fileExists(output), fileSize(output) > 0 else { return .failure(.outputNotUsable) }

        do {
            return .success(try trashItem(original))
        } catch {
            return .failure(.trashFailed(error.localizedDescription))
        }
    }
}
