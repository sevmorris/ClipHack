import AppKit
import SwiftUI

/// The row above the waveform: play and pause, the length, and once the clip
/// has been processed, the switch between its source and its output, with
/// Match Loudness beside it. Its keys are `playbackKeys`, on the window's
/// content.
struct PlaybackBar: View {
    let file: FileItem
    let playback: PlaybackController
    let showSource: () -> Void
    let showOutput: () -> Void

    private var isProcessed: Bool { file.outputURL != nil }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                playback.togglePlay()
            } label: {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.bordered)
            .help(playback.isPlaying ? "Pause (Space)" : "Play (Space). Click the waveform to move the playhead.")
            .accessibilityLabel(playback.isPlaying ? "Pause" : "Play")

            Text(ClockTime.string(playback.duration.rounded()))
                .font(AppFont.value)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .help("Length")
                .accessibilityLabel("Length")

            if isProcessed {
                HStack(spacing: 4) {
                    chip("SOURCE", selected: file.showingSource,
                         help: "Show and play the clip as it came in (S)", action: showSource)
                    chip("OUTPUT", selected: !file.showingSource,
                         help: (file.outputURL?.lastPathComponent ?? "The processed clip") + " (S switches with the source)",
                         action: showOutput)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("File shown")
            }

            if let channel = file.outputSourceChannel, isProcessed, file.showingSource {
                Text(channel == 0 ? "Left channel" : channel == 1 ? "Right channel" : "Channel \(channel + 1)")
                    .font(AppFont.help)
                    .foregroundStyle(.secondary)
                    .help("The output was made from one channel of the source, so the source plays that channel alone, in both speakers.")
            }

            Spacer(minLength: 8)

            if let failure = playback.failure {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(AppFont.help)
                    .foregroundStyle(Color.meterWarning)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(failure)
            } else if isProcessed {
                matchLoudness
            }
        }
    }

    private func chip(_ title: String, selected: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(AppFont.sectionLabel)
                .foregroundStyle(selected ? Color.brandAccent : .secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(selected ? Color.brandAccent.opacity(0.15) : Color.secondary.opacity(0.08))
                )
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var matchLoudness: some View {
        @Bindable var playback = playback
        let toggle = Toggle("Match Loudness", isOn: $playback.matchLoudness)
            .toggleStyle(.checkbox)
            .font(AppFont.value)
            .disabled(!playback.canMatchLoudness)
        // The caption goes first when the pane is narrow; the help still has
        // the gist.
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                toggle
                Text(matchCaption)
                    .font(AppFont.help)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            toggle
        }
        .help(matchHelp + " Now: " + matchCaption + ".")
    }

    private var matchCaption: String {
        guard playback.canMatchLoudness else { return "not measured" }
        guard playback.matchLoudness else { return "off" }
        let gains = playback.gains
        if gains.output < -0.05 { return String(format: "output %.1f dB", gains.output) }
        if gains.source < -0.05 { return String(format: "source %.1f dB", gains.source) }
        return "already matched"
    }

    private var matchHelp: String {
        guard playback.canMatchLoudness else {
            return "The loudness of the source and the output is not known yet, or cannot be compared: a silent clip, or a source with more than two channels."
        }
        return "Turns the louder of the source and the output down to the quieter one's integrated loudness, so switching between them compares the processing rather than the level. Nothing is ever turned up."
    }
}

extension View {
    /// Space plays and pauses, ← and → move five seconds, S switches between
    /// the source and the output, and I and O mark the start and the end of the
    /// cut, as they do in other editors.
    ///
    /// Key presses on the window's content rather than keyboard shortcuts, so
    /// a focused control sees its keys first: a knob in the signal chain nudges
    /// with the arrows, and with Full Keyboard Access, Space presses the
    /// focused button. A shortcut would take those keys from them. They are
    /// also only in this window, so the URL popover and the rename and cut
    /// alerts still type spaces and S's.
    ///
    /// - Parameters:
    ///   - toggleSource: nil when there is no output to switch to.
    ///   - markCut: Marks the start (true) or the end at the playhead; nil when
    ///     the clip shown cannot be cut.
    func playbackKeys(
        _ playback: PlaybackController, toggleSource: (() -> Void)?, markCut: ((Bool) -> Void)?
    ) -> some View {
        self
            .onKeyPress(.space, phases: .down) { press in
                guard press.hasNoCommandModifiers, !press.modifiers.contains(.shift),
                      playback.pair != nil else { return .ignored }
                playback.togglePlay()
                return .handled
            }
            .onKeyPress(.leftArrow, phases: [.down, .repeat]) { press in
                skip(playback, by: -5, if: press.hasNoCommandModifiers && !press.modifiers.contains(.shift))
            }
            .onKeyPress(.rightArrow, phases: [.down, .repeat]) { press in
                skip(playback, by: 5, if: press.hasNoCommandModifiers && !press.modifiers.contains(.shift))
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "sS"), phases: .down) { press in
                guard press.hasNoCommandModifiers, let toggleSource else { return .ignored }
                toggleSource()
                return .handled
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "iIoO"), phases: .down) { press in
                guard press.hasNoCommandModifiers, let markCut else { return .ignored }
                markCut(press.characters.lowercased() == "i")
                return .handled
            }
            .background(TableArrowKeys { seconds in
                skip(playback, by: seconds, if: true) == .handled
            })
    }
}

private extension KeyPress {
    /// No ⌘, ⌥ or ⌃. Not `modifiers.isEmpty`: macOS marks every arrow key
    /// press as a function and numeric-pad key, and Caps Lock shows up too.
    var hasNoCommandModifiers: Bool {
        modifiers.isDisjoint(with: [.command, .option, .control])
    }
}

private func skip(_ playback: PlaybackController, by seconds: TimeInterval, if allowed: Bool) -> KeyPress.Result {
    guard allowed, playback.pair != nil else { return .ignored }
    playback.skip(by: seconds)
    return .handled
}

/// ← and → while the file list has focus. Its outline view takes the arrow
/// keys in its own keyDown, to fold rows (which a flat list never has),
/// before SwiftUI's key-press handlers see them. A local monitor gets them
/// first, but only while a table in this view's own window is the first
/// responder, so a knob, a text field and every other window keep theirs.
private struct TableArrowKeys: NSViewRepresentable {
    /// Returns whether it moved playback; the list gets the key otherwise.
    let onSkip: (TimeInterval) -> Bool

    func makeNSView(context: Context) -> Monitor { Monitor(onSkip: onSkip) }
    func updateNSView(_ view: Monitor, context: Context) { view.onSkip = onSkip }

    final class Monitor: NSView {
        var onSkip: (TimeInterval) -> Bool
        // Removed when the view leaves its window; deinit is the backstop.
        nonisolated(unsafe) private var monitor: Any?

        init(onSkip: @escaping (TimeInterval) -> Bool) {
            self.onSkip = onSkip
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { fatalError() }

        // nonisolated: with MainActor default isolation an isolated deinit
        // aborts on macOS 15 when AppKit releases the view off-task (see
        // ContentViewModel's deinit).
        nonisolated deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return self.handle(event) ? nil : event
            }
        }

        private func handle(_ event: NSEvent) -> Bool {
            guard let window, event.window === window,
                  window.firstResponder is NSTableView,
                  event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift])
            else { return false }
            switch event.specialKey {
            case .leftArrow?: return onSkip(-5)
            case .rightArrow?: return onSkip(5)
            default: return false
            }
        }
    }
}
