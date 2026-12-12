import Foundation

/// Short-term loudness laid over the waveform: one value per waveform bucket,
/// which `WaveformView` paints as a colour relative to the file's integrated
/// loudness, so the loudest stretches of a clip stand out at a glance.
nonisolated struct LoudnessMap: Sendable, Equatable {
    /// Short-term loudness (LUFS, 3 s window) for each bucket: the loudest
    /// window centred in that bucket, so the hottest bucket is the stretch
    /// `loudestStart` begins.
    let shortTerm: [Float]
    /// The file's integrated loudness (LUFS), which the colours are relative to.
    let integrated: Float
    /// Seconds each bucket spans.
    let bucketSeconds: Double
    /// Where the loudest 3 s window starts, in seconds.
    let loudestStart: TimeInterval

    /// Short-term loudness of a bucket relative to the integrated loudness, in LU.
    func relative(_ bucket: Int) -> Float {
        shortTerm[bucket] - integrated
    }

    /// The bucket holding the loudest window's centre, where the ▼ points.
    /// The earliest wins a tie.
    var hottestBucket: Int? {
        guard var best = shortTerm.indices.first else { return nil }
        for i in shortTerm.indices where shortTerm[i] > shortTerm[best] { best = i }
        return best
    }
}

/// EBU Tech 3341 short-term loudness, a 3 s window stepped every 100 ms, built
/// from the K-weighted energy of the same steps the analyzer makes
/// `GatingBlocks` from.
nonisolated enum ShortTermLoudness {
    /// 3 s of 100 ms steps.
    static let windowSteps = 30
    /// About as many buckets as the waveform's overview has, which is finer
    /// than a 3 s window can change in anything up to 25 minutes long.
    static let bucketTarget = 500

    /// One loudness value (LUFS) per full 3 s window; window `i` starts at
    /// step `i`. `stepEnergies` are Σ over channels of the K-weighted sum of
    /// squares in each step, and `stepFrames` how many frames each one holds,
    /// which varies by one at a rate that does not divide by ten. A file
    /// shorter than one window has no short-term loudness and returns an
    /// empty array.
    static func series(stepEnergies: [Double], stepFrames: [Int]) -> [Double] {
        guard stepEnergies.count >= windowSteps, stepFrames.count == stepEnergies.count else { return [] }
        var result: [Double] = []
        result.reserveCapacity(stepEnergies.count - windowSteps + 1)
        var sum = stepEnergies[0..<windowSteps].reduce(0, +)
        var frames = stepFrames[0..<windowSteps].reduce(0, +)
        for start in 0...(stepEnergies.count - windowSteps) {
            if start > 0 {
                // Sliding sum; clamp at 0 so rounding can't push a silent
                // window below zero energy.
                sum = max(0, sum - stepEnergies[start - 1] + stepEnergies[start + windowSteps - 1])
                frames += stepFrames[start + windowSteps - 1] - stepFrames[start - 1]
            }
            result.append(-0.691 + 10 * log10(max(sum / Double(max(1, frames)), 1e-12)))
        }
        return result
    }

    /// Lays a short-term series over a file's buckets. Each bucket takes the
    /// loudest window whose centre falls inside it; a bucket no centre
    /// reaches (a short file's narrow buckets, or the first and last 1.5 s)
    /// takes the window centred nearest it. Returns nil when there is nothing
    /// to colour against: no full window, or no gated integrated loudness.
    static func map(
        series: [Double],
        bucketFrames: Int,
        bucketCount: Int,
        sampleRate: Double,
        integrated: Double
    ) -> LoudnessMap? {
        // −70 and −144 are the analyzer's "nothing passed the gate" sentinels.
        guard !series.isEmpty, bucketFrames > 0, bucketCount > 0,
              sampleRate > 0, integrated > -70 else { return nil }

        let stepFrames = sampleRate / 10
        let centreOffset = Double(windowSteps) * stepFrames / 2
        var buckets = [Double](repeating: -.infinity, count: bucketCount)
        var loudest = 0
        for (i, lufs) in series.enumerated() {
            let centre = Int((Double(i) * stepFrames + centreOffset).rounded())
            let b = min(bucketCount - 1, centre / bucketFrames)
            buckets[b] = max(buckets[b], lufs)
            if lufs > series[loudest] { loudest = i }
        }
        for b in buckets.indices where buckets[b] == -.infinity {
            let bucketCentre = (Double(b) + 0.5) * Double(bucketFrames)
            let nearest = ((bucketCentre - centreOffset) / stepFrames).rounded()
            buckets[b] = series[min(series.count - 1, max(0, Int(nearest)))]
        }

        return LoudnessMap(
            shortTerm: buckets.map { Float($0) },
            integrated: Float(integrated),
            bucketSeconds: Double(bucketFrames) / sampleRate,
            loudestStart: Double(loudest) / 10
        )
    }
}
