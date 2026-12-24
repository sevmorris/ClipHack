import Foundation

struct JobInput: Sendable {
    let id: UUID
    let url: URL
    /// This clip's channel handling. nil ⇒ use the batch settings.
    let channelMode: ClipChannelMode?

    init(id: UUID, url: URL, channelMode: ClipChannelMode? = nil) {
        self.id = id
        self.url = url
        self.channelMode = channelMode
    }
}

actor AudioProcessor {
    let settings: ClipHackSettings
    let onFileStarted: (@Sendable (UUID) -> Void)?

    /// `ClipHackFilename.fileKey` of each output this batch has claimed, not its
    /// path: names that differ only in case would otherwise both be handed out
    /// for one file, and two jobs would write it at once.
    private var reservedOutputs: Set<String> = []

    init(
        settings: ClipHackSettings,
        onFileStarted: (@Sendable (UUID) -> Void)? = nil
    ) {
        self.settings = settings
        self.onFileStarted = onFileStarted
    }

    private enum JobOutcome: Sendable {
        case success(JobResult)
        case failure(ClipHackJobFailure)
        case cancelled
    }

    func run(inputs: [JobInput]) async throws -> ClipHackBatchRunResult {
        guard !inputs.isEmpty else {
            return ClipHackBatchRunResult(successes: [], failures: [])
        }

        reservedOutputs.removeAll(keepingCapacity: true)

        let tools = try await FFmpegManager.shared.ensureTools()
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let maxConcurrent = max(2, cores - 1)

        return try await withThrowingTaskGroup(of: JobOutcome.self) { group in
            var successes: [JobResult] = []
            var failures: [ClipHackJobFailure] = []
            var index = 0

            func addNext() {
                guard index < inputs.count else { return }
                let input = inputs[index]
                index += 1
                group.addTask {
                    do {
                        try Task.checkCancellation()
                        self.onFileStarted?(input.id)
                        let result = try await self.processOne(input, tools: tools)
                        return .success(result)
                    } catch is CancellationError {
                        return .cancelled
                    } catch {
                        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                        return .failure(ClipHackJobFailure(id: input.id, message: message))
                    }
                }
            }

            for _ in 0..<min(maxConcurrent, inputs.count) {
                addNext()
            }

            for try await outcome in group {
                switch outcome {
                case .success(let result):
                    successes.append(result)
                case .failure(let failure):
                    failures.append(failure)
                case .cancelled:
                    group.cancelAll()
                    throw CancellationError()
                }
                addNext()
            }

            return ClipHackBatchRunResult(successes: successes, failures: failures)
        }
    }

    private func processOne(_ job: JobInput, tools: FFmpegManager.Paths) async throws -> JobResult {
        let input = job.url
        let id = job.id
        // Channel handling is the one setting a clip may override, because it
        // is a property of the recording rather than of the batch. Everything
        // else — rate, ceiling, filters — stays batch-wide.
        let (stereoOutput, monoChannel) = ClipChannelMode.resolve(
            job.channelMode,
            settings: settings
        )

        let fm = FileManager.default
        guard fm.fileExists(atPath: input.path) else {
            throw ProcessingError.invalidInput
        }

        if let failure = try await AudioStreamProbe.probe(ffprobe: tools.ffprobe, url: input).failure {
            throw failure
        }

        let sr = settings.sampleRate.rawValue
        let rateTag = sr == 44100 ? "44k" : "48k"
        let stem = input.deletingPathExtension().lastPathComponent
        let limitTag = ClipHackFilename.formatDbTag(settings.limitDb)
        let normTag = settings.loudnormEnabled ? "norm-" : ""
        let outDir = OutputDirectory.clipHackOutputDirectory(for: input, settings: settings)
        let (finalURL, outName) = allocateOutput(
            stem: stem,
            rateTag: rateTag,
            normTag: normTag,
            limitTag: limitTag,
            input: input,
            outDir: outDir
        )
        let tmpURL = outDir.appendingPathComponent(".\(outName).tmp")

        let work = try makeTemp(prefix: "cliphack_\(rateTag)_")
        defer { try? fm.removeItem(at: work) }

        let (inputSampleRate, channels) = try await probeStream(exe: tools.ffprobe, url: input)
        let outputChannels = stereoOutput ? max(2, channels) : 1

        // Set by whichever step below comes first, since that one reads the
        // source. The high pass always runs, so one of them does.
        var sourceIssue: SourceIssue?
        var currentURL: URL = input
        if inputSampleRate != sr {
            let midURL = work.appendingPathComponent("\(stem)_\(rateTag).wav")
            sourceIssue = try await runStep(
                from: currentURL, source: input, to: midURL, tools: tools,
                options: ["-af", FFmpegFilters.aresample(to: sr), "-ar", "\(sr)"]
            )
            currentURL = midURL
        }

        try Task.checkCancellation()

        if !stereoOutput && channels > 1 {
            let chanURL = work.appendingPathComponent("\(stem)_ch.wav")
            let pan = monoChannel == .left ? "pan=1c|c0=c0" : "pan=1c|c0=c1"
            sourceIssue = try await runStep(
                from: currentURL, source: input, to: chanURL, tools: tools,
                options: ["-af", pan, "-ar", "\(sr)", "-ac", "1"]
            ) ?? sourceIssue
            currentURL = chanURL
        }

        try Task.checkCancellation()

        let hpURL = work.appendingPathComponent("\(stem)_hp.wav")
        let hpAf = "\(FFmpegFilters.floatInput),highpass=f=\(settings.hpfCutoff.rawValue),\(FFmpegFilters.phaseRotation)"
        sourceIssue = try await runStep(
            from: currentURL, source: input, to: hpURL, tools: tools,
            options: ["-af", hpAf, "-ar", "\(sr)", "-ac", "\(outputChannels)"]
        ) ?? sourceIssue
        currentURL = hpURL

        try Task.checkCancellation()

        switch settings.leveling {
        case .off:
            break
        case .loudSpots:
            currentURL = try await levelLoudSpots(
                hpURL, work: work, stem: stem, tools: tools, sampleRate: sr, channels: outputChannels
            )
            try Task.checkCancellation()
        case .dynamic:
            let dynLevelURL = work.appendingPathComponent("\(stem)_dynleveled.wav")
            let dynFilter = dynamicLevelingFilter(amount: settings.dynamicLevelingAmount)
            // Measured on the high pass's WAV, never on the source: the trim
            // below cuts to this length, and what a raw AAC or an MP3 with no
            // Xing header claims is a guess that can be wrong by half.
            let filter: [String]
            if let duration = try? await getAudioDuration(exe: tools.ffprobe, url: hpURL) {
                filter = ["-filter_complex", mirrorPaddedFilter(duration: duration, leveler: dynFilter)]
            } else {
                filter = ["-af", dynFilter]
            }
            _ = try await runStep(
                from: hpURL, source: input, to: dynLevelURL, tools: tools,
                options: filter + ["-ar", "\(sr)", "-ac", "\(outputChannels)"]
            )
            currentURL = dynLevelURL
            try Task.checkCancellation()
        }

        // `loudnorm` is only the meter here. Its own normalization treats
        // `linear=true` as a request: when the gain would put a peak past the
        // ceiling, or the loudness range is wide, it changes the level from
        // moment to moment instead. So the one gain is applied below, and the
        // limiter takes the peaks.
        var finalFilters: [String] = []
        if settings.loudnormEnabled {
            let log = try await FFmpegRunner.capture(exe: tools.ffmpeg, args: [
                "-nostdin", "-hide_banner",
                "-i", currentURL.path, "-af", "loudnorm=print_format=json",
                "-f", "null", "/dev/null"
            ])
            guard let json = FFmpegRunner.parseLoudnormJSON(from: log) else {
                throw ProcessingError.ffmpegFailed(code: -1, message: "Could not parse loudnorm analysis output")
            }
            // A silent clip, or one under 400 ms, has no loudness and keeps its level.
            if let measured = LoudnessMeasurement(json: json) {
                let gain = settings.loudnormTarget - measured.loudness
                finalFilters.append(FFmpegFilters.gain(dB: gain))
                if measured.truePeak + gain > settings.limitDb {
                    finalFilters.append(FFmpegFilters.oversampledLimiter(dBFS: settings.limitDb, sampleRate: sr))
                }
            }
        }
        finalFilters.append(FFmpegFilters.limiter(dBFS: settings.limitDb))

        try Task.checkCancellation()

        if fm.fileExists(atPath: tmpURL.path) {
            try? fm.removeItem(at: tmpURL)
        }

        try await FFmpegRunner.run(exe: tools.ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-i", currentURL.path, "-af", finalFilters.joined(separator: ","),
            "-map_metadata", "0",
            "-c:a", "pcm_s24le", "-ar", "\(sr)", "-ac", "\(outputChannels)"
        ] + FFmpegFilters.wavMuxerOptions + ["-f", "wav", tmpURL.path])
        guard let attrs = try? fm.attributesOfItem(atPath: tmpURL.path),
              let size = attrs[.size] as? NSNumber,
              size.intValue > 0 else {
            throw ProcessingError.outputMissing
        }

        let resolvedURL = ClipHackFilename.uniqueOutputURL(finalURL, fm: fm)
        try fm.moveItem(at: tmpURL, to: resolvedURL)

        // The same rule as the pan above: a mono output from a source of more
        // than one channel is that one channel.
        let sourceChannel = !stereoOutput && channels > 1 ? (monoChannel == .left ? 0 : 1) : nil
        return JobResult(id: id, input: input, output: resolvedURL, sourceChannel: sourceChannel, sourceIssue: sourceIssue)
    }

    /// Runs one step of the chain, from `input` to a 32-bit float WAV at
    /// `output`. Float, so that a peak past full scale reaches the gain or the
    /// limiter whole instead of being cut off here. Only the output is 24-bit.
    ///
    /// The step whose input is the source itself is the only one whose log can
    /// say the source is damaged, so that one returns what it found, and throws
    /// when it read no audio at all. It also names the first audio stream, the
    /// one the probes read: left to itself FFmpeg may pick another, whose length
    /// would be held to the wrong claim.
    private func runStep(
        from input: URL,
        source: URL,
        to output: URL,
        tools: FFmpegManager.Paths,
        options: [String]
    ) async throws -> SourceIssue? {
        let encode = options + FFmpegFilters.scaledRemix + ["-c:a", "pcm_f32le"]
            + FFmpegFilters.wavMuxerOptions + [output.path]
        guard input == source else {
            try await FFmpegRunner.run(exe: tools.ffmpeg, args: [
                "-nostdin", "-hide_banner", "-loglevel", "error", "-y", "-i", input.path
            ] + encode)
            return nil
        }
        let readLog = try await FFmpegRunner.captureLog(exe: tools.ffmpeg, args:
            ["-nostdin", "-hide_banner"] + FFmpegRunner.readLogFlags
                + ["-y", "-i", input.path, "-map", "0:a:0"] + encode)
        // FFmpeg exits 0 when it finds no audio to decode, and writes a WAV that
        // is only a header. Every later step would carry that through to a
        // success. ffprobe gives such a float WAV a length of one sample, so
        // under a millisecond counts as nothing.
        guard let outputDuration = await FFmpegRunner.audioStreamDuration(ffprobe: tools.ffprobe, url: output),
              outputDuration >= 0.001 else {
            try Task.checkCancellation()
            throw ProcessingError.noAudioRead
        }
        return SourceIssue.assess(
            readLog: readLog,
            sourceDuration: await FFmpegRunner.audioStreamDuration(ffprobe: tools.ffprobe, url: input),
            outputDuration: outputDuration,
            endsEarly: SourceEnd.isCutShort(input)
        )
    }

    /// Runs Loud Spots over `input` and returns the leveled intermediate, or
    /// `input` itself when there is nothing to turn down, or nothing to measure:
    /// a clip shorter than 3 s, or one that holds no speech.
    /// One `ebur128` pass measures the clip; `amultiply` applies the curve from
    /// a 1 kHz control signal that FFmpeg resamples to the audio's rate. Every
    /// channel takes the same gain, so the image holds.
    private func levelLoudSpots(
        _ input: URL, work: URL, stem: String, tools: FFmpegManager.Paths, sampleRate sr: Int, channels: Int
    ) async throws -> URL {
        // Measured on the high pass's WAV, never on the source, whose own claim
        // can be a guess.
        let duration = try await getAudioDuration(exe: tools.ffprobe, url: input)
        let threshold = min(max(settings.loudSpotsThreshold, LoudSpotLeveler.thresholdRange.lowerBound),
                            LoudSpotLeveler.thresholdRange.upperBound)
        let output = try await FFmpegRunner.captureStdout(exe: tools.ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-i", input.path, "-af", LoudSpotLeveler.measureFilter,
            "-f", "null", "/dev/null"
        ])
        try Task.checkCancellation()

        guard let measurement = LoudSpotLeveler.parse(output),
              let curve = LoudSpotLeveler.curve(for: measurement, threshold: threshold),
              !curve.isUnity else { return input }

        let gainURL = work.appendingPathComponent("\(stem)_loudspots_gain.f32")
        try LoudSpotLeveler.f32leData(LoudSpotLeveler.controlSignal(curve, duration: duration))
            .write(to: gainURL)
        let leveledURL = work.appendingPathComponent("\(stem)_loudspots.wav")
        // The one gain, copied to as many channels as the clip has. `C` is a
        // count with no layout: a clip that kept more than two can have any.
        let spread = "pan=\(channels)C|" + (0..<channels).map { "c\($0)=c0" }.joined(separator: "|")
        try await FFmpegRunner.run(exe: tools.ffmpeg, args: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-i", input.path,
            "-f", "f32le", "-ar", "\(LoudSpotLeveler.controlRate)", "-ch_layout", "mono", "-i", gainURL.path,
            "-filter_complex", "[1:a]aresample=\(sr),\(LoudSpotLeveler.unitySnap),\(spread)[gain];[0:a][gain]amultiply",
            "-ar", "\(sr)", "-ac", "\(channels)"
        ] + FFmpegFilters.scaledRemix + ["-c:a", "pcm_f32le"] + FFmpegFilters.wavMuxerOptions + [leveledURL.path])

        // amultiply ends with the shorter input, and the control signal is
        // written a second longer than the audio, so the result should be
        // exactly as long as what went in. Hold it to that.
        let leveledDuration = try await getAudioDuration(exe: tools.ffprobe, url: leveledURL)
        guard abs(leveledDuration - duration) < 0.01 else {
            throw ProcessingError.ffmpegFailed(
                code: -1,
                message: String(format: "Loud Spots wrote %.3f s of a %.3f s clip", leveledDuration, duration)
            )
        }
        return leveledURL
    }

    private func allocateOutput(
        stem: String,
        rateTag: String,
        normTag: String,
        limitTag: String,
        input: URL,
        outDir: URL
    ) -> (url: URL, name: String) {
        let suffix = "\(rateTag)\(normTag)clipped-\(limitTag).wav"
        let baseName = "\(stem)-\(suffix)"
        let baseURL = outDir.appendingPathComponent(baseName)

        if reservedOutputs.insert(ClipHackFilename.fileKey(baseURL)).inserted {
            return (baseURL, baseName)
        }

        let tag = Self.shortPathTag(for: input.path)
        var name = "\(stem)-\(tag)-\(suffix)"
        var url = outDir.appendingPathComponent(name)
        if reservedOutputs.contains(ClipHackFilename.fileKey(url)) {
            name = "\(stem)-\(tag)-\(UUID().uuidString.prefix(4))-\(suffix)"
            url = outDir.appendingPathComponent(name)
        }
        reservedOutputs.insert(ClipHackFilename.fileKey(url))
        return (url, name)
    }

    private nonisolated static func shortPathTag(for path: String) -> String {
        var hash: UInt64 = 5381
        for byte in path.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return String(format: "%06x", hash & 0xFFFFFF)
    }

    private nonisolated func probeStream(exe: String, url: URL) async throws -> (sampleRate: Int, channels: Int) {
        let output = try await FFmpegRunner.captureStdout(exe: exe, args: [
            "-v", "error", "-select_streams", "a:0",
            "-show_entries", "stream=sample_rate,channels",
            "-of", "csv=p=0", url.path
        ])
        let fields = output.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ",")
        guard fields.count >= 2,
              let sampleRate = Int(fields[0]), sampleRate > 0,
              let channels = Int(fields[1]), channels > 0 else {
            throw ProcessingError.ffmpegFailed(code: -1, message: "Could not parse stream metadata")
        }
        return (sampleRate, channels)
    }

    private func makeTemp(prefix: String) throws -> URL {
        let dir = FileManager.cliphackTempDirectory
            .appendingPathComponent(prefix + UUID().uuidString.prefix(8), isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            throw ProcessingError.tempDirectoryFailed
        }
        return dir
    }

    private func dynamicLevelingFilter(amount: Double) -> String {
        let f = Int(500.0 - amount * 350.0)
        let gRaw = Int(31.0 - amount * 16.0)
        let g = gRaw % 2 == 0 ? gRaw - 1 : gRaw
        let m = 2.0 + amount * 4.0
        return "dynaudnorm=f=\(f):g=\(g):p=0.95:m=\(String(format: "%.1f", m))"
    }

    private func mirrorPaddedFilter(duration: Double, leveler: String) -> String {
        let padDur = min(16.0, duration)
        let tailStart = max(0.0, duration - padDur)
        let pad = String(format: "%.6f", padDur)
        let tStart = String(format: "%.6f", tailStart)
        let dur = String(format: "%.6f", duration)
        return "[0:a]asplit=3[h][m][t];" +
               "[h]atrim=duration=\(pad),areverse,asetpts=PTS-STARTPTS[head];" +
               "[m]asetpts=PTS-STARTPTS[body];" +
               "[t]atrim=start=\(tStart),areverse,asetpts=PTS-STARTPTS[tail];" +
               "[head][body][tail]concat=n=3:v=0:a=1," +
               "\(leveler),atrim=start=\(pad):duration=\(dur),asetpts=PTS-STARTPTS"
    }

    private nonisolated func getAudioDuration(exe: String, url: URL) async throws -> Double {
        let output = try await FFmpegRunner.captureStdout(exe: exe, args: [
            "-v", "error",
            "-show_entries", "format=duration",
            "-of", "default=noprint_wrappers=1:nokey=1",
            url.path
        ])
        let str = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let d = Double(str) else {
            throw ProcessingError.ffmpegFailed(code: -1, message: "Could not parse audio duration")
        }
        return d
    }
}
