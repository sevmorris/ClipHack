import SwiftUI

/// Semantic colours, after WaxOn/WaxOff's tokens, so the palette lives in one
/// place. ClipHack's accent is the blue its waveform and OUTPUT tag have always
/// been drawn in, not the system accent: the app's asset catalog leaves
/// AccentColor empty, which would make the signal chain and the playback
/// controls whatever colour the Mac is set to.
extension Color {
    /// Controls, highlights, the signal chain's active stages and the playhead's
    /// box in the overview.
    static let brandAccent = Color.blue

    /// Metering caution: peak ≥ −3 dBFS, noise floor > −50 dBFS.
    static let meterWarning = Color.orange

    /// Metering danger: peak ≥ 0 dBFS, noise floor > −40 dBFS.
    static let meterCritical = Color.red
}

/// The type scale, after WaxOn/WaxOff's, in one place.
enum AppFont {
    /// ALL-CAPS section and control labels: SAMPLE RATE, HIGH PASS.
    static let sectionLabel = Font.system(size: 11, weight: .semibold)
    /// Values and inline control text.
    static let value = Font.system(size: 13)
    /// Monospaced readouts, so digits do not shift as values change.
    static let valueMono = Font.system(size: 13).monospaced()
    /// Numeric readouts in the stats strip.
    static let statValue = Font.system(size: 13, weight: .medium).monospaced()
    /// Explanatory text under a control.
    static let help = Font.system(size: 12)
    /// Captions in the signal chain, where a cell is narrow.
    static let caption = Font.system(size: 11)
}

/// A time as m:ss, or h:mm:ss past an hour.
nonisolated enum ClockTime {
    static func string(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
    }
}
