import SwiftUI

/// ClipHack's processing stages, left to right in the order `AudioProcessor`
/// runs them: the high-pass and its phase rotation, dynamic leveling, loudness
/// normalization, the limiter, and the file it writes. Resampling and taking
/// one channel come first in the processor, and are set with the output in
/// the settings panel, which the Output card reports.
struct ClipHackControlBar: View {
    @Bindable var viewModel: ContentViewModel

    private var settings: ClipHackSettings { viewModel.settings }

    var body: some View {
        SignalChainBar {
            SignalChainStage(isActive: true) {
                SignalChainPickerCell(
                    label: "HIGH\nPASS",
                    options: [
                        (title: "DC", value: ClipHackSettings.HPFCutoff.dcBlock),
                        (title: "40", value: .lowCut),
                        (title: "80", value: .standard),
                    ],
                    selection: $viewModel.settings.hpfCutoff,
                    caption: highPassCaption,
                    help: "DC Block removes offset only · 40 Hz removes subsonic rumble · 80 Hz is the voice standard. Every setting is followed by a 200 Hz phase rotation, which recovers headroom on asymmetric voice waveforms."
                )
            }

            SignalFlowArrow()

            SignalChainStage(isActive: settings.dynamicLevelingEnabled) {
                SignalChainSwitchCell(
                    label: "DYNAMIC\nLEVELING",
                    caption: "Lifts quiet voices, tames loud ones",
                    help: "Bidirectional dynaudnorm: lifts quiet voices and tames loud ones. Audition the output before editing.",
                    isOn: $viewModel.settings.dynamicLevelingEnabled
                )
                SignalChainKnobCell(
                    label: "STRENGTH",
                    valueLabel: Self.strengthLabel(settings.dynamicLevelingAmount),
                    value: $viewModel.settings.dynamicLevelingAmount,
                    step: 0.125,
                    enabled: settings.dynamicLevelingEnabled,
                    help: "Max gain: Gentle +6 dB · Aggressive +15 dB. Audition the output before editing."
                )
            }

            SignalFlowArrow()

            SignalChainStage(isActive: settings.loudnormEnabled) {
                SignalChainSwitchCell(
                    label: "LOUDNESS\nNORM",
                    caption: "Two-pass EBU R128",
                    help: "Two-pass EBU R128 normalization to a target loudness. One fixed gain when that keeps true peaks under the ceiling; dynamic normalization when it would not.",
                    isOn: $viewModel.settings.loudnormEnabled
                )
                SignalChainKnobCell(
                    label: "TARGET",
                    valueLabel: String(format: "%.0f LUFS", settings.loudnormTarget),
                    value: Binding(
                        get: { Self.fraction(settings.loudnormTarget, in: Self.targetRange) },
                        set: { viewModel.settings.loudnormTarget = Self.value(at: $0, in: Self.targetRange) }
                    ),
                    step: 1 / (Self.targetRange.upperBound - Self.targetRange.lowerBound),
                    enabled: settings.loudnormEnabled,
                    help: "Loudness target in LUFS, from −35 to −14."
                )
            }

            SignalFlowArrow()

            SignalChainStage(isActive: true) {
                SignalChainKnobCell(
                    label: "LIMITER",
                    valueLabel: String(format: "%.0f dB", settings.limitDb),
                    caption: "Peak ceiling",
                    value: Binding(
                        get: { Self.fraction(settings.limitDb, in: Self.ceilingRange) },
                        set: { viewModel.settings.limitDb = Self.value(at: $0, in: Self.ceilingRange) }
                    ),
                    step: 1 / (Self.ceilingRange.upperBound - Self.ceilingRange.lowerBound),
                    help: "Brick-wall limiter ceiling, from −6 to −1 dB, applied to sample peaks. Always on: it sets the maximum output level."
                )
            }

            SignalFlowArrow()

            SignalChainStage(isActive: true) {
                SignalChainSummaryCell(
                    label: "OUTPUT",
                    rows: outputRows,
                    caption: "Rate and channels in the panel",
                    help: "Every clip is written as a 24-bit WAV. The sample rate and channels are set in the settings panel; a clip's own Output Channels, from the file list's context menu, win over the panel's."
                )
            }
        }
    }

    // MARK: - Wording

    static let targetRange: ClosedRange<Double> = -35 ... -14
    static let ceilingRange: ClosedRange<Double> = -6 ... -1

    /// A value's place in `range`, from 0 to 1, for a knob.
    static func fraction(_ value: Double, in range: ClosedRange<Double>) -> Double {
        let span = range.upperBound - range.lowerBound
        return min(max((value - range.lowerBound) / span, 0), 1)
    }

    /// The whole number in `range` at a knob's `fraction`.
    static func value(at fraction: Double, in range: ClosedRange<Double>) -> Double {
        let span = range.upperBound - range.lowerBound
        return min(max((range.lowerBound + fraction * span).rounded(), range.lowerBound), range.upperBound)
    }

    static func strengthLabel(_ amount: Double) -> String {
        switch amount {
        case ..<0.25: return "Gentle"
        case ..<0.5:  return "Low"
        case ..<0.75: return "Medium"
        case ..<0.9:  return "High"
        default:      return "Aggressive"
        }
    }

    private var highPassCaption: String {
        switch settings.hpfCutoff {
        case .dcBlock:  return "Offset only, then 200 Hz phase"
        case .lowCut:   return "Rumble, then 200 Hz phase"
        case .standard: return "Voice, then 200 Hz phase"
        }
    }

    private var outputRows: [SignalChainSummaryCell.Row] {
        let rate = settings.sampleRate == .s44100 ? "44.1 kHz" : "48 kHz"
        let channels = settings.stereoOutput
            ? "Stereo"
            : (settings.channel == .left ? "Mono, left" : "Mono, right")
        return [
            .init(name: "WAV", detail: "24-bit · " + rate),
            .init(name: "CH", detail: channels),
        ]
    }
}
