import Foundation
import AVFoundation

enum AudioAnalyzer {
    static func info(url: URL) async throws -> FileInfo {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let info = try gatherInfo(url: url)
                    continuation.resume(returning: info)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func gatherInfo(url: URL) throws -> FileInfo {
        let file = try AlignedAudioFile(forReading: url)
        let fmt = file.fileFormat
        let sr = fmt.sampleRate
        let dur = sr > 0 ? Double(file.length) / sr : 0
        let bitDepth = fmt.settings[AVLinearPCMBitDepthKey] as? Int
        let ext = url.pathExtension.uppercased()

        var bitRate: Double? = nil
        if let sz = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64),
           dur > 0 {
            bitRate = Double(sz * 8) / dur
        }

        return FileInfo(
            format: ext.isEmpty ? "Audio" : ext,
            sampleRate: sr,
            channelCount: Int(fmt.channelCount),
            bitDepth: bitDepth,
            duration: dur,
            bitRate: bitRate
        )
    }

    static func analyze(url: URL) async throws -> AudioStats {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let stats = try performAnalysis(url: url)
                    continuation.resume(returning: stats)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func performAnalysis(url: URL) throws -> AudioStats {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ProcessingError.analysisError("File does not exist")
        }

        // On FFmpeg's timeline, as every output is made and as ebur128 and
        // loudnorm measure: for an MP3 or MP2, Core Audio's decode can start
        // a few hundred samples off it, which moves where the blocks fall.
        let file: AlignedAudioFile
        do {
            file = try AlignedAudioFile(forReading: url)
        } catch {
            throw ProcessingError.analysisError("Could not open audio file: \(error.localizedDescription)")
        }

        let format = file.processingFormat
        let frameCount = Int64(file.length)

        guard frameCount > 0 else {
            throw ProcessingError.analysisError("Audio file is empty")
        }

        let chunkSize: AVAudioFrameCount = 32768
        let channels = Int(format.channelCount)
        let sr = format.sampleRate

        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkSize) else {
            throw ProcessingError.analysisError("Could not create audio buffer")
        }

        // ITU-R BS.1770 K-weighting filter coefficients for this sample rate
        let kw = KWeightCoeffs(sampleRate: sr)

        // Per-channel biquad state (transposed direct form II)
        var preW1 = [Double](repeating: 0, count: channels)
        var preW2 = [Double](repeating: 0, count: channels)
        var hpW1  = [Double](repeating: 0, count: channels)
        var hpW2  = [Double](repeating: 0, count: channels)

        // LUFS: BS.1770's gating blocks, 400 ms long and one every 100 ms
        // (see `GatingBlocks`), from each channel's K-weighted energy summed
        // over 100 ms steps. Each channel's own blocks, for its loudness
        // alone, are kept only when there are two or more to tell apart.
        var gating = GatingBlocks(channels: channels, keepsEachChannel: channels >= 2)
        var stepChannelSumSq = [Double](repeating: 0, count: channels)
        var stepFrames = 0
        var stepsDone = 0
        var nextStepEnd = GatingBlocks.stepEnd(0, sampleRate: sr)
        // The same steps, the channels summed, for the short-term loudness
        // that colours the waveform (see `ShortTermLoudness`).
        var stepEnergies = [Double]()
        var stepFrameCounts = [Int]()

        // Noise floor: non-overlapping 400 ms blocks of the mono mix
        let blockFrames = max(1, Int(sr * 0.4))
        var blockCurrentFrames = 0
        var blockRmsValues = [Double]()

        file.framePosition = 0
        var sumSquares: Double = 0
        var peak: Double = 0
        var totalFrames: Int = 0
        var blockMonoSumSq: Double = 0

        while file.framePosition < frameCount {
            do {
                try file.read(into: buffer)
            } catch {
                if totalFrames > 0 { break }
                throw ProcessingError.analysisError("Error reading audio: \(error.localizedDescription)")
            }

            if buffer.frameLength == 0 { break }

            guard let channelData = buffer.floatChannelData else {
                throw ProcessingError.analysisError("Could not access channel data")
            }

            let frames = Int(buffer.frameLength)
            for frame in 0..<frames {
                var monoSample: Float = 0
                for ch in 0..<channels {
                    let x = Double(channelData[ch][frame])
                    peak = max(peak, abs(x))

                    // Stage 1: pre-filter (biquad, transposed direct form II)
                    let y1 = kw.pre_b0 * x + preW1[ch]
                    preW1[ch] = kw.pre_b1 * x - kw.pre_a1 * y1 + preW2[ch]
                    preW2[ch] = kw.pre_b2 * x - kw.pre_a2 * y1

                    // Stage 2: HP weighting filter
                    let y2 = kw.hp_b0 * y1 + hpW1[ch]
                    hpW1[ch] = kw.hp_b1 * y1 - kw.hp_a1 * y2 + hpW2[ch]
                    hpW2[ch] = kw.hp_b2 * y1 - kw.hp_a2 * y2

                    stepChannelSumSq[ch] += y2 * y2
                    monoSample += Float(x)
                }

                monoSample /= Float(channels)
                let doubleMono = Double(monoSample)
                sumSquares += doubleMono * doubleMono
                blockMonoSumSq += doubleMono * doubleMono

                stepFrames += 1
                if totalFrames + frame + 1 >= nextStepEnd {
                    gating.addStep(stepChannelSumSq, frames: stepFrames)
                    stepEnergies.append(stepChannelSumSq.reduce(0, +))
                    stepFrameCounts.append(stepFrames)
                    for ch in 0..<channels { stepChannelSumSq[ch] = 0 }
                    stepFrames = 0
                    stepsDone += 1
                    nextStepEnd = GatingBlocks.stepEnd(stepsDone, sampleRate: sr)
                }

                blockCurrentFrames += 1
                if blockCurrentFrames >= blockFrames {
                    let blockRms = sqrt(blockMonoSumSq / Double(blockCurrentFrames))
                    blockRmsValues.append(blockRms)

                    blockMonoSumSq = 0
                    blockCurrentFrames = 0
                }
            }
            totalFrames += frames
        }

        // Flush the partial last noise-floor block. Loudness has no such
        // flush: a step cut short by the end of the file is never a block's.
        if blockCurrentFrames > 0 {
            let blockRms = sqrt(blockMonoSumSq / Double(blockCurrentFrames))
            blockRmsValues.append(blockRms)
        }

        guard totalFrames > 0 else {
            throw ProcessingError.analysisError("No frames to process")
        }

        let rms = sqrt(sumSquares / Double(totalFrames))
        let rmsDb = 20 * log10(max(rms, 1e-12))
        let peakDb = 20 * log10(max(peak, 1e-12))
        let crestDb = peakDb - rmsDb
        let lufs = computeGatedLUFS(blockMeanSqs: gating.energies)

        // Noise floor: 10th percentile of per-block RMS (quietest blocks ≈ room tone / noise)
        let noiseFloor: Double?
        if blockRmsValues.count >= 5 {
            let sorted = blockRmsValues.sorted()
            let p10Index = max(0, Int(Double(sorted.count) * 0.1))
            noiseFloor = 20 * log10(max(sorted[p10Index], 1e-12))
        } else {
            noiseFloor = nil
        }

        let bucketFrames = max(1, totalFrames / ShortTermLoudness.bucketTarget)
        let loudness = ShortTermLoudness.map(
            series: ShortTermLoudness.series(stepEnergies: stepEnergies, stepFrames: stepFrameCounts),
            bucketFrames: bucketFrames,
            bucketCount: (totalFrames + bucketFrames - 1) / bucketFrames,
            sampleRate: sr,
            integrated: lufs
        )

        return AudioStats(
            rms: rmsDb,
            peak: peakDb,
            crest: crestDb,
            lufs: lufs,
            noiseFloor: noiseFloor,
            channelLUFS: gating.channelEnergies.isEmpty
                ? nil
                : gating.channelEnergies.map { computeGatedLUFS(blockMeanSqs: $0) },
            loudness: loudness
        )
    }

    /// One block's loudness energy: the channels' K-weighted mean squares
    /// summed, as ITU-R BS.1770 combines them, so a stereo file reads what
    /// FFmpeg's `ebur128` and other BS.1770 meters show, and 3.01 dB above
    /// either of two identical channels alone. Every channel is weighted 1.0:
    /// BS.1770 gives L, R and C 1.0, but the surrounds 1.41 and the LFE 0,
    /// which ClipHack does not tell apart, so a file of more than two
    /// channels can read slightly off.
    nonisolated static func summedMeanSquare(_ channelSumSquares: [Double], frames: Int) -> Double {
        guard frames > 0 else { return 0 }
        return channelSumSquares.reduce(0, +) / Double(frames)
    }

    /// Applies ITU-R BS.1770 absolute + relative gating to block mean-squares.
    private static func computeGatedLUFS(blockMeanSqs: [Double]) -> Double {
        guard !blockMeanSqs.isEmpty else { return -144.0 }

        let absThreshold = pow(10.0, (-70.0 + 0.691) / 10.0)
        let absoluteGated = blockMeanSqs.filter { $0 > absThreshold }
        guard !absoluteGated.isEmpty else { return -70.0 }

        let ungatedMean = absoluteGated.reduce(0, +) / Double(absoluteGated.count)
        let ungatedLUFS = -0.691 + 10 * log10(max(ungatedMean, 1e-10))

        let relThreshold = pow(10.0, (ungatedLUFS - 10.0 + 0.691) / 10.0)
        let relativeGated = absoluteGated.filter { $0 > relThreshold }
        guard !relativeGated.isEmpty else { return ungatedLUFS }

        let gatedMean = relativeGated.reduce(0, +) / Double(relativeGated.count)
        return -0.691 + 10 * log10(max(gatedMean, 1e-10))
    }
}

/// ITU-R BS.1770's gating blocks for integrated loudness: 400 ms long, one
/// starting every 100 ms, so each overlaps the one before by three quarters.
/// The analyzer hands in each channel's K-weighted sum of squares over every
/// 100 ms step, and from the fourth step on each step completes a block: the
/// mean square over the last four. Only whole blocks count, as in BS.1770 and
/// FFmpeg's `ebur128`, so material shorter than 400 ms has none, and the
/// stretch after the last whole step adds nothing.
nonisolated struct GatingBlocks {
    static let stepsPerBlock = 4

    /// The frame count at the end of step `index` (from 0): every tenth of a
    /// second, rounded, so steps at a rate that does not divide by ten, such
    /// as 11025 Hz, still average 100 ms.
    static func stepEnd(_ index: Int, sampleRate: Double) -> Int {
        max(index + 1, Int((Double(index + 1) * sampleRate / 10).rounded()))
    }

    /// Each block's energy, the channels' mean squares summed
    /// (`AudioAnalyzer.summedMeanSquare`), in order.
    private(set) var energies: [Double] = []
    /// Each channel's own block energies; empty unless kept.
    private(set) var channelEnergies: [[Double]]

    private let channels: Int
    private var recentSums: [[Double]]
    private var recentFrames: [Int]
    private var stepCount = 0

    init(channels: Int, keepsEachChannel: Bool) {
        self.channels = channels
        channelEnergies = [[Double]](repeating: [], count: keepsEachChannel ? channels : 0)
        recentSums = [[Double]](repeating: [Double](repeating: 0, count: channels), count: Self.stepsPerBlock)
        recentFrames = [Int](repeating: 0, count: Self.stepsPerBlock)
    }

    /// Adds one step: each channel's sum of squares over its `frames`.
    mutating func addStep(_ channelSumSquares: [Double], frames: Int) {
        let slot = stepCount % Self.stepsPerBlock
        recentSums[slot] = channelSumSquares
        recentFrames[slot] = frames
        stepCount += 1
        guard stepCount >= Self.stepsPerBlock else { return }

        let blockFrames = recentFrames.reduce(0, +)
        var blockSums = [Double](repeating: 0, count: channels)
        for step in recentSums {
            for ch in 0..<channels { blockSums[ch] += step[ch] }
        }
        energies.append(AudioAnalyzer.summedMeanSquare(blockSums, frames: blockFrames))
        for ch in channelEnergies.indices {
            channelEnergies[ch].append(blockFrames > 0 ? blockSums[ch] / Double(blockFrames) : 0)
        }
    }
}

/// ITU-R BS.1770 K-weighting biquad filter coefficients, computed for any sample rate.
private struct KWeightCoeffs {
    let pre_b0, pre_b1, pre_b2, pre_a1, pre_a2: Double
    let hp_b0, hp_b1, hp_b2, hp_a1, hp_a2: Double

    init(sampleRate: Double) {
        let sqrt2 = 2.0.squareRoot()

        // Stage 1: psychoacoustic high-shelf pre-filter
        let db: Double = 3.999843853973347
        let f0: Double = 1681.974450955533
        let Ks = tan(Double.pi * f0 / sampleRate)
        let Kssq = Ks * Ks
        let Vh = pow(10.0, db / 20.0)
        let Vb = pow(Vh, 0.4996667741545416)
        let d1 = 1 + sqrt2 * Ks + Kssq
        pre_b0 = (Vh + Vb * sqrt2 * Ks + Kssq) / d1
        pre_b1 = 2 * (Kssq - Vh) / d1
        pre_b2 = (Vh - Vb * sqrt2 * Ks + Kssq) / d1
        pre_a1 = 2 * (Kssq - 1) / d1
        pre_a2 = (1 - sqrt2 * Ks + Kssq) / d1

        // Stage 2: RLB high-pass weighting filter. Its numerator is 1, -2, 1,
        // as in BS.1770's own coefficients and in libebur128 (FFmpeg's
        // `ebur128`), not divided by d2 as the denominator is. That leaves
        // the filter about 0.04 dB above unity in its passband, and BS.1770's
        // -0.691 offset is calibrated with that gain in: dividing the
        // numerator too read everything 0.04 LU low.
        let f0h: Double = 38.13547087602444
        let Q:   Double = 0.5003270373253953
        let Kh   = tan(Double.pi * f0h / sampleRate)
        let Khsq = Kh * Kh
        let d2 = 1 + Kh / Q + Khsq
        hp_b0 =  1.0
        hp_b1 = -2.0
        hp_b2 =  1.0
        hp_a1 = 2 * (Khsq - 1) / d2
        hp_a2 = (1 - Kh / Q + Khsq) / d2
    }
}
