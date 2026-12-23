import Foundation

/// Making the marked cut on a processed clip.
///
/// The cut replaces the processed file under its own name, which is what the
/// show's clip skill expects to find. It is never made without an uncut copy in
/// `orig` to go back to, and the new file is written and measured beside the
/// old one before it takes its place.
extension ContentViewModel {
    private struct Refusal: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    /// What the detail pane shows of an output, measured before the file is
    /// put in place, so the row never shows one file's figures with another's.
    private struct Measured {
        let info: FileInfo
        let waveform: WaveformData
        let stats: AudioStats?

        init(_ url: URL) async throws {
            async let info = AudioAnalyzer.info(url: url)
            async let waveform = WaveformGenerator.generate(url: url)
            async let stats = try? AudioAnalyzer.analyze(url: url)
            self.info = try await info
            self.waveform = try await waveform
            self.stats = await stats
        }
    }

    /// Whether the marks and the cut buttons apply to what is on show. The
    /// source keeps its full length after a cut, so nothing lines up on it.
    func canMarkCut(_ file: FileItem) -> Bool {
        guard file.outputURL != nil, file.outputFileInfo != nil else { return false }
        return file.outputCut == nil || !file.showingSource
    }

    func startSavingCut(_ id: UUID) { Task { await saveCut(id) } }
    func startSavingNewClip(_ id: UUID) { Task { await saveCutAsNewClip(id) } }
    func startUndoingCut(_ id: UUID) { Task { await undoCut(id) } }

    /// Replaces the processed clip with the marked part of it.
    func saveCut(_ id: UUID) async {
        guard let range = cuts.range(id) else { return }
        await edit(id, failureTitle: "Cut Not Saved") { file, output, info in
            let uncut: URL
            if let copy = file.uncutURL, FileManager.default.fileExists(atPath: copy.path) {
                uncut = copy
            } else if file.outputCut == nil {
                uncut = try ProcessedBackup.copy(output)
                self.update(id) { $0.uncutURL = uncut }
            } else {
                throw Refusal("The uncut copy of this clip is no longer in \(ProcessedBackup.folderName), so another cut could not be undone.")
            }

            let temporary = Self.temporaryURL(beside: output)
            defer { try? FileManager.default.removeItem(at: temporary) }
            try await ClipTrimmer.trim(output, to: range, output: temporary)
            let measured = try await Measured(temporary)
            _ = try FileManager.default.replaceItemAt(output, withItemAt: temporary)
            self.update(id) {
                $0.outputCut = Self.outputCut(range, of: $0, info: info)
                Self.show(measured, in: &$0)
            }
            self.cuts.clear(id)
        }
    }

    /// Writes the marked part to a file of its own and lists it below the clip,
    /// which stays as it is. The new clip gets an uncut copy too, so it can be
    /// undone and filed like any other.
    func saveCutAsNewClip(_ id: UUID) async {
        guard let range = cuts.range(id) else { return }
        await edit(id, failureTitle: "New Clip Not Saved") { file, output, info in
            // Uncut audio for the new clip's copy: the clip itself until it is cut.
            let uncut = file.outputCut == nil ? output : file.uncutURL
            guard let uncut, FileManager.default.fileExists(atPath: uncut.path) else {
                throw Refusal("The uncut copy of this clip is no longer in \(ProcessedBackup.folderName).")
            }
            let made = Self.outputCut(range, of: file, info: info)
            let typed = file.outputCut == nil ? self.cuts.typed(id)?.text : nil
            let label = typed ?? CutTimes.label(made.range, duration: made.uncutDuration)

            let (name, suffix) = ClipHackOutputNaming.split(output.deletingPathExtension().lastPathComponent)
            let stem = ClipCutName.stem(ClipCutName.baseStem(name, cut: file.cut ?? ""), cut: label)
            let folder = output.deletingLastPathComponent()

            let temporary = Self.temporaryURL(beside: output)
            defer { try? FileManager.default.removeItem(at: temporary) }
            try await ClipTrimmer.trim(output, to: range, output: temporary)
            let measured = try await Measured(temporary)
            let target = ClipHackFilename.uniqueOutputURL(
                folder.appendingPathComponent(stem + suffix).appendingPathExtension(output.pathExtension)
            )
            let copy = try ProcessedBackup.copy(uncut, for: target)
            do {
                try FileManager.default.moveItem(at: temporary, to: target)
            } catch {
                try? FileManager.default.removeItem(at: copy)
                throw error
            }

            var clip = FileItem(url: file.url)
            clip.status = .processed(outputURL: target)
            clip.fileInfo = file.fileInfo
            clip.waveform = file.waveform
            clip.analysisStats = file.stats
            clip.originalTrashed = file.originalTrashed
            clip.trashedURL = file.trashedURL
            clip.outputSourceChannel = file.outputSourceChannel
            clip.channelMode = file.channelMode
            clip.isVoicemail = file.isVoicemail
            clip.cut = label
            clip.uncutURL = copy
            clip.outputCut = made
            clip.isNamedByOutput = true
            Self.show(measured, in: &clip)
            let index = self.files.firstIndex { $0.id == id }.map { $0 + 1 } ?? self.files.count
            self.files.insert(clip, at: index)
            self.cuts.clear(id)
        }
    }

    /// Puts the uncut clip back, with the cut marked on it again so that it can
    /// be adjusted.
    func undoCut(_ id: UUID) async {
        await edit(id, failureTitle: "Cut Not Undone") { file, output, _ in
            guard let cut = file.outputCut else { return }
            guard let uncut = file.uncutURL, FileManager.default.fileExists(atPath: uncut.path) else {
                throw Refusal("The uncut copy of this clip is no longer in \(ProcessedBackup.folderName).")
            }
            let temporary = Self.temporaryURL(beside: output)
            defer { try? FileManager.default.removeItem(at: temporary) }
            try FileManager.default.copyItem(at: uncut, to: temporary)
            let measured = try await Measured(temporary)
            _ = try FileManager.default.replaceItemAt(output, withItemAt: temporary)
            self.update(id) {
                $0.outputCut = nil
                Self.show(measured, in: &$0)
            }
            self.cuts.set(cut.range, for: id, duration: measured.info.duration)
        }
    }

    /// Runs one edit of a processed clip at a time, on the file the row
    /// describes: one changed or moved since, in another editor or by the clip
    /// skill, is left alone.
    private func edit(
        _ id: UUID,
        failureTitle: String,
        _ body: (FileItem, URL, FileInfo) async throws -> Void
    ) async {
        guard !savingCuts.contains(id),
              let file = files.first(where: { $0.id == id }),
              let output = file.outputURL, let info = file.outputFileInfo else { return }
        savingCuts.insert(id)
        defer { savingCuts.remove(id) }
        do {
            guard FileManager.default.fileExists(atPath: output.path) else {
                throw Refusal("\(output.lastPathComponent) is no longer where ClipHack saved it.")
            }
            let onDisk = try await AudioAnalyzer.info(url: output)
            guard abs(onDisk.duration - info.duration) < 0.001 else {
                throw Refusal("\(output.lastPathComponent) was changed outside ClipHack, so it was left as it is.")
            }
            try await body(file, output, info)
        } catch {
            alertTitle = failureTitle
            alertMessage = error.localizedDescription
        }
    }

    private func update(_ id: UUID, _ change: (inout FileItem) -> Void) {
        guard let index = files.firstIndex(where: { $0.id == id }) else { return }
        change(&files[index])
    }

    private static func show(_ measured: Measured, in file: inout FileItem) {
        file.outputFileInfo = measured.info
        file.outputWaveform = measured.waveform
        file.outputStats = measured.stats
        file.outputRevision += 1
    }

    /// `range` of the output on the uncut clip's timeline, which is the
    /// source's. A second cut adds to the first.
    private static func outputCut(_ range: CutRange, of file: FileItem, info: FileInfo) -> OutputCut {
        let offset = file.outputCut?.range.start ?? 0
        return OutputCut(
            range: CutRange(start: offset + range.start, end: offset + range.end),
            uncutDuration: file.outputCut?.uncutDuration ?? info.duration,
            uncutLUFS: file.outputCut == nil ? file.outputStats?.lufs : file.outputCut?.uncutLUFS
        )
    }

    /// Hidden, so the clip skill passes over it, and in the same folder, so
    /// putting it in place is a rename.
    private static func temporaryURL(beside output: URL) -> URL {
        output.deletingLastPathComponent().appendingPathComponent(".cliphack-cut-\(UUID().uuidString).wav")
    }
}
