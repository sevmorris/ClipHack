import Foundation

/// Shared FFmpeg `filter` fragments for ClipHack processing chains.
enum FFmpegFilters {

    /// Resample to `rate` Hz. Uses SWResample with a large filter — the bundled static
    /// FFmpeg build does not include the SoXR engine (`resampler=soxr` fails at runtime).
    nonisolated static func aresample(to rate: Int) -> String {
        "aresample=\(rate):filter_size=512:cutoff=0.97:phase_shift=10"
    }

    /// Muxer options for every WAV ClipHack writes. A plain WAV's sizes are
    /// 32-bit, so past 4 GB (about 4 h 8 min of 24-bit stereo at 48 kHz) FFmpeg
    /// writes a wrong one, warns and still exits 0, and Apple's readers stop
    /// early. `auto` writes RF64 past that size and a plain WAV below it.
    nonisolated static let wavMuxerOptions = ["-rf64", "auto"]

    /// Final export resample with triangular high-pass dither when encoding 24-bit PCM.
    nonisolated static func aresampleWithDither(to rate: Int) -> String {
        "aresample=\(rate):filter_size=512:cutoff=0.97:phase_shift=10:dither_method=triangular_hp"
    }

    /// Linear amplitude for `alimiter=limit=N` from a dBFS ceiling.
    nonisolated static func limiterCeilingAmplitude(dBFS: Double) -> String {
        String(format: "%.6f", pow(10.0, dBFS / 20.0))
    }
}
