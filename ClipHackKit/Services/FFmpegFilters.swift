import Foundation

/// Shared FFmpeg `filter` fragments for ClipHack processing chains.
enum FFmpegFilters {

    /// Resample to `rate` Hz. Uses SWResample with a large filter — the bundled static
    /// FFmpeg build does not include the SoXR engine (`resampler=soxr` fails at runtime).
    nonisolated static func aresample(to rate: Int, filterSize: Int = 512) -> String {
        "aresample=\(rate):filter_size=\(filterSize):cutoff=0.97:phase_shift=10"
    }

    /// Goes before the high pass. FFmpeg runs `highpass` and `allpass` in the
    /// clip's own sample format, and for 16-bit and 24-bit audio that is
    /// integer, where a peak the filter lifts past full scale is cut flat for
    /// good. Both filters lift the peaks of a loud, limited mix. 64-bit, because
    /// a 20 Hz high pass in 32-bit float was out by up to −65 dBFS on one.
    /// Resampling needs no such step: FFmpeg already does it in 32-bit float for
    /// integer audio, and 64-bit takes over twice as long for no benefit.
    nonisolated static let floatInput = "aformat=sample_fmts=dblp"

    /// Phase rotation: a 200 Hz allpass.
    nonisolated static let phaseRotation = "allpass=f=200:t=q:w=0.707"

    /// Options for every step that writes float. `-ac` gives a file of N
    /// channels FFmpeg's usual layout for N, so a 3.0, quad or 6.0 source is
    /// remixed. For integer output FFmpeg scales that remix so the sum cannot
    /// pass full scale; for float it leaves the scaling out, and the same clip
    /// comes out 3 to 8 dB louder. This asks for the scaling whatever the format.
    nonisolated static let scaledRemix = ["-rematrix_maxval", "1.0"]

    /// Muxer options for every WAV ClipHack writes. A plain WAV's sizes are
    /// 32-bit, so past 4 GB (about 4 h 8 min of 24-bit stereo at 48 kHz) FFmpeg
    /// writes a wrong one, warns and still exits 0, and Apple's readers stop
    /// early. `auto` writes RF64 past that size and a plain WAV below it.
    nonisolated static let wavMuxerOptions = ["-rf64", "auto"]

    /// Final export resample with triangular high-pass dither when encoding 24-bit PCM.
    nonisolated static func aresampleWithDither(to rate: Int) -> String {
        "aresample=\(rate):filter_size=512:cutoff=0.97:phase_shift=10:dither_method=triangular_hp"
    }

    /// One gain for the whole clip, in 64-bit float.
    nonisolated static func gain(dB: Double) -> String {
        "volume=\(String(format: "%.6f", dB))dB:precision=double"
    }

    /// The limiter every clip ends with, at the output's own rate. No sample
    /// leaves it over the ceiling, so it goes last. `latency=1` takes its
    /// look-ahead back off, so the clip keeps its timing.
    nonisolated static func limiter(dBFS: Double) -> String {
        "alimiter=limit=\(limiterCeilingAmplitude(dBFS: dBFS)):attack=5:release=50:level=disabled:latency=1"
    }

    /// The same limiter at four times the rate, where it sees the peaks between
    /// samples. It goes before `limiter` when Loudness Norm's gain would put a
    /// peak past the ceiling: alone, `limiter` cuts sharp transients so square
    /// that their true peaks land up to 4 dB over. It is left out when no peak
    /// gets there. The resample back down lifts some samples again, so it can't
    /// replace `limiter`. A filter of 128 is four times as fast as 512, and
    /// differs only above 20 kHz.
    nonisolated static func oversampledLimiter(dBFS: Double, sampleRate: Int) -> String {
        [aresample(to: sampleRate * 4, filterSize: 128), limiter(dBFS: dBFS), aresample(to: sampleRate, filterSize: 128)]
            .joined(separator: ",")
    }

    /// Linear amplitude for `alimiter=limit=N` from a dBFS ceiling.
    nonisolated static func limiterCeilingAmplitude(dBFS: Double) -> String {
        String(format: "%.6f", pow(10.0, dBFS / 20.0))
    }
}
